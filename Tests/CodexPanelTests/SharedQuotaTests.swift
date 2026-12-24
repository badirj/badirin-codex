import AppKit
import XCTest
@testable import CodexPanel

final class SharedQuotaTests: XCTestCase {
    @MainActor func testUsageLimitRecommendsOnlyAvailableAccountsAndNeverSendsAutomatically() async throws {
        _ = NSApplication.shared
        let lab = Lab()
        defer { lab.close() }
        await lab.prepare()
        let source = lab.panel.accounts[0]
        let blocked = lab.panel.accounts[1]
        let available = lab.panel.accounts[2]
        let busy = lab.panel.accounts[3]
        let draft = lab.panel.accounts[4]

        func usage(_ remaining: Int) -> Object {
            ["primary":["usedPercent":100-remaining, "resetsAt":Date().timeIntervalSince1970 + 300]]
        }
        blocked.updateUsage(usage(0))
        available.updateUsage(usage(62))
        busy.updateUsage(usage(99))
        busy.busy = true
        draft.updateUsage(usage(95))
        draft.draft = "Keep this draft"
        source.draft = "Read the local report"
        await source.post()
        lab.services[0].notify("turn/completed", [
            "turn":["id":source.turnID, "status":"failed",
                    "error":["codexErrorInfo":"usageLimitExceeded", "message":"Limit reached"]]
        ])
        XCTAssertTrue(source.quotaReached)
        XCTAssertEqual(lab.panel.recommendHandoff(from:source)?.id,available.id)
        XCTAssertFalse(lab.services[2].requests.contains { $0.0 == "turn/start" })
        let context = await source.prepareHandoff()
        await lab.panel.transfer(from:source,to:blocked,context:context,prompt:"Continue")
        XCTAssertFalse(lab.services[1].requests.contains { $0.0 == "turn/start" })
        await lab.panel.transfer(from:source,to:available,context:context,prompt:"Continue")
        XCTAssertTrue(lab.services[2].requests.contains { $0.0 == "turn/start" })
        XCTAssertEqual(lab.panel.links.count,1)
        XCTAssertEqual(draft.draft,"Keep this draft")
    }

    func testQuotaRejectsStaleReportsAndIgnoresUnrelatedErrors() {
        let now = Date()
        let expired = QuotaSnapshot(["primary":["usedPercent":32,"resetsAt":now.timeIntervalSince1970 - 1]],now:now)
        XCTAssertNil(expired.remaining(at:now))
        let stale = QuotaSnapshot(["primary":["usedPercent":15]],now:now.addingTimeInterval(-301))
        XCTAssertNil(stale.remaining(at:now))
        let limited = QuotaSnapshot(["spendControlReached":true],now:now)
        XCTAssertEqual(limited.remaining(at:now),0)
        XCTAssertFalse(QuotaSnapshot.isLimitError(["codexErrorInfo":"contextWindowExceeded"]))
        XCTAssertTrue(QuotaSnapshot.isLimitError(["data":["codexErrorInfo":"rateLimitExceeded"]]))
    }

    @MainActor func testChainedHandoffsAreOneSharedChatWithParticipants() async throws {
        let lab = Lab()
        defer { lab.close() }
        await lab.prepare()
        let a = lab.panel.accounts[0], b = lab.panel.accounts[1], c = lab.panel.accounts[2]
        for (item,id) in [(a,"one"),(b,"two"),(c,"three")] { item.threadID = id }
        a.threadName = "Original project chat"
        c.saveAlias("Design")
        let one = try XCTUnwrap(ThreadRef(a)), two = try XCTUnwrap(ThreadRef(b)), three = try XCTUnwrap(ThreadRef(c))
        lab.panel.remember(one,two)
        lab.panel.remember(two,three)
        let group = try XCTUnwrap(lab.panel.sharedChats.first)
        XCTAssertEqual(lab.panel.sharedChats.count,1)
        XCTAssertEqual(group.title,a.threadName)
        XCTAssertEqual(Set(group.threads),Set([one,two,three]))
        XCTAssertEqual(lab.panel.participants("two",in:b),"test-1, test-2, Design")
        b.identity = Identity(["type":"chatgpt","email":"different@example.invalid"])
        XCTAssertNil(lab.panel.participants("two",in:b))
        XCTAssertTrue(lab.panel.participants(group.threads).contains("Account 2 (disconnected)"))
    }
}
