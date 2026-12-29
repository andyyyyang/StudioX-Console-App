import XCTest

/// 真的用手指點（不是用程式跳頁）：每一列都要打得開，量從點下去到看得到要多久。
/// 示範模式的假資料；-demoDelay 是假裝網路的時間。
final class TapTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "tw.studiox.console")

    override func setUp() { continueAfterFailure = true }

    private func launch(_ args: String..., delay: Double = 0.6) {
        app.terminate()
        app.launchArguments = ["-demo", "-demoDelay", String(delay)] + args
        app.launch()
    }

    private func any(_ format: String, _ value: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: format, value)).firstMatch
    }

    /// 等到出現，回花了幾秒；沒出現回 nil
    private func seconds(_ from: Date, until e: XCUIElement, limit: Double = 20) -> Double? {
        while Date().timeIntervalSince(from) < limit { if e.exists { return Date().timeIntervalSince(from) } }
        return nil
    }

    private func row(_ subject: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", subject, "，")).firstMatch
    }

    private func report(_ s: String) { print("TAP|\(s)") }

    private func folder(_ name: String) {
        let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        if !chip.isHittable { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "寄件備份")).firstMatch.swipeLeft() }
        chip.tap()
    }

    /// 點一列、量時間、回清單
    private func open(_ list: String, _ rowText: String, title: String, body: String, x: CGFloat = 0.5, back: Bool = true) {
        let target = any("label CONTAINS %@", rowText)
        guard target.waitForExistence(timeout: 15) else { XCTFail("\(list)：清單上沒有「\(rowText)」"); report("\(list)|\(rowText)|沒有這一列"); return }
        let point = target.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5))
        let begin = Date()
        point.tap()
        let tapped = Date().timeIntervalSince(begin)
        // 信件頁才有的「更多」選單出現＝真的換頁了
        let page = seconds(begin, until: app.buttons.matching(NSPredicate(format: "label == '更多'")).firstMatch, limit: 6)
        let head = page == nil ? nil : seconds(begin, until: app.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch)
        let text = seconds(begin, until: any("label CONTAINS %@", body))
        report("\(list)|\(rowText)|x=\(x)|點擊動作 \(String(format: "%.2f", tapped))|換頁 \(page.map { String(format: "%.2f", $0) } ?? "沒打開")|標題 \(head.map { String(format: "%.2f", $0) } ?? "沒打開")|內文 \(text.map { String(format: "%.2f", $0) } ?? "沒出現")")
        if head == nil || text == nil { shot("沒打開-\(list)-\(rowText)") }
        XCTAssertNotNil(head, "\(list)：點「\(rowText)」沒有打開")
        XCTAssertNotNil(text, "\(list)：「\(rowText)」內文沒有出現")
        guard back, head != nil else { return }
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(target.waitForExistence(timeout: 8), "\(list)：回不到清單")
    }

    private let gift = ("年節禮盒打樣和報價", "交期 12 個工作天")

    func testMailbox() {
        launch("-demoRoute", "mailbox")
        // 每個位置：左邊、中間、右邊
        for x in [0.5, 0.06, 0.94] { open("收件匣", gift.0, title: gift.0, body: gift.1, x: x) }
        open("收件匣", "想訂 20 份年節禮盒", title: "想訂 20 份年節禮盒", body: "需要開三聯式發票，謝謝")
        open("收件匣（可疑）", "You have an invitation", title: "Re: You have an invitation", body: "你沒有寫過信給他")
        open("收件匣", "支付工具審核結果通知", title: "支付工具審核結果通知", body: "分期付款：審核中")
        folder("星號")
        open("星號", gift.0, title: gift.0, body: gift.1)
        folder("寄件備份")
        open("寄件備份", "艾咪你好", title: "年節禮盒打樣", body: "順便報 500 個的價")
        folder("隔離區")
        open("隔離區", "營所稅補件通知書", title: "【核定通知】營所稅補件通知書", body: "逾期未補件")
        shot("mailbox")
    }

    /// 一進信箱馬上點、打開後連點下一封
    func testMailboxAtOnce() {
        launch("-demoRoute", "mailbox")
        open("剛進信箱", "想訂 20 份年節禮盒", title: "想訂 20 份年節禮盒", body: "需要開三聯式發票，謝謝")
        open("回來馬上點", gift.0, title: gift.0, body: gift.1, back: false)
        shot("mail")
    }

    /// 門市人員：從網站點進去只有營運報表，報表只有叫號與領券；沒有訂單、收件匣，也沒有金額
    func testStore() {
        launch("-demoStore", "YES", "-demoTab", "sites")
        let site = any("label CONTAINS %@", "晨麥手作")
        XCTAssertTrue(site.waitForExistence(timeout: 20), "網站清單沒有出現")
        for tab in ["訂單", "收件匣"] { XCTAssertFalse(app.tabBars.buttons[tab].exists, "不該有「\(tab)」分頁") }
        site.tap()
        let entry = any("label == %@", "營運報表")
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "網站頁沒有營運報表")
        shot("store-site")
        for word in ["收款", "訪客", "折價券", "會員", "商品"] { XCTAssertFalse(any("label == %@", word).exists, "網站頁不該有「\(word)」") }
        entry.tap()
        XCTAssertTrue(any("label BEGINSWITH %@", "叫號與領券").waitForExistence(timeout: 10), "報表沒有叫號與領券")
        for word in ["NT$", "訂單", "下單", "營收"] { XCTAssertFalse(any("label CONTAINS %@", word).exists, "門市人員的報表不該有「\(word)」") }
        app.buttons["30 天"].tap()
        let more = app.buttons["看 30 天"]
        for _ in 0..<4 where !more.isHittable { app.swipeUp() }
        XCTAssertTrue(more.waitForExistence(timeout: 8), "選 30 天沒有換")
        more.tap()
        XCTAssertTrue(app.buttons["收起來"].waitForExistence(timeout: 5))
        shot("store-report-30")
        report("門市人員|網站 → 營運報表 → 30 天|完成")
    }

    /// 負責人：同一份報表也有叫號與領券，原本的訂單、現場排隊都還在
    func testOwnerReport() {
        launch("-demoRoute", "report")
        for head in ["訂單與收款", "叫號與領券", "現場排隊 → 線上成交", "會員", "哪裡的人最常訂購"] {
            let e = any("label BEGINSWITH %@", head)
            for _ in 0..<12 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(e.exists, "負責人的報表少了「\(head)」")
        }
        report("負責人|營運報表每一段|完成")
    }

    /// 負責人發邀請碼：⋯ → 選門市人員 → 產生 → 傳給對方；門市人員看不到這個選項
    func testInviteStore() {
        launch("-demoRoute", "site")
        let more = app.buttons["看網站、開啟後台、發邀請碼"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 20), "網站頁沒有 ⋯")
        more.tap()
        let item = app.buttons["發邀請碼給同事"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 8), "⋯ 裡沒有發邀請碼")
        item.tap()
        let role = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "員工")).firstMatch
        XCTAssertTrue(role.waitForExistence(timeout: 10), "沒有職能的選單")
        XCTAssertTrue(any("label CONTAINS %@", "ABCD-2345").waitForExistence(timeout: 10), "還能用的邀請碼沒有出現")
        role.tap()
        let store = app.buttons["門市人員"].firstMatch
        XCTAssertTrue(store.waitForExistence(timeout: 8), "選不到門市人員")
        store.tap()
        XCTAssertTrue(any("label CONTAINS %@", "看不到網路訂單和客人資料").waitForExistence(timeout: 5), "門市人員沒有說明")
        shot("invite-store")
        app.buttons["產生邀請碼"].tap()
        XCTAssertTrue(any("label CONTAINS %@", "的門市人員").waitForExistence(timeout: 10), "產生的碼不是門市人員")
        shot("invite-made")
        app.buttons["傳給對方"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15), "分享沒有打開")

        launch("-demoStore", "YES", "-demoRoute", "site")
        let mine = app.buttons["看網站、開啟後台、發邀請碼"].firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 20))
        mine.tap()
        XCTAssertTrue(app.buttons["看網站"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["發邀請碼給同事"].exists, "門市人員不該能發邀請碼")
        report("負責人|發門市人員的邀請碼|完成")
    }

    /// 從收件匣按信箱的圖示進去，再點信
    func testFromInbox() {
        launch("-demoTab", "inbox")
        let icon = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "信箱")).firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 15))
        icon.tap()
        open("收件匣→信箱", gift.0, title: gift.0, body: gift.1)
    }

    /// 同樣是點一列打開的其他清單
    func testOtherLists() {
        launch("-demoTab", "inbox")
        for name in ["陳柏宇", "Sarah", "小雯"] { push("收件匣", name) }
        launch("-demoTab", "orders")
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "CM-")).firstMatch
        if first.waitForExistence(timeout: 15) { push("訂單", nil, element: first) } else { XCTFail("訂單清單沒有出現") }
    }

    /// 點了有沒有換頁：左上角出現返回
    private func push(_ list: String, _ text: String?, element: XCUIElement? = nil) {
        let target = element ?? any("label CONTAINS %@", text ?? "")
        guard target.waitForExistence(timeout: 15) else { XCTFail("\(list)：沒有「\(text ?? "")」"); return }
        let back = app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back' OR label == '返回'")).firstMatch
        let begin = Date()
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let t = seconds(begin, until: back)
        report("\(list)|\(text ?? "第一筆")|換頁 \(t.map { String(format: "%.2f", $0) } ?? "沒打開")")
        XCTAssertNotNil(t, "\(list)：點「\(text ?? "第一筆")」沒有打開")
        if t != nil { back.tap(); _ = target.waitForExistence(timeout: 8) }
    }

    /// 黑貓託運單：打開看得到、可以列印、可以分享；檔案拿不到時說清楚。全程不能出現「產生託運單」或確認的卡片
    func testWaybill() {
        func openWaybill(_ mode: String) {
            launch("-demoRoute", "shipped", "-demoWaybill", mode)
            let row = app.buttons["打開黑貓託運單"]
            XCTAssertTrue(app.staticTexts["訂單進度"].exists || app.scrollViews.firstMatch.waitForExistence(timeout: 15))
            for _ in 0..<12 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(row.exists && row.isHittable, "\(mode)：訂單頁沒有託運單")
            shot("waybill-\(mode)-order")
            row.tap()
            XCTAssertTrue(app.navigationBars["黑貓託運單"].waitForExistence(timeout: 8), "\(mode)：沒有打開")
        }
        func neverMakes(_ mode: String) {
            for word in ["產生黑貓託運單", "確認（示範模式）", "確認執行"] { XCTAssertFalse(any("label CONTAINS %@", word).exists, "\(mode)：出現了「\(word)」") }
        }
        let print = app.buttons["列印託運單"], share = app.buttons["分享託運單"]

        openWaybill("ok")
        let ready = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: print)
        wait(for: [ready], timeout: 10)
        sleep(1)
        shot("waybill-ok-pdf")
        report("託運單|看得到內容 \(any("label CONTAINS %@", "9050-1234-5678").exists)")
        neverMakes("ok")
        share.tap()
        sleep(4)
        shot("waybill-ok-share")
        XCTAssertEqual(app.state, .runningForeground, "按分享之後 App 不見了")

        openWaybill("ok")
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: print)], timeout: 10)
        print.tap()
        sleep(5)
        shot("waybill-ok-print")
        XCTAssertEqual(app.state, .runningForeground, "按列印之後 App 不見了")

        for (mode, words) in [("missing", "過了 24 小時"), ("garbled", "沒有給託運單的檔案")] {
            openWaybill(mode)
            XCTAssertTrue(any("label CONTAINS %@", words).waitForExistence(timeout: 8), "\(mode)：沒有說清楚")
            XCTAssertFalse(print.isEnabled, "\(mode)：沒有檔案卻可以列印")
            shot("waybill-\(mode)")
            neverMakes(mode)
        }
    }

    /// 搜尋：放大鏡在分頁列右邊、點得開、打字會去搜、按叉叉回得去。
    /// 示範模式沒有搜尋的資料，所以搜完是「找不到」加上「在客服紀錄找」：這裡看的是畫面和流程，不是搜尋結果
    func testSearch() {
        launch("-demoTab", "orders")
        let tab = app.buttons.matching(NSPredicate(format: "label == '搜尋'")).firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 20), "沒有搜尋")
        let order = any("label CONTAINS %@", "CM-")
        XCTAssertTrue(order.waitForExistence(timeout: 20), "訂單清單沒有出現")
        let orders = app.buttons.matching(NSPredicate(format: "label == '訂單'")).firstMatch
        report("搜尋|放大鏡 x=\(Int(tab.frame.midX)) 寬 \(Int(tab.frame.width))|訂單 寬 \(Int(orders.frame.width))")
        shot("search-before")
        tab.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "搜尋欄沒有出現")
        sleep(2)
        shot("search-open")
        field.tap()
        field.typeText("CM-2410")
        XCTAssertTrue(any("label CONTAINS %@", "在客服紀錄找").waitForExistence(timeout: 15), "打字之後沒有去搜")
        shot("search-typed")
        let close = app.buttons.matching(NSPredicate(format: "label IN {'Close', 'Cancel', '關閉', '取消', 'close', 'xmark'}")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "沒有關掉搜尋的叉叉")
        close.tap()
        sleep(2)
        shot("search-closed")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "關掉搜尋，鍵盤還在")
        // 回得到別的分頁
        if !order.exists {
            let back = app.buttons.matching(NSPredicate(format: "label == '訂單'")).firstMatch
            if back.waitForExistence(timeout: 3) { back.tap() } else { app.tabBars.buttons.firstMatch.tap() }
            sleep(2)
            shot("search-back")
            report("搜尋|關掉後要再點一下才回到清單 \(order.exists)")
        } else { report("搜尋|關掉後直接回到訂單") }
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
}
