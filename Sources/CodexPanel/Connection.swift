import Foundation

@MainActor protocol Connection: AnyObject {
    var onMessage: ((Object) -> Void)? { get set }
    var onExit: ((String) -> Void)? { get set }
    func start() async throws
    func request(_ method: String, _ params: Object, timeout: TimeInterval) async throws -> Object
    func reply(_ id: Any, result: Object?)
    func stop()
}

extension Connection {
    func call(_ method: String, _ params: Object = [:]) async throws -> Object {
        try await request(method, params, timeout: 45)
    }
}

struct Framer {
    private var buffer = Data()
    mutating func feed(_ chunk: Data) throws -> [Object] {
        var result: [Object] = []
        let previous = buffer.count
        buffer.append(chunk)
        var cursor = buffer.startIndex + previous
        while let newline = buffer[cursor...].firstIndex(of: 10) {
            let line = buffer[..<newline]
            if !line.isEmpty, let message = try JSONSerialization.jsonObject(with: line) as? Object {
                result.append(message)
            }
            buffer.removeSubrange(...newline)
            cursor = buffer.startIndex
        }
        if buffer.count > 128 * 1024 * 1024 { throw PanelError("The response is too large.") }
        return result
    }
}

@MainActor final class CodexConnection: Connection {
    var onMessage: ((Object) -> Void)?
    var onExit: ((String) -> Void)?
    private let runtime: Runtime
    private let number: Int
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let writer = DispatchQueue(label: "panel.rpc.write")
    private var next = 0
    private var closed = false
    private typealias Waiting = (CheckedContinuation<Object, Error>, DispatchWorkItem)
    private var pending: [Int: Waiting] = [:]

    init(runtime: Runtime, number: Int) {
        self.runtime = runtime
        self.number = number
    }

    func start() async throws {
        guard let exe = runtime.executable else { throw PanelError("Codex could not be found. Install ChatGPT or the Codex CLI.") }
        try runtime.prepareProfile(number)
        let home = runtime.profile(number)
        process.executableURL = exe
        process.arguments = runtime.arguments(number)
        process.currentDirectoryURL = home
        process.environment = runtime.environment(number)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let read = output.fileHandleForReading
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var framer = Framer()
            do {
                while true {
                    let chunk = read.availableData
                    if chunk.isEmpty { break }
                    let messages = try framer.feed(chunk)
                    DispatchQueue.main.async { [weak self] in messages.forEach { self?.receive($0) } }
                }
                DispatchQueue.main.async { [weak self] in self?.fail("The Codex connection closed. Try reconnecting.") }
            } catch {
                DispatchQueue.main.async { [weak self] in self?.fail("The Codex response could not be read. Check the CLI version.") }
            }
        }
        let response = try await request("initialize", [
            "clientInfo": ["name": "codex_panel", "title": "Codex Panel", "version": "1.0.0"]
        ], timeout: 20)
        if let actual = response["codexHome"] as? String,
           URL(fileURLWithPath: actual).resolvingSymlinksInPath().path != home.resolvingSymlinksInPath().path {
            stop()
            throw PanelError("Codex opened an unexpected profile folder. The connection was closed.")
        }
        send(["method": "initialized", "params": Object()])
    }

    func request(_ method: String, _ params: Object, timeout: TimeInterval) async throws -> Object {
        guard !closed, process.isRunning else { throw PanelError("Codex is offline.") }
        next += 1
        let id = next
        return try await withCheckedThrowingContinuation { c in
            let timer = DispatchWorkItem { [weak self] in
                self?.pending.removeValue(forKey: id)?.0.resume(throwing: PanelError("Codex timed out (\(method))."))
            }
            pending[id] = (c, timer)
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: timer)
            send(["id": id, "method": method, "params": params])
        }
    }

    private func receive(_ data: Object) {
        guard !closed else { return }
        if data["method"] != nil {
            onMessage?(data)
        } else if let id = data["id"] as? Int, let (continuation, timer) = pending.removeValue(forKey: id) {
            timer.cancel()
            if let error = data["error"] as? Object {
                continuation.resume(throwing: PanelError(error.string("message").nonempty ?? "The Codex request failed.", details:error))
            } else {
                continuation.resume(returning: data.object("result"))
            }
        }
    }

    func reply(_ id: Any, result: Object?) {
        if let result { send(["id": id, "result": result]) }
        else { send(["id": id, "error": ["code": -32601, "message": "Unsupported request"]]) }
    }

    private func send(_ object: Object) {
        guard !closed else { return }
        guard var data = try? JSONSerialization.data(withJSONObject: object) else {
            fail("The request could not be prepared.")
            return
        }
        data.append(10)
        let destination = input.fileHandleForWriting
        writer.async { [weak self, data] in
            do { try destination.write(contentsOf: data) }
            catch { DispatchQueue.main.async { [weak self] in self?.fail("The Codex connection was lost.") } }
        }
    }

    private func fail(_ message: String) {
        guard !closed else { return }
        let handler = onExit
        stop()
        handler?(message)
    }

    func stop() {
        guard !closed else { return }
        closed = true
        onMessage = nil
        onExit = nil
        for (c, timer) in pending.values {
            timer.cancel()
            c.resume(throwing: PanelError("The connection was closed."))
        }
        pending.removeAll()
        let destination = input.fileHandleForWriting
        writer.async { try? destination.close() }
        let task = process
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if task.isRunning { task.terminate() }
        }
    }
}
