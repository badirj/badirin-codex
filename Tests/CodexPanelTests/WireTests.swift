import XCTest
import AppKit
@testable import CodexPanel

// Login is simulated. All thread, turn and history calls run on the installed CLI.
@MainActor private final class LocalBridge: Connection {
    let connection: CodexConnection
    let number: Int
    var onMessage: ((Object) -> Void)?
    var onExit: ((String) -> Void)?
    var loginReady = false
    init(runtime: Runtime, number: Int) {
        connection = CodexConnection(runtime:runtime,number:number)
        self.number = number
        connection.onMessage = { [weak self] data in self?.onMessage?(data) }
        connection.onExit = { [weak self] text in self?.onExit?(text) }
    }
    func start() async throws {
        try await connection.start()
        let info = try await connection.call("account/read",["refreshToken":false])
        guard info["account"] is NSNull, info["requiresOpenaiAuth"] as? Bool == false else {
            throw PanelError("Test provider not configured")
        }
    }
    func request(_ method:String,_ params:Object,timeout:TimeInterval) async throws -> Object {
        if method == "account/read" {
            return ["account":["type":"chatgpt","email":"\(number)@example.invalid","planType":"business"]]
        }
        if method == "turn/start" && !loginReady { throw PanelError("Refused non-local test") }
        var params = params
        if method == "thread/start" || method == "thread/resume" {
            params["modelProvider"] = "localfixture"
            params["model"] = "panel-fixture"
        }
        let response = try await connection.request(method,params,timeout:timeout)
        if method == "thread/start" || method == "thread/resume" {
            loginReady = response.string("modelProvider") == "localfixture"
        }
        return response
    }
    func reply(_ id: Any, result:Object?) { connection.reply(id,result:result) }
    func stop() { connection.stop() }
}

final class WireTests: XCTestCase {
    @MainActor func testLiveCLIWithLoopbackResponses() async throws {
        _ = NSApplication.shared
        let lab = Lab()
        defer { lab.close() }
        let rt = lab.runtime
        guard rt.executable != nil else { throw XCTSkip("Codex CLI not installed") }
        let python = Process()
        let pipe = Pipe()
        python.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        python.arguments = [URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("scripts/mock_responses.py").path]
        python.standardOutput = pipe
        try python.run()
        defer { if python.isRunning { python.terminate() } }
        let port = try XCTUnwrap(Int(String(decoding:pipe.fileHandleForReading.availableData,as:UTF8.self).trimmed))
        for i in 1...2 {
            try rt.prepareProfile(i)
            let config = """
            model = "panel-fixture"
            model_provider = "localfixture"
            [model_providers.localfixture]
            name = "Local test"
            base_url = "http://127.0.0.1:\(port)/v1"
            wire_api = "responses"
            request_max_retries = 0
            stream_max_retries = 0
            """
            try config.write(to:rt.profile(i).appendingPathComponent("config.toml"),atomically:true,encoding:.utf8)
        }
        let p = Panel(runtime:rt,factory:{ LocalBridge(runtime:rt,number:$0) })
        defer { p.quit() }
        let a = p.accounts[0], b = p.accounts[1]
        func waitForReply(_ item:Account) async throws {
            for _ in 0..<180 where !item.free { try await Task.sleep(for:.milliseconds(100)) }
            XCTAssertTrue(item.free)
            XCTAssertTrue(item.notice.isEmpty, item.notice)
            XCTAssertFalse(item.transcript.entries.contains { $0.failed },item.transcript.entries.filter { $0.failed }.map(\.text).joined())
        }
        await a.connect(); await b.connect()
        XCTAssertEqual(p.connected,2,a.notice + b.notice)
        a.draft = "Test question"
        await a.post()
        try await waitForReply(a)
        XCTAssertEqual(a.transcript.entries.map(\.text),["Test question","Local test complete."])
        let context = await a.prepareHandoff()
        await p.transfer(from:a,to:b,context:context,prompt:"Continue")
        try await waitForReply(b)
        XCTAssertEqual(b.transcript.entries.last?.text,"Handoff received.")
        XCTAssertEqual(b.project.path,a.project.path)
        XCTAssertNotEqual(a.threadID,b.threadID)
        try await Task.sleep(for:.milliseconds(500))
        await b.refreshHistory()
        guard let thread = b.history.first(where:{ $0.id == b.threadID }) else { return XCTFail("Missing history: " + b.historyNote) }
        b.resetThread()
        try await Task.sleep(for:.milliseconds(180))
        await b.open(thread)
        XCTAssertTrue(b.notice.isEmpty, b.notice)
        XCTAssertEqual(b.transcript.entries.last?.text,"Handoff received.")
        XCTAssertEqual(Handoff.split(b.transcript.entries.first?.text ?? "")?.1,"Continue")
        b.draft = "Continue 2"
        await b.post()
        try await waitForReply(b)
        XCTAssertEqual(b.transcript.entries.count,4)
        XCTAssertEqual(b.threadID,thread.id)
        let link = try XCTUnwrap(p.links.first)
        a.resetThread()
        await p.navigate(to:link.source)
        XCTAssertEqual(p.selected,1)
        XCTAssertEqual(a.transcript.entries.last?.text,"Local test complete.")
        await p.navigate(to:link.target)
        XCTAssertEqual(p.selected,2)
        XCTAssertEqual(b.threadID,thread.id)
    }
}
