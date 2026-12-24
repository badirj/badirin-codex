import SwiftUI

struct LoginView: View {
    let panel: Panel
    let account: Account
    var body: some View {
        VStack(spacing:16) {
            Spacer()
            Avatar(account:account,size:66).padding(.bottom,5)
            switch account.status {
            case .vacant:
                Text("Connect account \(account.id)").font(.system(size:27,weight:.semibold)).tracking(-0.7)
                Text("Choose the email address and workspace in your browser. Codex stores the session.")
                    .multilineTextAlignment(.center).font(.system(size:14)).lineSpacing(4).foregroundStyle(Color.muted).frame(maxWidth:370)
                if let pending = panel.loginInProgress {
                    Button("Return to Account \(pending.id) sign-in") { panel.select(pending.id) }.buttonStyle(Primary())
                } else {
                    Button { Task { await account.login() } } label: {
                        Label("Sign in with ChatGPT",systemImage:"arrow.up.right.square")
                    }.buttonStyle(Primary()).padding(.top,7)
                    Button("Sign in with a device code") { Task { await account.login(device:true) } }.buttonStyle(.link)
                }
            case .signingIn:
                Text("Complete sign-in in your browser").font(.title2.weight(.semibold))
                if !account.userCode.isEmpty {
                    Text(account.userCode).font(.system(size:27,weight:.semibold,design:.monospaced)).textSelection(.enabled)
                    Text("Enter this code on the OpenAI page.").foregroundStyle(Color.muted)
                } else {
                    Text("If the wrong account opens, copy the sign-in link and open it in a private window.").frame(maxWidth:360).multilineTextAlignment(.center).foregroundStyle(Color.muted)
                }
                if let link = account.loginLink {
                    Button("Reopen in browser") { NSWorkspace.shared.open(link) }.buttonStyle(Primary())
                    CopyButton(value:link.absoluteString,label:"Copy sign-in link")
                } else { ProgressView().controlSize(.small) }
                Button("Cancel sign-in") { account.cancelLogin() }.buttonStyle(.link)
            case .offline:
                Text("Could not connect to account").font(.title2.weight(.semibold))
                Text(account.notice).foregroundStyle(Color.muted).multilineTextAlignment(.center).frame(maxWidth:420).textSelection(.enabled)
                Button("Try again") { Task { await account.connect() } }.buttonStyle(Primary())
            default:
                ProgressView().controlSize(.small)
                Text(account.stateText).foregroundStyle(Color.muted)
            }
            Spacer()
            Label(account.usesMain ? "This profile uses the Mac’s primary Codex session." : "This profile has separate settings and chat history.",systemImage:"lock")
                .font(.system(size:12)).foregroundStyle(Color.soft).padding(.bottom,30)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

struct ProfileSettings: View {
    let account: Account
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var confirm = false
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            SheetHeader(title:"Account settings",icon:"person.crop.circle")
            HStack(spacing:12) {
                Avatar(account:account,size:43)
                VStack(alignment:.leading,spacing:4) {
                    Text(account.identity?.email.nonempty ?? account.name).font(.headline).textSelection(.enabled)
                    Text(account.identity?.plan ?? account.stateText).foregroundStyle(Color.muted)
                }
                Spacer()
                SmallTag(title:"Account \(account.id)",color:account.tint)
            }
            TextField("Display name",text:$name).textFieldStyle(.roundedBorder)
            if account.status == .ready {
                Divider()
                HStack {
                    SectionTitle(text:"REMAINING USAGE")
                    Spacer()
                    if account.loadingUsage { ProgressView().controlSize(.small) }
                    IconButton("arrow.clockwise","Refresh usage") { Task { await account.loadUsage() } }.disabled(account.loadingUsage)
                }
                if !account.usageNote.isEmpty { Text(account.usageNote).foregroundStyle(Color.muted) }
                ForEach(account.usage) { window in
                    VStack(alignment:.leading,spacing:7) {
                        HStack {
                            Text(window.label).fontWeight(.medium)
                            Spacer()
                            Text("%\(window.remaining)").monospacedDigit()
                        }
                        ProgressView(value:Double(window.remaining),total:100).tint(account.tint)
                        if let reset = window.reset {
                            Text("Resets \(reset.formatted(date:.abbreviated,time:.shortened))").font(.caption).foregroundStyle(Color.muted)
                        }
                    }
                }
            }
            Divider()
            Text(account.usesMain ? "This slot uses the Mac’s primary Codex session. Manage its sign-in in the primary Codex app." : "This account stores its Codex session, history, and settings in a separate folder on this Mac.")
                .foregroundStyle(Color.muted).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            if account.id == 1 {
                Button(account.usesMain ? "Use a separate account in this slot" : "Use the Mac’s primary Codex session") {
                    dismiss()
                    Task { await account.togglePrimaryStorage() }
                }.buttonStyle(.link).disabled(!account.free || account.hasDraft || ![.ready,.vacant,.offline].contains(account.status))
                Text("Both sessions stay signed in. Account 1’s display name and recent projects reset.")
                    .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                if !account.usesMain && account.status == .ready {
                    Button("Disconnect",role:.destructive) { confirm = true }.disabled(!account.free)
                }
                Spacer()
                Button("Save") { account.saveAlias(name); dismiss() }.buttonStyle(Primary()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width:440).background(Color.canvas)
        .task { name = account.alias; await account.loadUsage() }
        .alert("Disconnect Account \(account.id)?",isPresented:$confirm) {
            Button("Cancel",role:.cancel) {}
            Button("Sign out",role:.destructive) { dismiss(); Task { await account.unlink() } }
        } message: { Text("This profile will sign out. Its chats stay on disk, and the next sign-in starts a new profile.") }
    }
}

struct Overview: View {
    let panel: Panel
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                HStack {
                    VStack(alignment:.leading,spacing:7) {
                        Text("Account activity").font(.system(size:25,weight:.semibold)).tracking(-0.6)
                        Text("\(panel.connected) connected   ·   \(panel.working) running").foregroundStyle(Color.muted)
                    }
                    Spacer()
                    Button { for item in panel.accounts where item.status == .ready { Task { await item.loadUsage() } } } label: {
                        Label("Refresh usage",systemImage:"arrow.clockwise").padding(8)
                    }.buttonStyle(FlatButton()).disabled(panel.connected == 0)
                }.padding(.bottom,3)
                ForEach(panel.accounts) { item in
                    Button { panel.select(item.id) } label: {
                        HStack(spacing:15) {
                            Avatar(account:item,size:40)
                            VStack(alignment:.leading,spacing:6) {
                                HStack {
                                    Text(item.name).font(.system(size:14,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                                    SmallTag(title:item.stateText,color:item.status == .vacant ? .muted : item.tint)
                                }
                                Text(detail(item)).lineLimit(1).font(.system(size:12.5)).foregroundStyle(Color.muted)
                                if !item.usage.isEmpty {
                                    Text(item.usage.map { $0.label + " \($0.remaining)% left" }.joined(separator:"   ·   "))
                                        .font(.system(size:11.5)).foregroundStyle(item.tint)
                                } else if !item.usageNote.isEmpty { Text(item.usageNote).font(.caption).foregroundStyle(Color.muted) }
                            }
                            Spacer(minLength:8)
                            if item.loadingUsage || item.busy { ProgressView().controlSize(.small) }
                            Text(item.status == .vacant ? "Connect" : "Open").foregroundStyle(Color.accentInk)
                            Image(systemName:"chevron.right").font(.caption).foregroundStyle(Color.soft)
                        }.padding(.horizontal,20).frame(minHeight:82)
                            .background(Color.surface,in:RoundedRectangle(cornerRadius:15))
                            .overlay(RoundedRectangle(cornerRadius:15).stroke(Color.rule))
                    }.buttonStyle(FlatButton(radius:15))
                }
            }.frame(maxWidth:850).padding(34).frame(maxWidth:.infinity)
        }
    }
    func detail(_ item: Account) -> String {
        if item.status == .vacant { return "Connect another ChatGPT account" }
        if let question = item.pending.first { return question.title }
        if item.status == .offline { return item.notice }
        let last = item.transcript.entries.last
        if let last, last.kind != .user { return String(last.text.prefix(160)).replacingOccurrences(of:"**",with:"") }
        return item.threadName.nonempty ?? item.history.first?.title ?? "Ready for a new chat"
    }
}
