import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    let panel: Panel
    @Bindable var account: Account
    var blank: Bool { account.transcript.entries.isEmpty && account.threadID.isEmpty && !account.starting }
    var body: some View {
        VStack(spacing:0) {
            if let other = panel.duplicate(account) {
                Label("Account \(other) uses the same email address. Check the workspace.",systemImage:"person.2")
                    .font(.callout).padding(9).frame(maxWidth:.infinity).background(Color.orange.opacity(0.1))
            }
            if account.quotaReached && !account.threadID.isEmpty && account.free && (account.hasDraft || !account.transcript.entries.isEmpty) {
                QuotaBanner(panel:panel,account:account).id(account.version)
            }
            if blank { Welcome(panel:panel,account:account) }
            else { Timeline(account:account).id(account.version) }
            if let decision = account.pending.first { RequestView(account:account,item:decision).id(decision.id) }
            else {
                Composer(panel:panel,account:account)
                    .frame(maxWidth:830).padding(.horizontal,32)
                    .padding(.top,blank ? 25 : 12)
            }
            if blank {
                HStack(spacing:10) {
                    action("folder.badge.plus","Choose project") { panel.chooseProject() }
                    if let vacant = panel.accounts.first(where:{ $0.status == .vacant }) {
                        action("person.badge.plus","Add account") { panel.select(vacant.id) }
                    }
                    action("square.grid.2x2","All accounts") { panel.overview = true }
                }.padding(.top,17)
                Spacer()
            }
            HStack(spacing:6) {
                Circle().fill(account.dot).frame(width:6,height:6)
                Text(account.name).lineLimit(1).truncationMode(.middle)
                Text("·")
                Text(account.identity?.plan ?? "ChatGPT")
                if !blank, account.busy, let start = account.startedAt {
                    Text("·")
                    Text(account.progress)
                    Text(start,style:.timer).monospacedDigit().fixedSize()
                }
            }.font(.system(size:11.5)).foregroundStyle(Color.soft).padding(.top,11).padding(.bottom,16)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    func action(_ icon: String, _ title: String, _ perform: @escaping () -> Void) -> some View {
        Button(action:perform) {
            Label(title,systemImage:icon).font(.system(size:12.5,weight:.medium))
                .padding(.horizontal,12).frame(height:33)
                .overlay(Capsule().stroke(Color.rule))
        }.buttonStyle(FlatButton(radius:17)).foregroundStyle(Color.muted)
    }
}

struct Welcome: View {
    let panel: Panel
    let account: Account
    var body: some View {
        Spacer()
        VStack(spacing:11) {
            Mark(size:50).padding(.bottom,8)
            Text("What would you like to work on?").font(.system(size:30,weight:.semibold)).tracking(-0.9)
            if account.project.path == account.runtime.workspace(account.id).path {
                Text("Choose a project or start in this account’s workspace.").font(.system(size:14)).foregroundStyle(Color.muted)
            } else {
                Label(account.project.path.abbreviated,systemImage:"folder").lineLimit(1).truncationMode(.middle)
                    .font(.system(size:14)).foregroundStyle(Color.muted)
            }
        }.padding(.horizontal,30)
    }
}

struct Composer: View {
    let panel: Panel
    @Bindable var account: Account
    @FocusState private var focused: Bool
    @State private var targeted = false

    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            if !account.images.isEmpty {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack {
                        ForEach(account.images,id:\.self) { url in
                            HStack(spacing:3) {
                                Image(systemName:"photo")
                                Text(url.lastPathComponent).lineLimit(1)
                                IconButton("xmark","Remove image") { account.images.removeAll { $0 == url } }
                            }.font(.caption).padding(.leading,10).background(Color.rail,in:Capsule())
                        }
                    }
                }
            }
            TextField("Give Codex a task…",text:$account.draft,axis:.vertical)
                .textFieldStyle(.plain).font(.system(size:15)).lineLimit(2...8)
                .padding(.horizontal,7).focused($focused).disabled(account.starting)
                .onSubmit { submit() }
                .onKeyPress(.return, phases:.down) { press in
                    guard press.modifiers.intersection([.shift,.control,.option]).isEmpty else { return .ignored }
                    submit()
                    return .handled
                }
            HStack(spacing:5) {
                IconButton("plus","Attach image") { pickImages() }
                Menu {
                    ForEach(account.models) { model in
                        Button { account.changeModel(model) } label: {
                            if model.id == account.selectedModel?.id { Label(model.title,systemImage:"checkmark") }
                            else { Text(model.title) }
                        }
                    }
                    Divider()
                    Button("Refresh models") { Task { await account.fetchModels() } }
                } label: {
                    menuLabel(account.selectedModel?.title ?? account.modelID.nonempty ?? "Default model")
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                if let active = account.selectedModel, !active.efforts.isEmpty {
                    Menu {
                        ForEach(active.efforts,id:\.self) { option in
                            Button(CatalogModel.effortTitle(option)) { account.effort = option }
                        }
                    } label: {
                        menuLabel(CatalogModel.effortTitle(account.effort.nonempty ?? active.defaultEffort))
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
                Spacer(minLength:1)
                Menu {
                    Button("Edit project files") { setMode(false) }
                    Button("Read-only") { setMode(true) }
                } label: {
                    HStack(spacing:5) {
                        Image(systemName:account.readOnly ? "eye" : "shield")
                        menuLabel(account.readOnly ? "Read-only" : "Edit project files")
                    }
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .disabled(!account.free || account.resumed)
                    .help(account.resumed ? "Start a new chat to change permissions." : "Workspace permissions")
                if account.busy {
                    Button { Task { await account.interrupt() } } label: {
                        Image(systemName:"stop.fill").font(.system(size:12))
                            .frame(width:34,height:34).foregroundStyle(Color.onSolid).background(Color.solid,in:Circle())
                    }.buttonStyle(.plain).disabled(account.turnID.isEmpty || account.interrupting).help("Stop task")
                } else {
                    Button { submit() } label: {
                        Image(systemName:"arrow.up").font(.system(size:17,weight:.semibold))
                            .frame(width:34,height:34).foregroundStyle(Color.onSolid).background(Color.solid,in:Circle())
                    }.buttonStyle(.plain).disabled(!account.free || !account.hasDraft).keyboardShortcut(.return,modifiers:.command).help("Send  ↩")
                }
            }.font(.system(size:12,weight:.medium)).foregroundStyle(Color.muted)
        }
        .padding(.top,19).padding(.horizontal,13).padding(.bottom,12)
        .background(Color.surface,in:RoundedRectangle(cornerRadius:21,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:21,style:.continuous).stroke(targeted ? Color.accentInk : Color.ink.opacity(focused ? 0.2 : 0.13),lineWidth:targeted ? 2 : 1))
        .shadow(color:.black.opacity(0.045),radius:12,y:4)
        .dropDestination(for:URL.self) { urls,_ in addImages(urls) } isTargeted: { targeted = $0 }
        .task(id:account.version) { focused = true }
    }

    func menuLabel(_ title: String) -> some View {
        HStack(spacing:4) {
            Text(title).font(.system(size:12,weight:.medium))
            Image(systemName:"chevron.down").font(.system(size:9,weight:.medium))
        }.frame(height:28).padding(.horizontal,4)
    }
    func submit() {
        guard account.hasDraft, account.free else { return }
        panel.send(account)
    }
    func setMode(_ readOnly: Bool) {
        account.readOnly = readOnly
        account.runtime.defaults.set(readOnly,forKey:account.runtime.key(account.id,"readOnly"))
    }
    func pickImages() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.png,.jpeg,.webP,.gif]
        picker.allowsMultipleSelection = true
        if picker.runModal() == .OK { _ = addImages(picker.urls) }
    }
    func addImages(_ urls:[URL]) -> Bool {
        let allowed = urls.filter { $0.isFileURL && ["png","jpg","jpeg","webp","gif"].contains($0.pathExtension.lowercased()) }
        for url in allowed where !account.images.contains(url) { account.images.append(url) }
        if allowed.count != urls.count { account.notice = "Attach a PNG, JPEG, WebP, or GIF image." }
        return !allowed.isEmpty
    }
}

struct Timeline: View {
    let account: Account
    @State private var follow = true
    @State private var loading = false
    @State private var priorOpen = true
    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:16) {
                    if account.loadingOlder { ProgressView().controlSize(.small) }
                    if account.olderCursor != nil || (!account.threadID.isEmpty && !account.notice.isEmpty && account.transcript.entries.isEmpty) {
                        Button("Load earlier messages") {
                            loading = true
                            Task { await account.older(); loading = false }
                        }.buttonStyle(.link).disabled(!account.free)
                    }
                    if !account.prior.isEmpty {
                        DisclosureGroup("Messages from the previous account",isExpanded:$priorOpen) {
                            LazyVStack(alignment:.leading,spacing:13) {
                                ForEach(account.prior) { item in MessageRow(item:item) }
                            }.padding(.vertical,10)
                        }.foregroundStyle(Color.muted)
                    }
                    ForEach(account.transcript.entries) { entry in
                        MessageRow(item:entry).id(entry.id)
                            .contextMenu {
                                Button("Copy text") { copyText(Handoff.split(entry.text)?.1 ?? entry.text) }
                                if !entry.details.isEmpty {
                                    Button("Copy details") { copyText(entry.details) }
                                }
                            }
                    }
                    if account.busy || account.starting {
                        HStack(spacing:9) {
                            ProgressView().controlSize(.small)
                            Text(account.pending.isEmpty ? account.progress : "Awaiting approval").font(.callout).foregroundStyle(Color.muted)
                        }.padding(.vertical,5)
                    }
                    Color.clear.frame(height:3).id("end").onAppear { follow = true }.onDisappear { follow = false }
                }.padding(.horizontal,34).padding(.top,24).frame(maxWidth:890).frame(maxWidth:.infinity)
            }
            .overlay(alignment:.bottomTrailing) {
                if !follow {
                    Button { follow = true; reader.scrollTo("end",anchor:.bottom) } label: {
                        Image(systemName:"arrow.down").padding(10).background(Color.rail,in:Circle())
                    }.buttonStyle(.plain).padding(14)
                }
            }
            .onChange(of:account.transcript.entries.last) { _, last in
                if (follow || last?.kind == .user) && !loading { reader.scrollTo("end",anchor:.bottom) }
            }
            .onChange(of:account.loadingOlder) { _, value in
                if !value && !loading { reader.scrollTo("end",anchor:.bottom) }
            }
            .onAppear { reader.scrollTo("end",anchor:.bottom) }
        }
    }
}

struct MessageRow: View {
    let item: Entry
    @State private var expanded = false
    var body: some View {
        switch item.kind {
        case .user:
            let split = Handoff.split(item.text)
            if let split {
                DisclosureGroup("Handoff summary") {
                    Text(split.0).font(.callout).textSelection(.enabled).padding(.vertical,8)
                }.foregroundStyle(Color.accentInk)
            }
            HStack {
                Spacer(minLength:44)
                Text(split?.1 ?? item.text).font(.system(size:14)).lineSpacing(4).textSelection(.enabled)
                    .padding(.horizontal,16).padding(.vertical,12)
                    .background(Color.ink.opacity(0.06),in:RoundedRectangle(cornerRadius:17,style:.continuous))
            }
        case .answer:
            VStack(alignment:.leading,spacing:6) {
                MarkdownMessage(text:item.text)
                CopyButton(value:item.text)
            }
        case .note:
            Label(item.text,systemImage:item.failed ? "exclamationmark.circle" : "info.circle")
                .foregroundStyle(item.failed ? Color.orange : .muted).font(.callout).textSelection(.enabled)
        case .activity:
            VStack(alignment:.leading,spacing:7) {
                Button { expanded.toggle() } label: {
                    HStack(spacing:7) {
                        Image(systemName:item.icon).foregroundStyle(item.failed ? .orange : Color.muted)
                        Text(item.text).lineLimit(1).truncationMode(.middle)
                        Image(systemName:expanded ? "chevron.up" : "chevron.down").font(.caption2)
                    }.font(.system(size:12.5)).padding(.horizontal,7).padding(.vertical,5)
                }.buttonStyle(FlatButton()).foregroundStyle(Color.muted)
                if expanded {
                    CodeText(text:item.text + "\n" + item.details)
                }
            }
        }
    }
}

struct CodeText: View {
    let text: String
    var body: some View {
        VStack(alignment:.leading,spacing:1) {
            HStack { Spacer(); CopyButton(value:text) }
            ScrollView([.vertical,.horizontal]) {
                Text(text).font(.system(size:12,design:.monospaced)).textSelection(.enabled).padding(12)
            }.frame(maxWidth:.infinity,maxHeight:310,alignment:.leading)
        }.background(Color.rail,in:RoundedRectangle(cornerRadius:11))
    }
}

struct MarkdownMessage: View {
    let text: String
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            ForEach(Array(text.components(separatedBy:"```").enumerated()),id:\.offset) { index, chunk in
                if index % 2 == 1 {
                    let lines = chunk.split(separator:"\n",maxSplits:1,omittingEmptySubsequences:false)
                    CodeText(text:lines.count == 2 ? String(lines[1]) : chunk)
                } else if !chunk.trimmed.isEmpty {
                    Text((try? AttributedString(markdown:chunk.trimmed,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(chunk))
                        .font(.system(size:14.5)).lineSpacing(5).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                        .environment(\.openURL,OpenURLAction { url in
                            guard ["https","http"].contains(url.scheme?.lowercased() ?? "") else { return .discarded }
                            return .systemAction
                        })
                }
            }
        }
    }
}
