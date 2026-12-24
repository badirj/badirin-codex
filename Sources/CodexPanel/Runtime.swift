import Foundation

typealias Object = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String { self[key] as? String ?? "" }
    func object(_ key: String) -> Object { self[key] as? Object ?? [:] }
    func rows(_ key: String) -> [Object] { self[key] as? [Object] ?? [] }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nonempty: String? { isEmpty ? nil : self }
}

struct PanelError: LocalizedError {
    var message: String
    let details: Object
    init(_ message: String, details: Object = [:]) { self.message = message; self.details = details }
    var errorDescription: String? { message }
}

struct Runtime {
    let home: URL
    let root: URL
    let executable: URL?
    let defaults: UserDefaults

    static func local() -> Runtime {
        let fm = FileManager.default
        let base = fm.homeDirectoryForCurrentUser
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let candidates = [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/opt/homebrew/bin/codex", "/usr/local/bin/codex", base.path + "/.local/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex"
        ]
        return Runtime(home: base.appendingPathComponent(".codex"),
                       root: support.appendingPathComponent("Codex Panel"),
                       executable: candidates.first(where: fm.isExecutableFile(atPath:)).map { URL(fileURLWithPath: $0) },
                       defaults: .standard)
    }

    func key(_ number: Int, _ name: String) -> String { "account.\(number).\(name)" }

    func usesMain(_ number: Int) -> Bool {
        number == 1 && !defaults.bool(forKey:"independentFirstProfile")
    }

    func profile(_ number: Int) -> URL {
        if usesMain(number) { return home }
        let saved = defaults.string(forKey: key(number, "generation")) ?? ""
        let suffix = UUID(uuidString: saved).map { "-" + $0.uuidString } ?? ""
        return root.appendingPathComponent("Profiles/\(number)" + suffix)
    }

    func workspace(_ number: Int) -> URL {
        let suffix = usesMain(number) ? "" : "-" + profile(number).lastPathComponent
        return root.appendingPathComponent("Projects/Hesap \(number)" + suffix)
    }

    func prepareProfile(_ number: Int) throws {
        guard !usesMain(number) else {
            if !FileManager.default.fileExists(atPath: home.path) { try privateFolder(home) }
            return
        }
        try privateFolder(root)
        try privateFolder(root.appendingPathComponent("Profiles"))
        try privateFolder(profile(number))
    }

    func prepareWorkspace(_ number: Int) throws {
        try privateFolder(root)
        try privateFolder(root.appendingPathComponent("Projects"))
        try privateFolder(workspace(number))
    }

    private func privateFolder(_ dir: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let attrs = try fm.attributesOfItem(atPath: dir.path)
        guard attrs[.type] as? FileAttributeType == .typeDirectory,
              (attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid() else {
            throw PanelError("Could not open a secure profile folder. Check \(dir.lastPathComponent).")
        }
        if (attrs[.posixPermissions] as? NSNumber)?.intValue != 0o700 {
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        }
    }

    // Do not inherit credentials, remote endpoints, or the launching Codex session.
    func environment(_ number: Int) -> [String: String] {
        let env = ProcessInfo.processInfo.environment
        let allowed = ["HOME","USER","LOGNAME","SHELL","TMPDIR","LANG","LC_ALL","LC_CTYPE",
                       "SSH_AUTH_SOCK","HTTPS_PROXY","HTTP_PROXY","NO_PROXY","SSL_CERT_FILE"]
        var result = env.filter { allowed.contains($0.key) }
        result["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" +
                         FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin"
        result["CODEX_HOME"] = profile(number).path
        result["CODEX_SQLITE_HOME"] = profile(number).path
        return result
    }

    func arguments(_ number: Int) -> [String] {
        (usesMain(number) ? [] : ["-c", "cli_auth_credentials_store=\"file\""]) + ["app-server", "--stdio"]
    }

    static func checkProject(_ url: URL, runtime: Runtime) throws {
        let fm = FileManager.default
        var directory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &directory), directory.boolValue,
              fm.isReadableFile(atPath: url.path) else { throw PanelError("Could not open this project folder. Choose another folder.") }
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        let privatePaths = [runtime.home, runtime.root.appendingPathComponent("Profiles")]
        guard path != "/", path != fm.homeDirectoryForCurrentUser.path,
              !privatePaths.contains(where: {
                  let other = $0.resolvingSymlinksInPath().standardizedFileURL.path
                  return other == path || other.hasPrefix(path + "/") || path.hasPrefix(other + "/")
              }) else {
            throw PanelError("Select a project folder outside account storage.")
        }
    }

    static func overlaps(_ first: URL, _ second: URL) -> Bool {
        let a = first.resolvingSymlinksInPath().standardizedFileURL.path
        let b = second.resolvingSymlinksInPath().standardizedFileURL.path
        return a == b || a.hasPrefix(b + "/") || b.hasPrefix(a + "/")
    }

    static func loginURL(_ value: String) -> URL? {
        guard let url = URL(string: value), url.scheme == "https", url.user == nil, url.password == nil,
              let host = url.host?.lowercased(),
              ["chatgpt.com","openai.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { return nil }
        return url
    }
}
