import XCTest

/// 像顧店的人一樣把 App 走一遍：每一頁從上捲到下拍下來；再把網路關掉、變慢，看每個地方說什麼
final class WalkUITests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "tw.studiox.console")
    private let net = "/tmp/studiox-net.txt"
    private let label = ProcessInfo.processInfo.environment["SHOT_LABEL"] ?? "iphone"
    private var log = ""

    override func setUp() {
        continueAfterFailure = true
        setNet("on")
    }

    private func setNet(_ s: String) { try! s.write(toFile: net, atomically: true, encoding: .utf8) }

    private func shot(_ name: String, wait: TimeInterval = 0.8) {
        Thread.sleep(forTimeInterval: wait)
        try? FileManager.default.createDirectory(atPath: "/tmp/walk-shots", withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/walk-shots/\(label)-\(name).png"))
    }

    private func launch(_ args: [String], wait: TimeInterval = 7) {
        app.terminate()
        app.launchArguments = ["-demo", "-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW"] + args
        app.launch()
        Thread.sleep(forTimeInterval: wait)
    }

    private func drag(_ from: CGFloat, _ to: CGFloat) {
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: from))
        a.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: to)), withVelocity: .slow, thenHoldForDuration: 0.25)
    }

    /// 從上捲到下，一頁一張（最多 max 張）
    private func scroll(_ name: String, max: Int = 6) {
        var last = Data()
        for i in 0..<max {
            Thread.sleep(forTimeInterval: 0.6)
            let png = XCUIScreen.main.screenshot().pngRepresentation
            if png == last { break }
            last = png
            shot("\(name)-\(i)", wait: 0)
            drag(0.78, 0.18)
        }
    }

    private func text(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }
    private func tap(_ s: String) {
        let e = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch
        XCTAssert(e.waitForExistence(timeout: 8), "找不到 \(s)")
        if e.exists { e.tap() }
    }

    func test1Walk() {
        launch([], wait: 13); scroll("home", max: 6)
        launch(["-demoTab", "sites"]); scroll("sites", max: 3)
        launch(["-demoRoute", "site"], wait: 10); scroll("site", max: 9)
        launch(["-demoTab", "orders"]); scroll("orders", max: 3)
        launch(["-demoRoute", "order"]); scroll("order", max: 6)
        launch(["-demoTab", "inbox"]); scroll("inbox", max: 4)
        launch(["-demoRoute", "thread"]); shot("thread")
        launch(["-demoRoute", "line"]); shot("line")
        launch(["-demoRoute", "mailbox"]); shot("mailbox")
        launch(["-demoTab", "search"]); shot("search")
        launch(["-demoTab", "account"]); scroll("account", max: 8)
        launch(["-demoRoute", "products"]); scroll("products", max: 2)
        launch(["-demoRoute", "product"]); scroll("product", max: 6)
        launch(["-demoRoute", "member"]); scroll("member", max: 4)
        launch(["-demoRoute", "report"]); scroll("report", max: 6)
        launch(["-demoRoute", "traffic"]); scroll("traffic", max: 6)
        launch(["-demoRoute", "console"]); scroll("console", max: 3)
        launch(["-demoRoute", "xena"]); shot("xena")
        launch(["-demoVoice", "YES"], wait: 10); shot("voice")
    }

    /// 沒有網路
    func test2Offline() {
        // 開著 App 時斷網，再到每一頁
        launch([], wait: 12)
        setNet("off")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        shot("off-home-refresh", wait: 4)
        scroll("off-home", max: 4)
        tap("訂單"); shot("off-orders", wait: 3)
        tap("收件匣"); shot("off-inbox", wait: 3)
        tap("網站"); shot("off-sites", wait: 3)
        // 打字問 Xena
        launchKeepingNet()
        // 冷啟動就沒網路
        setNet("off")
        launch([], wait: 8); shot("off-cold")
        tap("再試一次"); shot("off-cold-retry", wait: 3)
    }

    private func launchKeepingNet() {
        setNet("on")
        launch(["-demoTab", "orders"], wait: 8)
        shot("off-orders-before")
        setNet("off")
        tap("問問Xena")
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssert(field.waitForExistence(timeout: 6))
        field.tap()
        for (i, line) in ["打開訂單", "有幾筆等出貨？", "把林小涵那張標成已出貨"].enumerated() {
            field.typeText(line)
            tap("送出")
            shot("off-chat-\(i)", wait: 3)
        }
    }

    /// 網路很慢
    func test3Slow() {
        launch([], wait: 12)
        setNet("slow")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        tap("訂單"); shot("slow-orders-3s", wait: 3); shot("slow-orders-12s", wait: 9)
        tap("收件匣"); shot("slow-inbox-3s", wait: 3)
    }
}
