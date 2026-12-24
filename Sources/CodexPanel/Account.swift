import AppKit
import Observation

@MainActor @Observable final class Account: Identifiable {
    enum Status { case connecting, offline, vacant, signingIn, ready, removing }
    nonisolated let id: Int
    let runtime: Runtime
    @ObservationIgnored let makeConnection: () -> Connection
    @ObservationIgnored var service: Connection?
    @ObservationIgnored var epoch = UUID()
    @ObservationIgnored var loginID = ""
    @ObservationIgnored var refreshTask: Task<Void, Never>?
    @ObservationIgnored var detachingThread: Task<Void, Never>?
    @ObservationIgnored var loginTimer: Task<Void, Never>?
    var status = Status.vacant
    var identity: Identity?
    var alias = ""
    var notice = ""
    var loginLink: URL?
    var userCode = ""
    var usage: [Usage] = []
    var defaultQuota: QuotaSnapshot?
    var modelQuotas: [String: QuotaSnapshot] = [:]
    var ordinaryUsageAllowed: Bool?
    var quotaFailedThread = ""
    var loadingUsage = false
    var usageNote = ""
    var models: [CatalogModel] = []
    var modelID = ""
    var effort = ""
    var project: URL
    var recent: [URL]
    var readOnly = false
    var history: [Conversation] = []
    var historyCursor: String?
    var historyNote = ""
    var loadingHistory = false
    var threadID = ""
    var threadName = ""
    var resumed = false
    var olderCursor: String?
    var loadingOlder = false
    var draft = ""
    var images: [URL] = []
    var transcript = Transcript()
    var prior: [Entry] = []
    var busy = false
    var turnID = ""
    var starting = false
    var interrupting = false
    var startedAt: Date?
    var lastUpdate: Date?
    var unread = false
    var pending: [Decision] = []
    var diff = ""
    var progress = ""
    var liveUserID = ""
    var finishedID = ""
    var version = UUID()
    @ObservationIgnored var didFinish: (() -> Void)?
    @ObservationIgnored var openBrowser: (URL) -> Bool = { NSWorkspace.shared.open($0) }

    init(_ number: Int, runtime: Runtime, make: (() -> Connection)? = nil) {
        id = number
        self.runtime = runtime
        makeConnection = make ?? { CodexConnection(runtime: runtime, number: number) }
        let prefs = runtime.defaults
        alias = prefs.string(forKey: runtime.key(number,"alias")) ?? ""
        let paths = prefs.stringArray(forKey: runtime.key(number, "recent")) ?? []
        let stored = paths.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath:$0) }
        recent = stored
        project = stored.first ?? runtime.workspace(number)
        readOnly = prefs.bool(forKey: runtime.key(number,"readOnly"))
    }

    var usesMain: Bool { runtime.usesMain(id) }

    func togglePrimaryStorage() async {
        guard id == 1, free, !hasDraft, [.ready,.vacant,.offline].contains(status) else { return }
        disconnect()
        clearSession()
        identity = nil
        status = .vacant
        let useSeparate = usesMain
        runtime.defaults.set(useSeparate,forKey:"independentFirstProfile")
        for key in ["alias","recent","readOnly"] { runtime.defaults.removeObject(forKey: runtime.key(id,key)) }
        alias = ""
        recent = []
        readOnly = false
        project = runtime.workspace(id)
        await connectIfKnown()
    }

    var name: String {
        alias.nonempty ?? identity?.email.nonempty ?? (usesMain ? "Primary account" : "Account \(id)")
    }
    var free: Bool { !busy && !starting && !loadingOlder }
    var hasDraft: Bool { !draft.trimmed.isEmpty || !images.isEmpty }
    var selectedModel: CatalogModel? {
        if !modelID.isEmpty { return models.first { $0.id == modelID } }
        return models.first { $0.primary } ?? models.first
    }
    var stateText: String {
        switch status {
        case .offline: return "Disconnected"
        case .connecting: return "Connecting"
        case .vacant: return "Sign in"
        case .signingIn: return "Waiting for sign-in"
        case .removing: return "Signing out"
        case .ready:
            if !pending.isEmpty { return "Waiting for input" }
            if interrupting { return "Stopping" }
            if busy { return "Working" }
            if starting { return "Opening" }
            return unread ? "Reply ready" : (identity?.plan ?? "Ready")
        }
    }

    func saveAlias(_ value: String) {
        alias = String(value.trimmed.prefix(60))
        runtime.defaults.set(alias, forKey: runtime.key(id,"alias"))
    }

    func changeModel(_ model: CatalogModel) {
        modelID = model.id
        effort = model.defaultEffort
    }

    func connectIfKnown() async {
        if id == 1 || FileManager.default.fileExists(atPath: runtime.profile(id).path) {
            await connect()
        }
    }

    func connect() async {
        guard free, status != .signingIn, status != .connecting, status != .removing else { return }
        disconnect()
        status = .connecting
        let current = epoch
        notice = ""
        let rpc = makeConnection()
        service = rpc
        rpc.onMessage = { [weak self] data in
            guard let self, self.epoch == current else { return }
            self.receive(data)
        }
        rpc.onExit = { [weak self] message in
            guard let self, self.epoch == current else { return }
            self.breakConnection(message)
        }
        do {
            try await rpc.start()
            guard current == epoch else { return }
            try await readAccount()
        } catch {
            if current == epoch { breakConnection(error.localizedDescription) }
        }
    }

    func readAccount() async throws {
        guard let rpc = service else { return }
        let current = epoch
        let info = try await rpc.call("account/read", ["refreshToken":false])
        guard current == epoch else { return }
        let account = info.object("account")
        if !account.isEmpty && account.string("type") != "chatgpt" {
            throw PanelError("This profile uses a different sign-in method. Choose an empty slot to connect ChatGPT.")
        }
        let newValue = Identity(account)
        if identity != newValue { clearSession() }
        identity = newValue
        if newValue != nil {
            status = .ready
            notice = ""
            refreshTask = Task { [weak self] in
                guard let self, self.epoch == current else { return }
                async let history: Void = self.refreshHistory()
                async let catalog: Void = self.fetchModels()
                _ = await (history, catalog)
            }
        } else {
            status = .vacant
        }
    }

    func fetchModels() async {
        guard let rpc = service, identity != nil else { return }
        let current = epoch
        do {
            var seen = Set<String>()
            var catalog: [CatalogModel] = []
            var query: Object = ["limit":100]
            while true {
                let response = try await rpc.call("model/list", query)
                guard epoch == current else { return }
                catalog += response.rows("data").compactMap(CatalogModel.init).filter { seen.insert($0.id).inserted }
                guard let cursor = response.string("nextCursor").nonempty, cursor != query.string("cursor") else { break }
                query["cursor"] = cursor
            }
            models = catalog
        } catch {
            if epoch == current { notice = "Could not refresh models. Try again from the model menu." }
        }
    }

    func loadUsage() async {
        guard let rpc = service, identity != nil, !loadingUsage else { return }
        let current = epoch
        usageNote = ""
        loadingUsage = true
        defer { if current == epoch { loadingUsage = false } }
        do {
            let response = try await rpc.request("account/rateLimits/read", [:], timeout: 15)
            if current == epoch {
                ordinaryUsageAllowed = response["ordinaryUsageAllowed"] as? Bool
                modelQuotas = [:]
                for value in response.object("rateLimitsByLimitId").values {
                    guard let bucket = value as? Object, let model = bucket.string("normalModelSlug").nonempty else { continue }
                    modelQuotas[model] = QuotaSnapshot(bucket)
                }
                updateUsage(response.object("rateLimits"))
            }
        } catch {
            if current == epoch { usageNote = "Usage could not be loaded." }
        }
    }

    func updateUsage(_ info: Object, partial: Bool = false) {
        if partial, let bucket = info.string("normalModelSlug").nonempty, info.string("limitId") != "codex" {
            modelQuotas[bucket] = QuotaSnapshot(info, fallback:modelQuotas[bucket])
            return
        }
        defaultQuota = QuotaSnapshot(info,fallback:partial ? defaultQuota : nil)
        usage = defaultQuota?.windows ?? []
        usageNote = usage.isEmpty ? "Codex returned no usage figures for this account." : ""
    }

    func login(device: Bool = false) async {
        guard status == .vacant else { return }
        if service == nil { await connect() }
        guard status == .vacant, let rpc = service else { return }
        let current = epoch
        status = .signingIn
        notice = ""
        do {
            let details = try await rpc.call("account/login/start", ["type": device ? "chatgptDeviceCode" : "chatgpt"])
            guard current == epoch, status == .signingIn else { return }
            loginID = details.string("loginId")
            guard !loginID.isEmpty, let url = Runtime.loginURL(details.string(device ? "verificationUrl" : "authUrl")) else {
                throw PanelError("Codex did not return a valid OpenAI sign-in URL.")
            }
            loginLink = url
            userCode = details.string("userCode")
            if !openBrowser(url) { notice = "The browser could not be opened. Copy the link to a private window." }
            loginTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(300))
                guard !Task.isCancelled, let self, self.epoch == current, self.status == .signingIn else { return }
                self.cancelLogin()
                self.notice = "Sign-in timed out. Try again."
            }
        } catch {
            guard epoch == current else { return }
            cancelLogin()
            notice = device ? "Could not get a device code. Try signing in through your browser." : "Could not start sign-in. Close other sign-in windows and try again."
        }
    }

    func loginCompleted(_ params: Object) {
        guard status == .signingIn, !loginID.isEmpty, params.string("loginId") == loginID else { return }
        resetLogin()
        guard params["success"] as? Bool == true else {
            status = .vacant
            notice = "Sign-in failed. Check the email address and workspace, then try again."
            return
        }
        let current = epoch
        status = .connecting
        Task {
            do { try await readAccount() }
            catch { if epoch == current { breakConnection(error.localizedDescription) } }
        }
    }

    func cancelLogin() {
        guard status == .signingIn else { return }
        disconnect() // Closing stdin also shuts down this profile's callback listener.
        status = .vacant
    }

    private func resetLogin() {
        loginLink = nil
        userCode = ""
        loginID = ""
        loginTimer?.cancel()
        loginTimer = nil
    }

    func unlink() async {
        guard !usesMain, free, status == .ready, let rpc = service else { return }
        status = .removing
        let current = epoch
        do {
            _ = try await rpc.call("account/logout")
            guard current == epoch else { return }
            disconnect()
            clearSession()
            identity = nil
            for key in ["alias","recent","readOnly"] { runtime.defaults.removeObject(forKey: runtime.key(id,key)) }
            runtime.defaults.set(UUID().uuidString, forKey: runtime.key(id,"generation"))
            alias = ""
            recent = []
            project = runtime.workspace(id)
            readOnly = false
            status = .vacant
            notice = ""
        } catch {
            guard current == epoch else { return }
            status = .ready
            notice = "Sign-out could not be confirmed. Check the connection and try again."
        }
    }

    func disconnect() {
        epoch = UUID()
        refreshTask?.cancel()
        refreshTask = nil
        resetLogin()
        service?.stop()
        detachingThread = nil
        service = nil
        loadingUsage = false
        loadingHistory = false
        loadingOlder = false
    }

    func breakConnection(_ error: String) {
        disconnect()
        status = .offline
        notice = error
        endWork()
        resumed = false
    }

    func clearSession() {
        resetThread()
        history = []
        historyCursor = nil
        historyNote = ""
        usage = []
        defaultQuota = nil
        modelQuotas = [:]
        ordinaryUsageAllowed = nil
        quotaFailedThread = ""
        usageNote = ""
        models = []
        modelID = ""
        effort = ""
    }
}
