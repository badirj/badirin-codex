import AppKit
import XCTest
@testable import CodexPanel

final class LiveAccountTests: XCTestCase {
    /// Opt-in because this uses the signed-in profiles and sends real model requests.
    @MainActor func testFiveAccountsAndHandoff() async throws {
        guard ProcessInfo.processInfo.environment["CODEX_PANEL_LIVE_TEST"] == "1" else {
            throw XCTSkip("Set CODEX_PANEL_LIVE_TEST=1 to use five signed-in profiles.")
        }
        _ = NSApplication.shared
        let installed = Runtime.local()
        let suite = "app.codexpanel.local"
        let preferences = try XCTUnwrap(UserDefaults(suiteName:suite))
        let tempSuite = "app.codexpanel.live-test." + UUID().uuidString
        let testPreferences = try XCTUnwrap(UserDefaults(suiteName:tempSuite))
        for key in ["independentFirstProfile"] + (1...5).map({ installed.key($0,"generation") }) {
            if let value = preferences.object(forKey:key) { testPreferences.set(value,forKey:key) }
        }
        let runtime = Runtime(home:installed.home,root:installed.root,executable:installed.executable,defaults:testPreferences)
        let panel = Panel(runtime:runtime)
        let run = FileManager.default.temporaryDirectory.appendingPathComponent("codex-panel-live-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:run,withIntermediateDirectories:false)
        defer {
            panel.quit()
            try? FileManager.default.removeItem(at:run)
            testPreferences.removePersistentDomain(forName:tempSuite)
        }

        let connections = panel.accounts.map { item in Task { await item.connectIfKnown() } }
        for task in connections { await task.value }
        try require(panel.connected == 5,"Five profiles must be signed in.")
        let identities = Set(panel.accounts.compactMap { $0.identity?.email.nonempty?.lowercased() })
        try require(identities.count == 5,"Expected five distinct signed-in accounts.")
        let catalog = panel.accounts.map { item in Task { await item.fetchModels() } }
        for task in catalog { await task.value }

        let markers = (1...5).map { "LIVE-\($0)-" + UUID().uuidString.prefix(8) }
        let results = (1...5).map { slot in slot * 17 + 9 }
        for (index, account) in panel.accounts.enumerated() {
            let folder = run.appendingPathComponent("account-\(account.id)")
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            try "project_code=\(markers[index])\norders=\(results[index] - 3),1,2\n"
                .write(to:folder.appendingPathComponent("report.txt"),atomically:true,encoding:.utf8)
            account.selectProject(folder)
            account.readOnly = true
            if let model = account.models.first(where:{ $0.id == "gpt-6.2-sol" }) {
                account.changeModel(model)
            }
            account.draft = """
                Read report.txt in this project using a shell read command. Compute the sum of its orders.
                In your final response print the project_code and the total as CODE | TOTAL.
                Use only this project folder. Make no changes. Do not ask for permission.
                """
        }
        let jobs = panel.accounts.map { item in Task { await item.post() } }
        var peak = 0
        for _ in 0..<900 {
            let active = panel.accounts.filter { $0.busy && !$0.turnID.isEmpty }.count
            peak = max(peak,active)
            if panel.accounts.allSatisfy({ $0.free }) && panel.accounts.allSatisfy({ !$0.transcript.entries.isEmpty || !$0.notice.isEmpty }) { break }
            try await Task.sleep(for:.milliseconds(100))
        }
        for job in jobs { await job.value }
        print("Live check: \(panel.connected) distinct profiles, peak \(peak) accepted concurrent turns.")
        XCTAssertEqual(peak,5,"Expected five active server turns at once.")
        let threadIDs = Set(panel.accounts.map(\.threadID))
        try require(threadIDs.count == 5 && !threadIDs.contains(""),"A profile did not get a distinct thread.")
        for (index, account) in panel.accounts.enumerated() {
            let final = account.transcript.entries.last(where:{ $0.kind == .answer })?.text ?? ""
            let anyFailure = account.transcript.entries.contains(where:{ $0.kind == .note && $0.failed })
            let correct = final.contains(markers[index]) && final.contains("| \(results[index])")
            let mixed = markers.enumerated().contains { $0.offset != index && final.contains($0.element) }
            print("Account \(account.id): completed=\(account.free && !anyFailure), correct=\(correct), other account marker=\(mixed)")
            XCTAssertTrue(account.free && !anyFailure && account.notice.isEmpty,"Account \(account.id) did not complete.")
            XCTAssertTrue(correct && !mixed,"Account \(account.id) returned the wrong report.")
        }

        let source = panel.accounts[4]
        let target = panel.accounts[1]
        let original = source.threadID
        let context = await source.prepareHandoff()
        try require(context.contains(markers[4]),"Source marker was missing from the handoff preview.")
        await panel.transfer(from:source,to:target,context:context,prompt:"Use only the handoff. Repeat its reported project code and total as CODE | TOTAL. Do not use tools.")
        for _ in 0..<900 where !target.free { try await Task.sleep(for:.milliseconds(100)) }
        let final = target.transcript.entries.last(where:{ $0.kind == .answer })?.text ?? ""
        try require(final.contains(markers[4]) && final.contains("| \(results[4])"),"The destination did not reproduce the source result.")
        XCTAssertFalse(final.contains(markers[1]))
        XCTAssertEqual(target.project.path,source.project.path)
        XCTAssertFalse(threadIDs.contains(target.threadID),"Handoff should open a new destination thread.")
        XCTAssertEqual(source.threadID,original)
        let link = try XCTUnwrap(panel.links.last)
        XCTAssertEqual(link.source.slot,5)
        XCTAssertEqual(link.target.slot,2)
        await panel.navigate(to:link.source)
        XCTAssertEqual(panel.selected,5)
        await panel.navigate(to:link.target)
        XCTAssertEqual(panel.selected,2)
        print("Live check: handoff 5 → 2, retained source result and project, verified both linked chats.")
    }

    private func require(_ condition: Bool, _ message: String) throws {
        guard condition else { throw PanelError(message) }
    }
}
