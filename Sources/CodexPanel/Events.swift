import Foundation

extension Account {
    func receive(_ data: Object) {
        let method = data.string("method")
        let p = data.object("params")
        if let token = data["id"] {
            let supported = ["item/commandExecution/requestApproval","item/fileChange/requestApproval",
                             "item/tool/requestUserInput","item/permissions/requestApproval"]
            if method == "mcpServer/elicitation/request" {
                service?.reply(token, result:["action":"decline", "content":NSNull(), "_meta":NSNull()])
                notice = "This plugin requires an interactive sign-in. The request was declined."
                return
            }
            guard supported.contains(method) else { service?.reply(token, result: nil); return }
            let request = Decision(rpcID: token, method: method, params: p)
            guard busy, p.string("threadId") == threadID, turnID.isEmpty || p.string("turnId") == turnID else {
                service?.reply(token, result: request.response(allow: false))
                return
            }
            pending.append(request)
            return
        }
        switch method {
        case "account/login/completed": loginCompleted(p); return
        case "account/rateLimits/updated": updateUsage(p.object("rateLimits"),partial:true); return
        case "account/updated":
            if status == .ready, p["authMode"] is NSNull {
                breakConnection("The session ended. Reconnect to continue.")
            }
            return
        case "serverRequest/resolved":
            if let rid = p["requestId"] { pending.removeAll { String(describing: $0.rpcID) == String(describing: rid) } }
            return
        case "thread/name/updated":
            if threadID == p.string("threadId"), let name = p.string("threadName").nonempty { threadName = name }
            return
        default: break
        }
        guard busy, !threadID.isEmpty, p.string("threadId") == threadID else { return }
        let incoming = p.string("turnId").nonempty ?? p.object("turn").string("id")
        guard incoming.isEmpty || (incoming != finishedID && (turnID.isEmpty || incoming == turnID)) else { return }
        switch method {
        case "turn/started":
            turnID = p.object("turn").string("id")
            starting = false
        case "turn/completed": complete(p.object("turn"))
        case "turn/diff/updated": diff = p.string("diff")
        case "item/started","item/completed":
            var item = p.object("item")
            if item.string("type") == "userMessage", !liveUserID.isEmpty {
                item["id"] = liveUserID
            }
            let running = method == "item/started"
            if let entry = Entry.parse(item, running:running) {
                if entry.kind != .answer || !entry.text.isEmpty { transcript.put(entry) }
                if entry.kind == .activity { progress = running ? "Using a tool" : "Working" }
            }
        case "item/agentMessage/delta", "item/plan/delta":
            transcript.delta(id: p.string("itemId"), text: p.string("delta"))
            progress = "Writing"
        case "error":
            if p["willRetry"] as? Bool == true { progress = "Reconnecting" }
            else {
                recordQuotaFailure(p.object("error"))
                transcript.put(Entry(id:"err-" + incoming, kind:.note, text:p.object("error").string("message"), failed:true))
            }
        default: break
        }
    }

    func decide(_ item: Decision, allow: Bool, answers: [String:String] = [:]) {
        guard let index = pending.firstIndex(where:{ $0.id == item.id }) else { return }
        pending.remove(at:index)
        service?.reply(item.rpcID, result:item.response(allow:allow, answers:answers))
    }
}
