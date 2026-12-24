import Foundation

struct Identity: Equatable {
    let email: String
    let plan: String
    init?(_ data: Object) {
        guard data.string("type") == "chatgpt" else { return nil }
        email = data.string("email")
        let name = data.string("planType")
        switch name {
        case "team", "business", "self_serve_business_prolite", "self_serve_business_usage_based": plan = "Business"
        case "promax": plan = "Pro Max"
        case "prolite": plan = "Pro Lite"
        case "enterprise", "ent26", "enterprise_cbp_automation", "enterprise_cbp_usage_based": plan = "Enterprise"
        case "unknown", "": plan = "ChatGPT"
        default: plan = name.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

struct Usage: Identifiable {
    let id: String
    let remaining: Int
    let reset: Date?
    let label: String
    init?(_ window: Object, id: String) {
        guard let used = window["usedPercent"] as? Int else { return nil }
        self.id = id
        remaining = 100 - min(100, max(used, 0))
        reset = (window["resetsAt"] as? TimeInterval).map(Date.init(timeIntervalSince1970:))
        switch window["windowDurationMins"] as? Int {
        case 10080: label = "Weekly"
        case 1440: label = "Daily"
        case let m? where m > 0 && m % 60 == 0: label = "\(m/60)-hour window"
        case let m? where m > 0: label = "\(m)-minute window"
        default: label = id == "primary" ? "Primary" : "Secondary"
        }
    }
}

struct CatalogModel: Identifiable {
    let id: String
    let title: String
    let efforts: [String]
    let defaultEffort: String
    let primary: Bool

    init?(_ data: Object) {
        guard data["hidden"] as? Bool != true, let model = data.string("model").nonempty else { return nil }
        id = model
        title = model == "gpt-6.3-astra" ? "GPT-6.3 Astra" : data.string("displayName").nonempty ?? model
        efforts = data.rows("supportedReasoningEfforts").map { $0.string("reasoningEffort") }
        defaultEffort = data.string("defaultReasoningEffort")
        primary = data["isDefault"] as? Bool == true
    }
    static func effortTitle(_ value: String) -> String {
        ["none":"Off", "minimal":"Minimal", "low":"Low", "medium":"Medium", "high":"High",
         "xhigh":"Extra high", "max":"Maximum"][value] ?? value.nonempty ?? "Automatic"
    }
}

struct Conversation: Identifiable {
    let id: String
    var title: String
    let cwd: URL
    let modelID: String
    let effort: String
    init?(_ data: Object) {
        guard let id = data.string("id").nonempty, data.string("cwd").hasPrefix("/") else { return nil }
        self.id = id
        title = data.string("name").trimmed.nonempty ?? String(data.string("preview").trimmed.prefix(120)).nonempty ?? "New chat"
        cwd = URL(fileURLWithPath: data.string("cwd"))
        modelID = data.string("model")
        effort = data.string("reasoningEffort")
    }
}

struct Entry: Identifiable, Equatable {
    enum Kind { case user, answer, activity, note }
    let id: String
    let kind: Kind
    var text: String
    var details = ""
    var icon = ""
    var failed = false
    var running = false
    var paths: [String] = []

    static func parse(_ data: Object, running: Bool = false) -> Entry? {
        guard let id = data.string("id").nonempty else { return nil }
        let type = data.string("type")
        var item = Entry(id: id, kind: .activity, text: "", running: running)
        item.failed = ["failed", "declined", "cancelled"].contains(data.string("status"))
        switch type {
        case "userMessage":
            let content = data.rows("content").compactMap { part -> String? in
                switch part.string("type") {
                case "text": return part.string("text")
                case "localImage": return "▧ " + (part.string("path") as NSString).lastPathComponent
                case "image": return "▧ Image"
                case "mention", "skill": return part.string("name")
                default: return nil
                }
            }.joined(separator:"\n")
            return Entry(id: id, kind: .user, text: content)
        case "agentMessage", "plan": return Entry(id: id, kind: .answer, text: data.string("text"))
        case "commandExecution":
            item.icon = "terminal"
            item.text = data.string("command").nonempty ?? "Command"
            item.details = String(data.string("aggregatedOutput").prefix(12000))
            if let code = data["exitCode"] as? Int, code != 0 { item.failed = true }
        case "fileChange":
            item.icon = "doc.text"
            let changes = data.rows("changes")
            item.paths = changes.map { $0.string("path") }
            item.text = changes.map { ($0.string("path") as NSString).lastPathComponent }.joined(separator:", ").nonempty ?? "File change"
            item.details = String(changes.map { $0.string("path") + "\n" + $0.string("diff") }.joined(separator:"\n\n").prefix(30000))
        case "webSearch": item.icon = "globe"; item.text = data.string("query").nonempty ?? "Web search"
        case "mcpToolCall": item.icon = "puzzlepiece"; item.text = data.string("server") + " · " + data.string("tool")
        case "collabAgentToolCall": item.icon = "person.2"; item.text = data.string("tool")
        case "imageView": item.icon = "photo"; item.text = (data.string("path") as NSString).lastPathComponent
        default: return nil
        }
        return item
    }
}

struct Transcript {
    private(set) var entries: [Entry] = []
    private var indices: [String: Int] = [:]
    mutating func put(_ entry: Entry) {
        if let index = indices[entry.id] { entries[index] = entry }
        else { indices[entry.id] = entries.count; entries.append(entry) }
    }
    mutating func delta(id: String, text: String) {
        if let index = indices[id] { entries[index].text.append(text) }
        else { put(Entry(id: id, kind: .answer, text: text)) }
    }
    mutating func prepend(_ turns: [Object]) {
        var earlier = Transcript()
        for turn in turns.reversed() {
            for item in turn.rows("items") {
                if let entry = Entry.parse(item) { earlier.put(entry) }
            }
            if let error = turn.object("error").string("message").nonempty {
                earlier.put(Entry(id: "err-" + turn.string("id"), kind: .note, text: error, failed: true))
            }
        }
        for entry in entries { earlier.put(entry) }
        self = earlier
    }
    mutating func finish() {
        for index in entries.indices where entries[index].running { entries[index].running = false }
    }
}

struct Decision: Identifiable {
    let id = UUID()
    let rpcID: Any
    let method: String
    let params: Object
    var questions: [Object] { params.rows("questions") }
    var isInput: Bool { method == "item/tool/requestUserInput" }
    var isFile: Bool { method == "item/fileChange/requestApproval" }
    var isPermission: Bool { method == "item/permissions/requestApproval" }
    var title: String {
        if isFile { return "File change requires approval" }
        if params.string("kind") == "writeStdin" { return "Sending input to a running command requires approval" }
        if isPermission { return "This turn requires additional permissions" }
        if isInput { return "Waiting for your reply" }
        return "Command requires approval"
    }
    var description: String {
        var lines = [params.string("reason"), params.string("command"), params.string("cwd"), params.string("grantRoot")]
        for key in ["permissions","networkApprovalContext"] where !params.object(key).isEmpty {
            if let data = try? JSONSerialization.data(withJSONObject: params.object(key), options: [.prettyPrinted, .sortedKeys]) {
                lines.append(String(decoding: data, as: UTF8.self))
            }
        }
        return lines.filter { !$0.isEmpty }.joined(separator:"\n")
    }
    func response(allow: Bool, answers: [String: String] = [:]) -> Object {
        if isInput {
            var results = Object()
            if allow {
                for question in questions {
                    let key = question.string("id")
                    results[key] = ["answers": [answers[key] ?? ""]]
                }
            }
            return ["answers": results]
        }
        if isPermission { return ["permissions": allow ? params.object("permissions") : Object(), "scope": "turn"] }
        return ["decision": allow ? "accept" : "decline"]
    }
}
