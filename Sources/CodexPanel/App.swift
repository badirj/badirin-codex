import SwiftUI

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    weak var panel: Panel?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        guard let panel else { return true }
        return panel.working == 0 && !panel.accounts.contains(where: { $0.hasDraft || $0.status == .signingIn })
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let panel, panel.working > 0 || panel.accounts.contains(where: { $0.hasDraft }) {
            let confirm = NSAlert()
            confirm.messageText = panel.working > 0 ? "Çalışan görevler var" : "Gönderilmemiş taslakların var"
            confirm.informativeText = "Çıkış yaparsan çalışan görevler kesilebilir ve gönderilmemiş taslaklar silinir."
            confirm.addButton(withTitle: "Panele dön")
            confirm.addButton(withTitle: "Çık")
            if confirm.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        panel?.quit()
        return .terminateNow
    }
}

@main struct CodexPanelApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @State private var panel = Panel()
    init() { signal(SIGPIPE, SIG_IGN) }
    var body: some Scene {
        Window("Codex Panel", id:"main") {
            Root(panel:panel)
                .frame(minWidth:950, minHeight:660)
                .onAppear { delegate.panel = panel; panel.start() }
        }
        .defaultSize(width:1180,height:780)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("Yeni sohbet") { panel.select(panel.selected); panel.account.newChat() }
                    .keyboardShortcut("n").disabled(!panel.account.free || panel.account.status != .ready || panel.showingTransfer || panel.settings || panel.projectEntry)
                Button("Proje seç…") { panel.chooseProject() }.keyboardShortcut("o")
                    .disabled(!panel.account.free || panel.overview || panel.account.status != .ready || panel.showingTransfer || panel.settings || panel.projectEntry)
            }
            CommandMenu("Hesaplar") {
                Button("Tüm hesaplar") { panel.overview = true }.keyboardShortcut("0")
                    .disabled(panel.settings || panel.showingTransfer || panel.changes || panel.projectEntry)
                Divider()
                ForEach(1...5, id:\.self) { id in
                    Button(panel.accounts[id-1].name) { panel.select(id) }
                        .keyboardShortcut(KeyEquivalent(Character(String(id))))
                }
                Divider()
                Button("Hesap ayarları") { panel.settings = true }.keyboardShortcut(",")
                Button("Kenar çubuğunu göster veya gizle") { panel.showSidebar.toggle() }
                    .keyboardShortcut("s",modifiers:[.command,.control])
            }
        }
    }
}

struct Root: View {
    @Bindable var panel: Panel
    var body: some View {
        HStack(spacing:0) {
            if panel.showSidebar {
                Sidebar(panel:panel).frame(width:266).background(Color.rail)
                Color.rule.frame(width:1)
            }
            VStack(spacing:0) {
                Header(panel:panel)
                Color.rule.frame(height:1)
                if !panel.account.notice.isEmpty && !panel.overview && panel.account.status != .offline {
                    Notice(account: panel.account)
                }
                if panel.overview { Overview(panel:panel) }
                else if panel.account.status == .ready {
                    ChatView(panel:panel,account:panel.account).id(panel.selected)
                } else { LoginView(panel:panel,account:panel.account).id(panel.selected) }
            }.frame(maxWidth:.infinity, maxHeight:.infinity)
        }
        .background(Color.canvas).foregroundStyle(Color.ink).tint(Color.accentInk)
        .ignoresSafeArea(.container, edges:.top)
        .sheet(isPresented:$panel.projectEntry) { ProjectEntry(panel:panel,account:panel.account) }
        .sheet(isPresented:$panel.settings) { ProfileSettings(account:panel.account) }
        .sheet(isPresented:$panel.showingTransfer) { TransferSheet(panel:panel,source:panel.account) }
        .sheet(isPresented:$panel.changes) { ChangesView(account:panel.account) }
        .alert("Aynı klasörde iki görev",isPresented:Binding(get:{ panel.conflict != nil },set:{ if !$0 { panel.conflict = nil } })) {
            Button("Vazgeç",role:.cancel) {}
            Button("Yine de gönder") {
                if let account = panel.conflictAccount { Task { await account.post() } }
            }
        } message: { Text(panel.conflict ?? "") }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            if !panel.overview { panel.account.unread = false }
        }
    }
}

struct Notice: View {
    let account: Account
    var body: some View {
        HStack {
            Image(systemName:"exclamationmark.triangle")
            Text(account.notice).lineLimit(4).textSelection(.enabled)
            Spacer()
            IconButton("xmark", "Kapat") { account.notice = "" }
        }.font(.callout).padding(.horizontal,18).padding(.vertical,5)
            .background(Color.orange.opacity(0.10))
    }
}
