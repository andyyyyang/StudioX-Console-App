import XCTest

/// 像人一樣操作「首頁主題」：點進去、改日期、掛上、改回自動。資料是 ci/uitest/fixtures 的假主題
final class HomeThemeUITests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "tw.studiox.console")
    private let control = "/tmp/home-theme-control.json"
    private let label = ProcessInfo.processInfo.environment["SHOT_LABEL"] ?? "iphone"

    /// 首頁的水珠一直在動，XCTest 每一步都等「畫面停下來」等到逾時：不等它（測試自己等看得到的字）
    private static let skipIdle: Void = {
        guard let cls = NSClassFromString("XCUIApplicationProcess") else { return }
        let one: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
        let two: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
        if let m = class_getInstanceMethod(cls, NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:")) { method_setImplementation(m, imp_implementationWithBlock(one)) }
        if let m = class_getInstanceMethod(cls, NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")) { method_setImplementation(m, imp_implementationWithBlock(two)) }
    }()

    override func setUp() {
        continueAfterFailure = false
        _ = Self.skipIdle
        try? FileManager.default.removeItem(atPath: control)
    }

    private func set(_ json: String?) {
        if let json { try! json.write(toFile: control, atomically: true, encoding: .utf8) } else { try? FileManager.default.removeItem(atPath: control) }
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.9)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? FileManager.default.createDirectory(atPath: "/tmp/home-theme-shots", withIntermediateDirectories: true)
        try? png.write(to: URL(fileURLWithPath: "/tmp/home-theme-shots/\(label)-\(name).png"))
    }

    private func launch(_ fixture: String?, _ extra: [String] = []) {
        app.terminate()
        var args = ["-demo", "-demoTab", "sites", "-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW"]
        if let fixture { args += ["-demoThemes", "/tmp/home-theme-fixtures/\(fixture).json"] }
        app.launchArguments = args + extra
        app.launch()
    }

    /// 網站 → 晨麥手作 → 往下捲到「首頁主題」→ 點
    private func openThemes(_ fixture: String, _ extra: [String] = []) {
        launch(fixture, extra)
        tap(text("晨麥手作"))
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS '首頁主題'")).firstMatch
        find(row)
        if fixture == "two" { shot("0-網站頁") }
        row.tap()
        XCTAssert(any("照日期自動換").waitForExistence(timeout: 8) || any("你直接掛上的").exists)
    }

    private func text(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }
    private func any(_ s: String) -> XCUIElement { text(s) }
    private func button(_ s: String) -> XCUIElement { app.buttons[s].firstMatch }
    private func row(_ s: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", s)).firstMatch }
    /// 失敗時把畫面上的字印成一行
    private var labels: String { app.descendants(matching: .any).allElementsBoundByIndex.prefix(160).map(\.label).filter { !$0.isEmpty }.joined(separator: " ｜ ").replacingOccurrences(of: "\n", with: " ") }
    private func tap(_ e: XCUIElement) { XCTAssert(e.waitForExistence(timeout: 12), "找不到 \(e)"); e.tap() }
    private func find(_ e: XCUIElement) {
        for _ in 0..<14 where !(e.exists && e.isHittable && e.frame.maxY < app.frame.height - 190) { app.swipeUp(velocity: .slow) }
        XCTAssert(e.exists, "捲不到 \(e)")
    }
    private func see(_ s: String, _ t: TimeInterval = 8) { XCTAssert(any(s).waitForExistence(timeout: t), "沒看到「\(s)」：\(labels)") }

    /// 第幾個日期（0 第一天、1 最後一天）改成那個月的某一天；next：先按幾次下個月
    private func pick(_ index: Int, _ month: Int, _ day: Int, next: Int = 0) {
        let picker = app.datePickers.element(boundBy: index)
        XCTAssert(picker.waitForExistence(timeout: 6))
        picker.tap()
        Thread.sleep(forTimeInterval: 1)
        for _ in 0..<next {
            let b = app.buttons.matching(NSPredicate(format: "label IN {'下個月','下一個月','Next Month'}")).firstMatch
            XCTAssert(b.waitForExistence(timeout: 4), "沒有下個月：\(labels)")
            b.tap()
            Thread.sleep(forTimeInterval: 0.7)
        }
        let d = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "\(month)月\(day)日")).firstMatch
        XCTAssert(d.waitForExistence(timeout: 4), "沒有 \(month)/\(day)：\(labels)")
        d.tap()
        Thread.sleep(forTimeInterval: 0.5)
        // 點月曆外面收起來
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        Thread.sleep(forTimeInterval: 0.8)
    }

    func test1EditDates() {
        openThemes("two")
        see("現在是「聖誕節」，掛到 12/31。1/20 換成「過年」。")
        shot("1-清單")
        row("過年").tap()
        see("第一天")
        shot("2-過年")
        pick(0, 1, 10)
        XCTAssert(button("儲存日期").waitForExistence(timeout: 4))
        XCTAssertFalse(button("直接掛上").isEnabled)
        shot("3-改了日期")
        button("儲存日期").tap()
        see("1/10 換成「過年」")
        shot("4-存好了")
    }

    func test2WrongDates() {
        openThemes("two")
        row("聖誕節").tap()
        see("最後一天")
        pick(1, 12, 10)
        see("結束日比開始日還早")
        XCTAssertFalse(button("儲存日期").isEnabled)
        pick(1, 1, 25, next: 1)
        see("和「過年」在 1/20–1/25 重疊了")
        XCTAssertFalse(button("儲存日期").isEnabled)
        shot("5-重疊")
        button("取消").tap()
        XCTAssertFalse(button("儲存日期").exists)
        button("關閉").tap()
        see("掛到 12/31")
    }

    func test3PinAndBack() {
        openThemes("two")
        row("過年").tap()
        tap(button("直接掛上"))
        see("現在就把首頁換成「過年」？")
        shot("6-掛上前確認")
        // 取消：什麼都沒變
        app.buttons["取消"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        tap(button("直接掛上"))
        tap(button("確認執行"))
        see("「過年」會一直掛著")
        XCTAssert(any("你直接掛上的").exists)
        shot("7-掛上了")
        row("過年").tap()
        see("現在是直接掛上的")
        XCTAssertFalse(button("直接掛上").exists)
        button("關閉").tap()
        tap(button("改回自動"))
        see("現在是「聖誕節」，掛到 12/31")
        XCTAssertFalse(button("改回自動").exists)
    }

    func test4ManyThemes() {
        openThemes("ten")
        shot("8-十個主題")
        let past = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '過了的主題'")).firstMatch
        find(past)
        XCTAssertFalse(row("萬聖節").exists)
        past.tap()
        find(row("中秋節"))
        shot("9-過了的展開")
        row("中秋節").tap()
        tap(button("填下一年的同一天"))
        shot("10-填下一年")
        tap(button("儲存日期"))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssert(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '過了的主題（2'")).firstMatch.waitForExistence(timeout: 5))
        // 原本的街景也可以掛
        find(row("原本的街景"))
        row("原本的街景").tap()
        XCTAssertFalse(any("第一天").exists)
        tap(button("直接掛上")); tap(button("確認執行"))
        app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast)
        see("「原本的街景」會一直掛著")
    }

    func test5ChangedMeanwhile() {
        openThemes("two")
        row("過年").tap()
        see("第一天")
        set(#"{"picked":"cny"}"#)
        pick(0, 1, 10)
        button("儲存日期").tap()
        see("剛剛有人在後台改過")
        shot("11-後台剛改過")
        // 再按一次就存進去
        button("儲存日期").tap()
        see("「過年」會一直掛著")
        see("1/10–2/8")
    }

    func test6Offline() {
        set(#"{"offline":true}"#)
        launch("two")
        tap(text("晨麥手作"))
        let r = app.buttons.containing(NSPredicate(format: "label CONTAINS '首頁主題'")).firstMatch
        find(r); r.tap()
        see("連不上網路")
        shot("12-沒網路")
        set(nil)
        button("重試").tap()
        see("現在是「聖誕節」")
        // 送出的時候斷線
        row("過年").tap()
        see("第一天")
        pick(0, 1, 10)
        set(#"{"offline":true}"#)
        button("儲存日期").tap()
        see("連不上網路")
        set(#"{"offlineConfirm":true}"#)
        button("儲存日期").tap()
        see("不確定有沒有改到")
        set(nil)
    }

    func test7PreviewAndOthers() {
        openThemes("two")
        row("過年").tap()
        tap(button("先看樣子"))
        let done = app.buttons.matching(NSPredicate(format: "label IN {'完成','Done','關閉','Close'} AND identifier != 'x'")).firstMatch
        XCTAssert(app.webViews.firstMatch.waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 4)
        shot("13-先看樣子")
        done.tap()
        see("第一天")
        // 只能查看的人
        openThemes("readonly")
        row("過年").tap()
        see("你的職能只能查看")
        XCTAssertFalse(button("直接掛上").exists)
        // 沒有首頁主題的網站：看不到這一列
        launch("two")
        let other = row("木白設計").exists ? row("木白設計") : text("木白設計")
        find(other)
        tap(other)
        see("管理")
        for _ in 0..<6 { app.swipeUp() }
        XCTAssertFalse(any("首頁主題").exists)
    }

    func test8PinnedPastAndBigText() {
        openThemes("pinned")
        see("「萬聖節」會一直掛著")
        shot("14-掛著過了的")
        openThemes("two", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        shot("15-大字清單")
        find(row("過年")); row("過年").tap()
        see("第一天")
        shot("16-大字主題")
    }
}
