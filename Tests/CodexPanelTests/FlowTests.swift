import XCTest
import AppKit
@testable import CodexPanel

@MainActor final class Stub: Connection {
    var onMessage: ((Object) -> Void)?
    var onExit: ((String) -> Void)?
    var requests: [(String,Object)] = []
    var replies: [Object] = []
    var email: String
    var active = true
    var working = false
    var stopped = false
    var fail: String?
    var identifier: String
    var turn = 0
    var info: Object { ["type":"chatgpt","email":email,"planType":"business"] }

    init(_ number:Int) {
        identifier = "thread-\(number)"
        email = "test-\(number)@example.invalid"
    }
    func start() async throws {}
    func request(_ method: String, _ params: Object, timeout: TimeInterval) async throws -> Object {
        requests.append((method,params))
        if fail == method { throw PanelError("Simulated error") }
        switch method {
        case "account/read": return active ? ["account":info] : ["account":NSNull()]
        case "account/login/start": return ["loginId":"login","authUrl":"https://auth.openai.com/example","userCode":""]
        case "account/logout": active = false; return [:]
        case "thread/start", "thread/resume":
            identifier = params.string("threadId").nonempty ?? identifier
            return ["thread":["id":identifier],"model":"demo","approvalPolicy":"on-request","approvalsReviewer":"user","sandbox":["type":"workspaceWrite"]]
        case "turn/start":
            turn += 1
            working = true
            return ["turn":["id": "turn-\(turn)","status":"inProgress"]]
        case "turn/interrupt": finish("interrupted"); return [:]
        case "thread/turns/list":
            return ["data":[["id":"historical","items":[["type":"agentMessage","id":"answer","text":"Historical reply"]]]]]
        case "model/list": return ["data":[["model":"demo","displayName":"Demo","isDefault":true,"defaultReasoningEffort":"medium"]]]
        default: return [:]
        }
    }
    func notify(_ name: String,_ params: Object) {
        var p = params
        p["threadId"] = p["threadId"] ?? identifier
        onMessage?(["method":name,"params":p])
    }
    func delta(_ value:String, thread: String? = nil) {
        notify("item/agentMessage/delta",["threadId":thread ?? identifier,"turnId":"turn-\(turn)","itemId":"r-\(turn)","delta":value])
    }
    func finish(_ state:String = "completed") {
        working = false
        notify("turn/completed",["turn":["id":"turn-\(turn)","status":state]])
    }
    func reply(_ id: Any, result: Object?) { replies.append(result ?? [:]) }
    func stop() { stopped = true }
}

@MainActor final class Lab {
    let runtime: Runtime
    let path: URL
    let suite: String
    let services: [Stub]
    let panel: Panel

    init() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CodexPanelTests-" + UUID().uuidString)
        let name = "local.test." + UUID().uuidString
        let rt = Runtime(home:directory.appendingPathComponent("primary"),root:directory.appendingPathComponent("secondary"),
                         executable:Runtime.local().executable,defaults:UserDefaults(suiteName:name)!)
        runtime = rt; suite = name; path = directory
        let mocks = (1...5).map(Stub.init)
        services = mocks
        panel = Panel(runtime:rt, factory:{ mocks[$0 - 1] })
    }
    func prepare() async {
        for a in panel.accounts { await a.connect() }
    }
    func close() {
        panel.quit()
        runtime.defaults.removePersistentDomain(forName:suite)
        try? FileManager.default.removeItem(at:path)
    }
}

final class FlowTests: XCTestCase {
    @MainActor func testFiveActivitiesStaySeparate() async {
        _ = NSApplication.shared
        let lab = Lab(); defer { lab.close() }
        await lab.prepare()
        XCTAssertEqual(lab.panel.connected,5)
        for a in lab.panel.accounts { a.draft = "task \(a.id)"; await a.post() }
        XCTAssertEqual(lab.panel.working,5)
        lab.panel.select(3)
        for index in [4,1,3,0,2] {
            let service = lab.services[index]
            service.delta("wrong thread",thread:"other")
            service.delta("message \(index)")
            service.delta(" ✅")
            service.notify("item/completed", ["item":["type":"agentMessage","id":"r-1","text":"message \(index) ✅"]])
            service.finish()
            service.delta("too late")
        }
        for a in lab.panel.accounts {
            XCTAssertEqual(a.transcript.entries.map(\.text),["task \(a.id)","message \(a.id-1) ✅"])
            XCTAssertFalse(a.busy)
            if a.id != 3 { XCTAssertTrue(a.unread) }
        }
        XCTAssertEqual(lab.panel.account.id,3)
    }

    @MainActor func testManualHandoffPreservesProjectAndRedactsSecrets() async {
        let lab = Lab(); defer { lab.close() }
        await lab.prepare()
        let source = lab.panel.accounts[0], target = lab.panel.accounts[1]
        source.draft = "Speed up search, API_KEY=abc123"
        await source.post()
        let rpc = lab.services[0]
        rpc.notify("item/completed",["item":["type":"commandExecution","id":"cmd","command":"swift test","aggregatedOutput":"Sensitive diagnostic","exitCode":0] as Object])
        rpc.notify("item/completed",["item":["type":"fileChange","id":"patch","changes":[["path":source.project.path + "/app.swift","diff":"private diff"]]] as Object])
        rpc.delta("The next step is to verify the filter.")
        rpc.finish("failed")
        let handoff = await source.prepareHandoff()
        XCTAssertTrue(handoff.contains("Speed up search"))
        XCTAssertTrue(handoff.contains("app.swift"))
        XCTAssertTrue(handoff.contains("swift test"))
        XCTAssertTrue(handoff.contains("verify the filter"))
        XCTAssertTrue(handoff.contains("incomplete"))
        for value in ["abc123","Sensitive diagnostic","private diff"] { XCTAssertFalse(handoff.contains(value)) }
        XCTAssertFalse(lab.services[1].working)
        await lab.panel.transfer(from:source,to:target, context:handoff,prompt:"Continue where we left off")
        XCTAssertEqual(lab.panel.selected,2)
        XCTAssertEqual(source.project.path,target.project.path)
        XCTAssertNotEqual(source.threadID,target.threadID)
        XCTAssertTrue(target.busy)
        XCTAssertFalse(source.busy)
        XCTAssertEqual(source.transcript.entries.map(\.id),target.prior.map(\.id))
        XCTAssertTrue(target.prior.allSatisfy { $0.details.isEmpty })
        let body = lab.services[1].requests.first { $0.0 == "turn/start" }?.1
        let text = body?.rows("input").first?.string("text") ?? ""
        XCTAssertEqual(Handoff.split(text)?.0,handoff)
        XCTAssertEqual(Handoff.split(text)?.1,"Continue where we left off")
        XCTAssertEqual(lab.services[0].requests.filter { $0.0 == "turn/start" }.count,1)
        lab.services[1].finish()
        let repeated = await target.prepareHandoff()
        XCTAssertTrue(repeated.contains("Speed up search"))
        XCTAssertFalse(repeated.contains(Handoff.opening))
    }

    @MainActor func testNoOverwriteAndFolderCollision() async {
        let lab = Lab(); defer { lab.close() }
        await lab.prepare()
        let source = lab.panel.accounts[0], target = lab.panel.accounts[1]
        target.draft = "keep"
        await lab.panel.transfer(from:source,to:target,context:"context",prompt:"continue")
        XCTAssertEqual(target.draft,"keep")
        XCTAssertTrue(lab.services[1].requests.allSatisfy { $0.0 != "turn/start" })
        source.draft = "update"; await source.post()
        target.selectProject(source.project)
        XCTAssertEqual(lab.panel.conflicts(with:target)?.id,1)
        target.readOnly = true
        XCTAssertNil(lab.panel.conflicts(with:target))
        XCTAssertTrue(Runtime.overlaps(source.project.appendingPathComponent("nested"),target.project))
        XCTAssertFalse(Runtime.overlaps(URL(fileURLWithPath:"/tmp/work"),URL(fileURLWithPath:"/tmp/work-2")))
    }

    @MainActor func testApprovalRoutingInterruptAndStaleMessages() async {
        let lab = Lab(); defer { lab.close() }
        await lab.prepare()
        let account = lab.panel.account, service = lab.services[0]
        account.draft = "hello"; await account.post()
        service.onMessage?(["id":55,"method":"item/commandExecution/requestApproval","params":["threadId":account.threadID,"turnId":account.turnID,"command":"swift test"]])
        XCTAssertTrue(service.replies.isEmpty)
        guard let decision = account.pending.first else { return XCTFail("missing decision") }
        lab.panel.select(4)
        account.decide(decision,allow:false)
        account.decide(decision,allow:true)
        XCTAssertEqual(service.replies.map { $0.string("decision") },["decline"])
        service.onMessage?(["id":56,"method":"item/commandExecution/requestApproval","params":["threadId":"another"]])
        XCTAssertEqual(service.replies.last?.string("decision"),"decline")
        await account.interrupt()
        XCTAssertFalse(account.busy)
        XCTAssertEqual(account.transcript.entries.last?.text,"Stopped.")
        account.draft = "next"; await account.post()
        service.notify("turn/completed",["turn":["id":"turn-1","status":"completed"]])
        XCTAssertTrue(account.busy)
    }

    @MainActor func testLoginBindsOnlyCorrectIdAndLogoutIsScoped() async {
        let lab = Lab(); defer { lab.close() }
        let a = lab.panel.accounts[1], rpc = lab.services[1]
        rpc.active = false
        a.openBrowser = { _ in true }
        await a.login()
        XCTAssertEqual(a.status,.signingIn)
        rpc.notify("account/login/completed",["loginId":"other","success":true])
        XCTAssertNil(a.identity)
        rpc.active = true
        rpc.notify("account/login/completed",["loginId":"login","success":true])
        for _ in 0..<20 where a.status != .ready { await Task.yield() }
        XCTAssertEqual(a.identity?.email,rpc.email)
        let before = lab.runtime.profile(2)
        await a.unlink()
        XCTAssertNotEqual(before,lab.runtime.profile(2))
        XCTAssertNil(a.identity)
        XCTAssertEqual(a.status,.vacant)
        await lab.panel.accounts[0].connect()
        await lab.panel.accounts[0].unlink()
        XCTAssertFalse(lab.services[0].requests.contains { $0.0 == "account/logout" })
    }

    @MainActor func testIdentityChangeFailsClosed() async {
        let lab = Lab(); defer { lab.close() }
        await lab.prepare()
        lab.services[0].email = "different@example.invalid"
        let a = lab.panel.account
        a.draft = "private"
        await a.post()
        XCTAssertEqual(a.status,.offline)
        XCTAssertFalse(lab.services[0].working)
        XCTAssertEqual(a.draft,"private")
    }

    @MainActor func testHistoryResumesOnlyAfterUserSubmits() async throws {
        let lab = Lab(); defer { lab.close() }
        await lab.prepare()
        try lab.runtime.prepareWorkspace(1)
        let account = lab.panel.account
        let chat = try XCTUnwrap(Conversation(["id":"abc","preview":"Merhaba","cwd":account.project.path]))
        await account.open(chat)
        XCTAssertEqual(account.transcript.entries.first?.text,"Historical reply")
        XCTAssertFalse(lab.services[0].requests.contains { $0.0 == "thread/resume" })
        account.draft = "continue"
        await account.post()
        XCTAssertTrue(lab.services[0].requests.contains { $0.0 == "thread/resume" && $0.1.string("threadId") == "abc" })
        XCTAssertEqual(account.threadID,"abc")
    }

    @MainActor func testPrimaryCanUseIsolatedProfileWithoutLogout() async throws {
        let lab = Lab(); defer { lab.close() }
        let account = lab.panel.account
        await account.connect()
        let primary = lab.runtime.profile(1)
        XCTAssertTrue(account.usesMain)
        await account.togglePrimaryStorage()
        XCTAssertFalse(account.usesMain)
        XCTAssertNotEqual(primary,lab.runtime.profile(1))
        XCTAssertTrue(lab.runtime.arguments(1).contains("cli_auth_credentials_store=\"file\""))
        XCTAssertFalse(lab.services[0].requests.contains { $0.0 == "account/logout" })
        await account.togglePrimaryStorage()
        XCTAssertTrue(account.usesMain)
        XCTAssertEqual(lab.runtime.profile(1),primary)
        XCTAssertEqual(account.status,.ready)
    }

    @MainActor func testTransferLinksSurviveRestartAndRespectIdentity() async throws {
        _ = NSApplication.shared
        let lab = Lab(); defer { lab.close() }
        await lab.prepare()
        let a = lab.panel.accounts[0], b = lab.panel.accounts[1]
        a.draft = "Not copied to metadata"
        await a.post()
        lab.services[0].finish()
        await lab.panel.transfer(from:a,to:b,context:"edited private text",prompt:"Proceed")
        lab.services[1].finish()
        let link = try XCTUnwrap(lab.panel.links.first)
        XCTAssertEqual(lab.panel.neighbours.count,1)
        await lab.panel.navigate(to:link.source)
        XCTAssertEqual(lab.panel.selected,1)
        await lab.panel.navigate(to:link.target)
        XCTAssertEqual(lab.panel.selected,2)
        let second = Panel(runtime:lab.runtime, factory:{ Stub($0) })
        defer { second.quit() }
        XCTAssertEqual(second.links.first?.source,link.source)
        XCTAssertEqual(second.links.first?.target,link.target)
        let plain = String(decoding:try XCTUnwrap(lab.runtime.defaults.data(forKey:TransferLink.key)),as:UTF8.self)
        XCTAssertFalse(plain.contains("Not copied"))
        XCTAssertFalse(plain.contains("private text"))
        XCTAssertFalse(plain.contains("@"))
        a.identity = Identity(["type":"chatgpt","email":"someoneelse@example.invalid","planType":"plus"])
        await lab.panel.navigate(to:link.source)
        XCTAssertEqual(lab.panel.selected,2)
        XCTAssertFalse(b.notice.isEmpty)
    }

    @MainActor func testTurnStartFailureRetainsDraftAndAttachments() async {
        let lab = Lab(); defer { lab.close() }
        await lab.prepare()
        let a = lab.panel.account
        lab.services[0].fail = "turn/start"
        a.draft = "save me"; a.images = [lab.path.appendingPathComponent("sample.png")]
        await a.post()
        XCTAssertEqual(a.draft,"save me")
        XCTAssertEqual(a.images.count,1)
        XCTAssertTrue(a.free)
        XCTAssertTrue(a.transcript.entries.last?.failed == true)
    }
}
