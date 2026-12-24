import AppKit
import Observation

@MainActor @Observable final class Panel {
    let accounts: [Account]
    var links: [TransferLink] = []
    var selected = 1
    var overview = false
    var showingShared = false
    var renameChat: Conversation?
    var account: Account { accounts[selected - 1] }
    var working: Int { accounts.filter { $0.busy || $0.starting }.count }
    var connected: Int { accounts.filter { $0.status == .ready }.count }
    var loginInProgress: Account? { accounts.first { $0.status == .signingIn } }
    var settings = false
    var projectEntry = false
    var showingTransfer = false
    var changes = false
    var showSidebar = true
    var conflict: String?
    var conflictAccount: Account?
    private var started = false

    init(runtime: Runtime = .local(), factory: ((Int) -> Connection)? = nil) {
        accounts = (1...5).map { number in
            Account(number, runtime:runtime, make:factory.map { f in { f(number) } })
        }
        if let data = runtime.defaults.data(forKey:TransferLink.key) {
            links = (try? JSONDecoder().decode([TransferLink].self,from:data)) ?? []
        }
        for item in accounts {
            item.didFinish = { [weak self, weak item] in
                guard let self, let item else { return }
                item.unread = self.overview || self.showingShared || self.selected != item.id || !NSApp.isActive
            }
        }
    }

    func start() {
        guard !started else { return }
        started = true
        for item in accounts { Task { await item.connectIfKnown() } }
    }

    func select(_ index: Int) {
        guard (1...5).contains(index), !settings, !changes, !showingTransfer, !projectEntry, renameChat == nil else { return }
        overview = false
        showingShared = false
        selected = index
        account.unread = false
    }

    func duplicate(_ account: Account) -> Int? {
        guard let email = account.identity?.email.lowercased().nonempty else { return nil }
        return accounts.first { $0.id != account.id && $0.identity?.email.lowercased() == email }?.id
    }

    func chooseProject() {
        guard account.free, account.status == .ready else { return }
        projectEntry = true
    }

    func browseProject() {
        let item = account
        guard item.free else { return }
        let picker = NSOpenPanel()
        picker.directoryURL = FileManager.default.fileExists(atPath:item.project.path) ? item.project : item.runtime.home.deletingLastPathComponent()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = true
        picker.prompt = "Select project"
        picker.message = item.threadID.isEmpty ? "Codex will work in this folder." : "Changing folders starts a new chat."
        if picker.runModal() == .OK, let url = picker.url { item.selectProject(url) }
    }

    func conflicts(with item: Account) -> Account? {
        accounts.first { other in
            item.id != other.id && (other.busy || other.starting) && !item.readOnly && !other.readOnly &&
                Runtime.overlaps(item.project, other.project)
        }
    }

    func send(_ item: Account) {
        if let other = conflicts(with:item) {
            conflictAccount = item
            conflict = "Account \(other.id) is working here. Edits to the same files may conflict. Use a separate folder or Git worktree for independent changes."
        } else { Task { await item.post() } }
    }

    func quit() { accounts.forEach { $0.disconnect() } }
}
