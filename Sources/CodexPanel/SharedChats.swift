import SwiftUI

struct SharedChat: Identifiable {
    let id: UUID
    let title: String
    let updated: Date
    let threads: [ThreadRef]
}

extension Account {
    var shortName: String {
        alias.nonempty ?? identity?.email.split(separator:"@",maxSplits:1).first.map(String.init) ?? "Account \(id)"
    }
}

extension Panel {
    var sharedChats: [SharedChat] {
        var neighbours: [ThreadRef: Set<ThreadRef>] = [:]
        for link in links {
            neighbours[link.source,default:[]].insert(link.target)
            neighbours[link.target,default:[]].insert(link.source)
        }
        var visited = Set<ThreadRef>()
        var groups: [SharedChat] = []
        for link in links.sorted(by:{ $0.date > $1.date }) {
            guard visited.insert(link.target).inserted else { continue }
            var threads = [link.target]
            var index = 0
            while index < threads.count {
                for next in neighbours[threads[index],default:[]] where visited.insert(next).inserted {
                    threads.append(next)
                }
                index += 1
            }
            let ordered = threads.sorted { a,b in
                if a == link.target { return b != link.target }
                if b == link.target { return false }
                return a.slot == b.slot ? a.thread < b.thread : a.slot < b.slot
            }
            let family = Set(threads)
            let original = links.filter { family.contains($0.source) }.min(by:{ $0.date < $1.date }) ?? link
            let title = threadTitle(original.source) ?? threadTitle(link.target) ?? "Shared chat"
            groups.append(SharedChat(id:original.id,title:title,updated:link.date,threads:ordered))
        }
        return groups
    }

    func matchedAccount(_ ref: ThreadRef) -> Account? {
        guard (1...accounts.count).contains(ref.slot) else { return nil }
        let item = accounts[ref.slot - 1]
        return item.status == .ready && ThreadRef.fingerprint(item) == ref.profile ? item : nil
    }

    func participantName(_ ref: ThreadRef) -> String {
        matchedAccount(ref)?.shortName ?? "Account \(ref.slot) (disconnected)"
    }

    func threadTitle(_ ref: ThreadRef) -> String? {
        guard let item = matchedAccount(ref) else { return nil }
        if item.threadID == ref.thread, let name = item.threadName.nonempty { return name }
        return item.history.first(where:{ $0.id == ref.thread })?.title
    }

    func participants(_ refs: [ThreadRef]) -> String {
        var names = Set<String>()
        return refs.sorted { $0.slot < $1.slot }.map(participantName)
            .filter { names.insert($0).inserted }.joined(separator:", ")
    }

    func participants(_ thread: String, in item: Account) -> String? {
        guard !thread.isEmpty, let fingerprint = ThreadRef.fingerprint(item) else { return nil }
        guard let group = sharedChats.first(where: { $0.threads.contains(where:{
            $0.slot == item.id && $0.thread == thread && $0.profile == fingerprint
        }) }) else { return nil }
        return participants(group.threads)
    }
}

struct SharedChatsView: View {
    let panel: Panel
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                if panel.sharedChats.isEmpty {
                    ContentUnavailableView("No shared chats yet",systemImage:"link",
                                           description:Text("Use Handoff in a chat to continue it on another account."))
                }
                ForEach(panel.sharedChats) { group in
                    VStack(alignment:.leading,spacing:10) {
                        Text(group.title).font(.headline).lineLimit(2)
                        Label(panel.participants(group.threads),systemImage:"person.2")
                            .font(.callout).foregroundStyle(Color.muted)
                        Divider()
                        ForEach(group.threads,id:\.self) { ref in
                            Button { Task { await panel.navigate(to:ref) } } label: {
                                HStack {
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(panel.participantName(ref)).fontWeight(.medium)
                                        Text(panel.threadTitle(ref) ?? (ref == group.threads.first ? "Latest continuation" : "Linked chat"))
                                            .font(.caption).foregroundStyle(Color.muted).lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName:"arrow.up.right").font(.caption)
                                }.padding(8)
                            }.buttonStyle(FlatButton()).disabled(panel.matchedAccount(ref) == nil)
                                .contextMenu {
                                    Button("Open chat") { Task { await panel.navigate(to:ref) } }
                                        .disabled(panel.matchedAccount(ref) == nil)
                                    Button("Copy chat ID") { copyText(ref.thread) }
                                }
                        }
                    }.padding(16).background(Color.surface,in:RoundedRectangle(cornerRadius:13))
                        .overlay(RoundedRectangle(cornerRadius:13).stroke(Color.rule))
                }
            }.frame(maxWidth:825).padding(25).frame(maxWidth:.infinity)
        }
    }
}

struct QuotaBanner: View {
    let panel: Panel
    let account: Account
    @State private var checked = false

    var body: some View {
        HStack(spacing:12) {
            Image(systemName:"gauge.with.dots.needle.67percent").foregroundStyle(.orange)
            VStack(alignment:.leading,spacing:3) {
                Text("Usage limit reached").font(.callout.weight(.semibold))
                if let recommendation = panel.recommendHandoff(from:account) {
                    Text("Recommended account: " + recommendation.shortName)
                        .font(.caption).foregroundStyle(Color.muted)
                } else {
                    Text(checked ? "No remaining usage confirmed on another available account." : "Checking other accounts…")
                        .font(.caption).foregroundStyle(Color.muted)
                }
            }
            Spacer()
            Button("Review handoff") { panel.showingTransfer = true }.buttonStyle(Primary())
        }.padding(.horizontal,18).padding(.vertical,8)
            .background(Color.orange.opacity(0.08))
            .task { await panel.refreshHandoffUsage(); checked = true }
    }
}

struct ChatActions: View {
    let panel: Panel
    let account: Account
    let chat: Conversation

    var body: some View {
        Button("Open chat") { Task { await account.open(chat) } }.disabled(!account.free)
        Button("Hand off…") {
            Task {
                await account.open(chat)
                if panel.account === account, account.threadID == chat.id, account.free { panel.showingTransfer = true }
            }
        }.disabled(!account.free || (account.hasDraft && account.threadID != chat.id))
        Button("Rename…") { panel.renameChat = chat }.disabled(!account.free)
        Divider()
        Button("Show project in Finder") {
            NSWorkspace.shared.selectFile(nil,inFileViewerRootedAtPath:chat.cwd.path)
        }
        Button("Copy chat ID") { copyText(chat.id) }
    }
}

struct RenameChatSheet: View {
    let account: Account
    let chat: Conversation
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var error = ""
    @State private var saving = false

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            SheetHeader(title:"Rename chat",icon:"pencil")
            TextField("Chat name",text:$title).textFieldStyle(.roundedBorder)
            if !error.isEmpty { Text(error).font(.callout).foregroundStyle(.orange) }
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Save") { Task { await save() } }.buttonStyle(Primary()).keyboardShortcut(.defaultAction)
                    .disabled(title.trimmed.isEmpty || saving)
            }
        }.padding(22).frame(width:420).background(Color.canvas)
            .onAppear { title = chat.title }
    }

    private func save() async {
        guard !saving, account.free, let rpc = account.service else { return }
        let name = title.trimmed
        let epoch = account.epoch
        saving = true
        defer { saving = false }
        do {
            _ = try await rpc.call("thread/name/set",["threadId":chat.id,"name":name])
            guard epoch == account.epoch else { return }
            if let index = account.history.firstIndex(where:{ $0.id == chat.id }) { account.history[index].title = name }
            if account.threadID == chat.id { account.threadName = name }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
