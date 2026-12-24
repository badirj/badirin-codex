import XCTest
@testable import CodexPanel

final class RuntimeTests: XCTestCase {
    func testFramingAcrossByteBoundariesAndCoalescedLines() throws {
        let bytes = Data("{\"id\":6,\"result\":{\"text\":\"🌊 çğş\"}}\n{\"method\":\"second\"}\n".utf8)
        for split in 0...bytes.count {
            var decoder = Framer()
            let first = try decoder.feed(bytes.prefix(split))
            let last = try decoder.feed(bytes.suffix(bytes.count - split))
            let result = first + last
            XCTAssertEqual(result.count,2)
            XCTAssertEqual(result.first?.object("result").string("text"),"🌊 çğş")
            XCTAssertEqual(result.last?.string("method"),"second")
        }
    }

    func testOnlyOfficialLoginURLs() {
        for link in ["https://auth.openai.com/authorize","https://chatgpt.com/login","https://platform.openai.com/device"] {
            XCTAssertNotNil(Runtime.loginURL(link))
        }
        for link in ["file:///tmp/auth","javascript:void(0)","http://chatgpt.com","https://openai.com.invalid","https://a@chatgpt.com","https://xopenai.com"] {
            XCTAssertNil(Runtime.loginURL(link))
        }
    }

    @MainActor func testFreshHomesDoNotInheritTokens() throws {
        let lab = Lab(); defer { lab.close() }
        let r = lab.runtime
        var locations = Set<String>()
        for i in 1...5 {
            try r.prepareProfile(i)
            let dir = r.profile(i)
            let env = r.environment(i)
            XCTAssertTrue(locations.insert(dir.path).inserted)
            XCTAssertEqual(env["CODEX_HOME"],dir.path)
            XCTAssertEqual(env["CODEX_SQLITE_HOME"],dir.path)
            for name in ["OPENAI_API_KEY","CODEX_API_KEY","CODEX_ACCESS_TOKEN","CODEX_THREAD_ID","CODEX_REMOTE","OPENAI_BASE_URL"] {
                XCTAssertNil(env[name])
            }
            XCTAssertThrowsError(try Runtime.checkProject(dir,runtime:r))
            if i > 1 {
                let attributes = try FileManager.default.attributesOfItem(atPath:dir.path)
                XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue,0o700)
            }
        }
        try FileManager.default.createSymbolicLink(at:r.profile(6),withDestinationURL:r.profile(2))
        XCTAssertThrowsError(try r.prepareProfile(6))
    }

    func testLargeHistoryAndRedaction() {
        let huge = Array(0...350).map {
            Entry(id:"\($0)",kind:$0.isMultiple(of:2) ? .user : .answer,
                  text:"İstek \($0) " + String(repeating:"ş", count:380))
        }
        let packet = Handoff.render(entries:huge,folder:URL(fileURLWithPath:"/test"))
        XCTAssertLessThanOrEqual(packet.count,Handoff.limit)
        XCTAssertTrue(packet.contains("İstek 0 "))
        XCTAssertTrue(packet.contains("İstek 350 "))
        XCTAssertFalse(Handoff.redact("Bearer example-example-example").contains("example"))
        XCTAssertFalse(Handoff.redact("password=deneme").contains("deneme"))
        XCTAssertFalse(Handoff.redact("-----BEGIN PRIVATE KEY-----\nexample\n-----END PRIVATE KEY-----").contains("example"))
    }

    @MainActor func testFiveLocalCodexProcesses() async throws {
        let lab = Lab(); defer { lab.close() }
        let rt = lab.runtime
        guard rt.executable != nil else { throw XCTSkip("CLI is not installed") }
        let connections = (1...5).map { CodexConnection(runtime:rt,number:$0) }
        defer { connections.forEach { $0.stop() } }
        let launches = connections.map { service in Task { try await service.start() } }
        for t in launches { try await t.value }
        for service in connections {
            let account = try await service.call("account/read",["refreshToken":false])
            XCTAssertTrue(account["account"] is NSNull)
            let list = try await service.call("thread/list",["limit":1,"sourceKinds":["cli","vscode","appServer"]])
            XCTAssertTrue(list.rows("data").isEmpty)
        }
        let models = try await connections[0].call("model/list",["limit":50])
        XCTAssertFalse(models.rows("data").compactMap(CatalogModel.init).isEmpty)
        try rt.prepareWorkspace(1)
        let session = try await connections[0].call("thread/start",[
            "ephemeral":true, "cwd":rt.workspace(1).path, "sandbox":"workspace-write",
            "approvalPolicy":"on-request","approvalsReviewer":"user"
        ])
        XCTAssertFalse(session.object("thread").string("id").isEmpty)
        XCTAssertEqual(session.object("sandbox").string("type"),"workspaceWrite")
        XCTAssertEqual(session.string("approvalPolicy"),"on-request")
        XCTAssertEqual(session.string("approvalsReviewer"),"user")
    }

    @MainActor func testLocalBrowserLoginCanBeStartedAndCancelled() async throws {
        let lab = Lab(); defer { lab.close() }
        guard lab.runtime.executable != nil else { throw XCTSkip("CLI unavailable") }
        let client = CodexConnection(runtime:lab.runtime,number:3)
        defer { client.stop() }
        try await client.start()
        let details = try await client.call("account/login/start",["type":"chatgpt"])
        XCTAssertTrue(Runtime.loginURL(details.string("authUrl")) != nil)
        let id = details.string("loginId")
        XCTAssertFalse(id.isEmpty)
        _ = try await client.call("account/login/cancel",["loginId":id])
        let state = try await client.call("account/read",["refreshToken":false])
        XCTAssertTrue(state["account"] is NSNull)
    }
}
