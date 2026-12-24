import XCTest
import SwiftUI
@testable import CodexPanel

final class ScreenTests: XCTestCase {
    @MainActor func testPanelLayouts() async throws {
        _ = NSApplication.shared
        let lab = Lab()
        defer { lab.close() }
        let p = lab.panel
        let output = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".build/screens")
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        func capture<T:View>(_ content:T, _ file:String, dark:Bool = false, width:Int = 1120, height:Int = 750) async throws {
            let host = NSHostingView(rootView:content.environment(\.colorScheme, dark ? .dark : .light).frame(width:CGFloat(width),height:CGFloat(height)))
            host.frame = NSRect(x:0,y:0,width:width,height:height)
            let win = NSWindow(contentRect:host.frame,styleMask:[.borderless],backing:.buffered,defer:false)
            win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            win.contentView = host
            host.layoutSubtreeIfNeeded()
            win.displayIfNeeded()
            try await Task.sleep(for:.milliseconds(140))
            host.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in:host.bounds))
            host.cacheDisplay(in:host.bounds,to:rep)
            let data = try XCTUnwrap(rep.representation(using:.png,properties:[:]))
            XCTAssertGreaterThan(data.count,15000)
            try data.write(to:output.appendingPathComponent(file+".png"))
            win.orderOut(nil)
        }
        await p.account.connect()
        await p.account.fetchModels()
        p.account.models = [CatalogModel(["model":"demo","displayName":"Codex","supportedReasoningEfforts":[["reasoningEffort":"high"]],"defaultReasoningEffort":"high"])!]
        p.account.history = ["Improve search","Run performance tests","Panel design"].enumerated().map {
            Conversation(["id":"chat-\($0.offset)","preview":$0.element,"cwd":"/tmp"])!
        }
        try await capture(Root(panel:p),"welcome")
        p.select(2)
        try await capture(Root(panel:p),"login",dark:true,width:950,height:660)
        await lab.prepare()
        p.select(1)
        p.account.draft = "Speed up search and test the filters."
        await p.account.post()
        lab.services[0].delta("Added paginated search and three **filter** tests.")
        lab.services[0].finish()
        try await capture(Root(panel:p),"chat",width:950,height:660)
        try await capture(TransferSheet(panel:p,source:p.account),"transfer",width:660,height:620)
        let source = p.account
        let target = p.accounts[1]
        target.threadID = "linked-example"
        if let from = ThreadRef(source), let to = ThreadRef(target) {
            p.remember(from,to)
        }
        target.saveAlias("Design")
        p.showingShared = true
        try await capture(Root(panel:p),"shared-chats",dark:true)
        p.showingShared = false
        source.ordinaryUsageAllowed = false
        target.updateUsage(["primary":["usedPercent":38]])
        try await capture(Root(panel:p),"quota-banner",width:950,height:660)
        p.overview = true
        try await capture(Root(panel:p),"overview",dark:true)
    }
}
