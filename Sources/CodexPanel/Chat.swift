import Foundation

extension Account {
    func refreshHistory(more: Bool = false) async {
        guard let rpc = service, status == .ready, !loadingHistory else { return }
        let current = epoch
        loadingHistory = true
        historyNote = ""
        defer { if current == epoch { loadingHistory = false } }
        var params: Object = ["sourceKinds":["appServer","cli","vscode"],"limit":30,"sortKey":"updated_at"]
        if more, let historyCursor { params["cursor"] = historyCursor }
        do {
            let result = try await rpc.call("thread/list", params)
            guard current == epoch, status == .ready else { return }
            var seen = Set<String>()
            history = ((more ? history : []) + result.rows("data").compactMap(Conversation.init))
                .filter { seen.insert($0.id).inserted }
            historyCursor = result["nextCursor"] as? String
        } catch {
            if current == epoch { historyNote = "Chat history could not be loaded. Try refreshing." }
        }
    }

    func resetThread() {
        if resumed, !threadID.isEmpty, let rpc = service {
            let old = threadID
            let previous = detachingThread
            detachingThread = Task {
                await previous?.value
                _ = try? await rpc.request("thread/unsubscribe", ["threadId":old], timeout:8)
            }
        }
        version = UUID()
        threadID = ""
        quotaFailedThread = ""
        threadName = ""
        resumed = false
        transcript = Transcript()
        prior = []
        draft = ""
        images = []
        unread = false
        diff = ""
        olderCursor = nil
        notice = ""
        finishedID = ""
        lastUpdate = nil
        endWork()
    }

    func newChat() {
        guard free else { return }
        guard !hasDraft else {
            notice = "Send or clear your draft before starting a new chat."
            return
        }
        resetThread()
    }

    func selectProject(_ url: URL) {
        guard free else { return }
        do {
            if url.path == runtime.workspace(id).path { try runtime.prepareWorkspace(id) }
            try Runtime.checkProject(url, runtime: runtime)
            if !threadID.isEmpty,
               url.resolvingSymlinksInPath().standardizedFileURL.path == project.resolvingSymlinksInPath().standardizedFileURL.path {
                notice = ""
                return
            }
            if !threadID.isEmpty {
                guard !hasDraft else { throw PanelError("Send or clear your draft before changing projects.") }
                resetThread()
            }
            project = url
            recent = [url] + recent.filter { $0.path != url.path }.prefix(7)
            runtime.defaults.set(recent.map(\.path), forKey: runtime.key(id, "recent"))
            notice = ""
        } catch { notice = error.localizedDescription }
    }

    func open(_ conversation: Conversation) async {
        guard free, status == .ready, threadID != conversation.id else { return }
        guard !hasDraft else {
            notice = "Send or clear your draft before opening another chat."
            return
        }
        resetThread()
        project = conversation.cwd
        threadID = conversation.id
        threadName = conversation.title
        modelID = conversation.modelID
        effort = conversation.effort
        await older()
    }

    func older() async {
        guard free, let rpc = service, !threadID.isEmpty else { return }
        let key = version
        let current = epoch
        loadingOlder = true
        notice = ""
        defer { if version == key, current == epoch { loadingOlder = false } }
        var params: Object = ["threadId": threadID, "limit": 12, "itemsView": "full", "sortDirection":"desc"]
        if let olderCursor { params["cursor"] = olderCursor }
        do {
            let result = try await rpc.call("thread/turns/list", params)
            guard version == key, current == epoch else { return }
            transcript.prepend(result.rows("data"))
            olderCursor = result["nextCursor"] as? String
        } catch {
            if version == key && current == epoch { notice = error.localizedDescription }
        }
    }

    func post() async {
        guard free, status == .ready, let rpc = service, hasDraft, let expected = identity else { return }
        let text = draft.trimmed
        let photos = images
        let current = epoch
        let key = version
        notice = ""
        progress = "Preparing chat"
        starting = true
        var submitted = false
        do {
            if project.path == runtime.workspace(id).path { try runtime.prepareWorkspace(id) }
            try Runtime.checkProject(project, runtime: runtime)
            let check = try await rpc.call("account/read", ["refreshToken": false])
            guard epoch == current, key == version else { return }
            guard Identity(check.object("account")) == expected else {
                breakConnection("The account changed before sending. Reconnect and try again.")
                return
            }
            if !resumed {
                await detachingThread?.value
                guard epoch == current, key == version else { return }
                if threadID.isEmpty, modelID.isEmpty, let model = selectedModel {
                    modelID = model.id
                    if effort.isEmpty { effort = model.defaultEffort }
                }
                var options: Object = ["cwd":project.path, "approvalPolicy":"on-request", "approvalsReviewer":"user",
                                       "sandbox":readOnly ? "read-only" : "workspace-write"]
                if !modelID.isEmpty { options["model"] = modelID }
                let isNew = threadID.isEmpty
                if !isNew { options["threadId"] = threadID; options["excludeTurns"] = true }
                let info = try await rpc.call(isNew ? "thread/start" : "thread/resume", options)
                guard current == epoch, key == version else { return }
                let thread = info.object("thread")
                guard let identifier = thread.string("id").nonempty, (isNew || threadID == identifier),
                      info.object("sandbox").string("type") == (readOnly ? "readOnly" : "workspaceWrite"),
                      info.string("approvalsReviewer") == "user",
                      ["on-request", "untrusted"].contains(info.string("approvalPolicy")) else {
                    throw PanelError("Chat permissions could not be verified. Start a new chat.")
                }
                if thread.object("status").string("type") == "active" {
                    throw PanelError("This chat is running elsewhere. Wait for it to finish or start a new chat.")
                }
                threadID = identifier
                resumed = true
                if threadName.isEmpty { threadName = String(text.prefix(72)).nonempty ?? "Image" }
                if modelID.isEmpty { modelID = info.string("model") }
                if effort.isEmpty { effort = info.string("reasoningEffort") }
            }
            var input: [Object] = photos.map { ["type":"localImage", "path":$0.path] }
            if !text.isEmpty { input.append(["type":"text","text":text,"text_elements":[]]) }
            let clientID = UUID().uuidString
            var params: Object = ["threadId":threadID, "input":input, "clientUserMessageId": clientID,
                                  "approvalPolicy":"on-request", "approvalsReviewer":"user"]
            if !modelID.isEmpty { params["model"] = modelID }
            if !effort.isEmpty { params["effort"] = effort }
            liveUserID = clientID
            if draft.trimmed == text { draft = "" }
            if images == photos { images = [] }
            submitted = true
            if let entry = Entry.parse(["type":"userMessage","content":input,"id":clientID]) { transcript.put(entry) }
            busy = true
            diff = ""
            startedAt = Date()
            progress = "Thinking"
            let reply = try await rpc.call("turn/start", params)
            guard current == epoch, key == version else { return }
            let turn = reply.object("turn")
            guard !turn.string("id").isEmpty else { throw PanelError("Codex did not return a turn ID.") }
            if Handoff.split(text) != nil {
                let title = threadName
                let thread = threadID
                Task { _ = try? await rpc.call("thread/name/set", ["threadId":thread, "name":title]) }
            }
            if busy, turn.string("id") != finishedID {
                turnID = turn.string("id")
                starting = false
                if ["failed", "interrupted", "completed"].contains(turn.string("status")) { complete(turn) }
            }
        } catch {
            guard current == epoch, key == version else { return }
            if let rpcError = error as? PanelError { recordQuotaFailure(rpcError.details) }
            if submitted, turnID.isEmpty {
                if draft.isEmpty { draft = text; images = photos }
                transcript.put(Entry(id: liveUserID, kind: .note, text: "Delivery could not be confirmed.", failed:true))
            }
            if turnID.isEmpty { endWork() } else { starting = false }
            notice = error.localizedDescription
        }
    }

    func interrupt() async {
        guard let rpc = service, busy, !turnID.isEmpty, !interrupting else { return }
        let turn = turnID
        interrupting = true
        do {
            _ = try await rpc.request("turn/interrupt", ["threadId":threadID, "turnId":turn], timeout:12)
            guard turnID == turn else { return }
            try? await Task.sleep(for:.seconds(4))
            if turnID == turn { interrupting = false }
        } catch {
            if turnID == turn { notice = error.localizedDescription; interrupting = false }
        }
    }

    func endWork() {
        busy = false
        starting = false
        interrupting = false
        startedAt = nil
        liveUserID = ""
        turnID = ""
        progress = ""
        pending = []
        transcript.finish()
    }

    func complete(_ turn: Object) {
        guard busy, turnID.isEmpty || turn.string("id") == turnID else { return }
        finishedID = turn.string("id")
        if turn.string("status") == "failed" {
            recordQuotaFailure(turn.object("error"))
            let error = turn.object("error").string("message").nonempty ?? "The task failed."
            transcript.put(Entry(id: "err-" + finishedID, kind: .note, text: error, failed: true))
        } else if turn.string("status") == "interrupted" {
            transcript.put(Entry(id: "end-" + finishedID, kind: .note, text: "Stopped."))
        }
        if turn.string("status") == "completed", quotaFailedThread == threadID { quotaFailedThread = "" }
        endWork()
        lastUpdate = Date()
        didFinish?()
        Task { await refreshHistory() }
    }
}
