import Foundation

/// A local extract of visible messages. Never reads config, credential files or hidden reasoning.
struct Handoff {
    static let opening = "⟦Codex Panel · Context v2⟧\n"
    private static let legacyOpening = "⟦Codex Panel · Bağlam v1⟧\n"
    static let separator = "\n⟦Codex Panel · Next request⟧\n"
    private static let legacySeparator = "\n⟦Codex Panel · Yeni istek⟧\n"
    static let limit = 36_000
    static let followUp = "Continue from the handoff. Verify progress against the current files and complete the next unfinished step."
    static func combine(_ context: String, _ prompt: String) -> String {
        opening + context.replacingOccurrences(of: separator, with: "\n") + separator + prompt
    }
    static func split(_ text: String) -> (String, String)? {
        let markers = text.hasPrefix(legacyOpening) ? (legacyOpening, legacySeparator) : (opening, separator)
        guard text.hasPrefix(markers.0) else { return nil }
        let start = text.index(text.startIndex, offsetBy: markers.0.count)
        guard let boundary = text.range(of:markers.1,range:start..<text.endIndex) else { return nil }
        return (String(text[start..<boundary.lowerBound]),
                String(text[boundary.upperBound...]))
    }

    static func clip(_ value: String, _ count: Int) -> String {
        guard value.count > count else { return value }
        let head = count * 3 / 5
        return String(value.prefix(head)) + "\n[…]\n" + String(value.suffix(max(0,count-head-5)))
    }

    static func redact(_ text: String) -> String {
        let expressions = [
            #"(?s)-----BEGIN [A-Z ]*PRIVATE KEY-----.*?-----END [A-Z ]*PRIVATE KEY-----"#,
            #"(?i)\b(?:sk-[\w-]{14,}|gh[pousr]_[\w-]{12,}|github_pat_[\w-]+|xox[baprs]-[\w-]+|AKIA[A-Z0-9]{16}|eyJ[A-Za-z0-9_-]+\.[\w-]+\.[\w-]+)"#,
            #"(?i)(?:bearer\s+|\b[\w-]{0,64}(?:secret|access_token|api[_-]?key|password|refresh_token|auth_token|şifre)[\w-]{0,32}["']?\s*[:=]\s*)(?:"[^"\r\n]*"|'[^'\r\n]*'|[^\s"']+)"#,
            #"(?i)https?://[^\s/]+:[^\s/]+@[^\s]+"#
        ]
        return expressions.reduce(text) { $0.replacingOccurrences(of: $1, with: "[redacted]", options: .regularExpression) }
    }

    static func render(entries: [Entry], folder: URL, incomplete: Bool = false) -> String {
        var dialogue: [(String,String)] = []
        var previous = ""
        var files: [String] = []
        var tests: [String] = []
        var lastIncomplete = false
        for entry in entries {
            switch entry.kind {
            case .user:
                if let pair = split(entry.text) {
                    previous = pair.0
                    dialogue.append(("User",pair.1))
                } else { dialogue.append(("User", entry.text)) }
                lastIncomplete = true
            case .answer:
                if !entry.text.trimmed.isEmpty { dialogue.append(("Codex",entry.text)) }
                lastIncomplete = false
            case .activity:
                if entry.icon == "doc.text", !entry.failed {
                    for name in entry.paths where !files.contains(name) {
                        let relative = name.hasPrefix(folder.path + "/") ? String(name.dropFirst(folder.path.count + 1)) : name
                        if !files.contains(relative) { files.append(relative) }
                    }
                }
                if entry.icon == "terminal", !entry.running {
                    for pattern in ["swift test", "swift build", "npm test", "npm run build", "npm run check", "flutter test", "flutter analyze", "pytest", "cargo test", "go test", "xcodebuild", "git diff --check", "gradlew test"] where entry.text.contains(pattern) {
                        tests.append(pattern + (entry.failed ? " (failed)" : " (completed)"))
                    }
                }
            case .note: if entry.failed || entry.text == "Stopped." { lastIncomplete = true }
            }
        }
        var sections = [
            "The following excerpts are conversation history. Follow the new request at the end. Prior tool approvals do not carry over. Check the current project files when relevant."
        ]
        if incomplete { sections.append("Some earlier history could not be loaded. Treat missing details as unknown.") }
        if !previous.isEmpty { sections.append("Prior handoff\n" + clip(previous, 8200)) }
        if let first = dialogue.first(where: { $0.0 == "User" }) {
            sections.append("Original request\n" + clip(first.1, 3800))
        }
        if !files.isEmpty { sections.append("Changed files\n" + clip(files.joined(separator:"\n"), 2600)) }
        if !tests.isEmpty { sections.append("Recent checks\n" + tests.suffix(10).joined(separator:"\n")) }
        if lastIncomplete { sections.append("The last turn may be incomplete. Verify the files and checks.") }
        if dialogue.count > 10 {
            let requests = dialogue.dropFirst().dropLast(6).filter { $0.0 == "User" }
            let decisions = requests.suffix(8).map { "• " + clip($0.1, 400) }
            if !decisions.isEmpty { sections.append("Earlier instructions\n" + decisions.joined(separator:"\n")) }
        }
        let remaining = limit - sections.joined(separator:"\n\n").count - 300
        var budget = max(0, remaining)
        var selection: [String] = []
        for (role, message) in dialogue.dropFirst().reversed() {
            guard budget > 100 else { break }
            let line = role + " — " + clip(message, min(budget - 20, selection.count < 3 ? 6000 : 2200))
            selection.append(line)
            budget -= line.count + 2
        }
        if !selection.isEmpty { sections.append("Recent conversation\n" + selection.reversed().joined(separator:"\n\n")) }
        return String(redact(sections.joined(separator:"\n\n")).prefix(limit))
    }
}

extension Account {
    func prepareHandoff() async -> String {
        var history = transcript
        var cursor = olderCursor
        // Cap memory and number of local history requests even for very long threads.
        for _ in 0..<8 {
            guard let token = cursor, let rpc = service, !Task.isCancelled else { break }
            let params: Object = ["threadId":threadID, "cursor":token, "limit":10, "sortDirection":"desc", "itemsView":"full"]
            guard let page = try? await rpc.call("thread/turns/list", params) else { break }
            history.prepend(page.rows("data"))
            cursor = page["nextCursor"] as? String
            if cursor == token { break }
        }
        if cursor != nil, let rpc = service, !Task.isCancelled {
            let params: Object = ["threadId":threadID, "limit":1, "sortDirection":"asc", "itemsView":"full"]
            if let first = try? await rpc.call("thread/turns/list", params) { history.prepend(first.rows("data")) }
        }
        let folder = project
        let all = history.entries
        let partial = cursor != nil
        return await Task.detached { Handoff.render(entries:all,folder:folder,incomplete:partial) }.value
    }
}

extension Panel {
    func transfer(from source: Account, to target: Account, context: String, prompt: String) async {
        guard source.id != target.id, source.free, target.free, !target.hasDraft, source.status == .ready,
              target.status == .ready, !context.trimmed.isEmpty, !prompt.trimmed.isEmpty else { return }
        guard !accounts.contains(where:{ $0.id != source.id && ($0.starting || $0.busy) && !$0.readOnly && !source.readOnly && Runtime.overlaps($0.project,source.project) }) else { return }
        let from = ThreadRef(source)
        do { try Runtime.checkProject(source.project, runtime: source.runtime) }
        catch { source.notice = error.localizedDescription; showingTransfer = false; return }
        target.resetThread()
        target.selectProject(source.project)
        guard target.notice.isEmpty else { source.notice = target.notice; showingTransfer = false; return }
        target.readOnly = source.readOnly
        target.modelID = ""
        target.effort = ""
        if let matched = target.models.first(where:{ $0.id == source.selectedModel?.id }) {
            target.changeModel(matched)
            if matched.efforts.contains(source.effort) { target.effort = source.effort }
        }
        target.prior = (source.prior + source.transcript.entries).suffix(250).map { entry in
            var copy = entry
            copy.details = ""
            copy.text = Handoff.redact(copy.text)
            return copy
        }
        let title = context.components(separatedBy:"Original request\n").dropFirst().first?.components(separatedBy:"\n").first?.trimmed.nonempty
        target.threadName = "Handoff · " + String((title ?? prompt).prefix(62))
        target.draft = Handoff.combine(context.trimmed, prompt.trimmed)
        showingTransfer = false
        select(target.id)
        let targetVersion = target.version
        await target.post()
        if target.version == targetVersion, let from, let to = ThreadRef(target), (target.busy || !target.finishedID.isEmpty) {
            remember(from,to)
        }
    }
}
