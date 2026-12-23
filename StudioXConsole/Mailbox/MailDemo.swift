import Foundation

/// 示範模式的信箱（假的人、假的店；見 DemoServer.swift）
nonisolated enum MailDemo {
    private struct Mail {
        var id, who, address, subject, preview: String
        var hours: Double
        var box = "inbox"
        var unread = false, starred = false
        var risk = "ok"
        var reasons: [String] = []
        var files: [(String, String, Int)] = []
        var cc: [String] = []
        var html: String?
        var text: String?
        var thread: [String] = []
    }

    private static let mails: [Mail] = [
        Mail(id: "m:1", who: "林艾咪", address: "amy@paperbox.example", subject: "年節禮盒打樣和報價", preview: "您好，禮盒打樣好了，附上報價單和尺寸圖。500 個起訂，單價含印刷。", hours: 0.6, unread: true, starred: true,
             files: [("年節禮盒報價單.pdf", "application/pdf", 184_320), ("尺寸圖.pdf", "application/pdf", 92_160)], cc: ["boss@paperbox.example"],
             html: "<p>您好：</p><p>禮盒打樣好了，附上報價單和尺寸圖。</p><p>500 個起訂，單價含印刷，交期 12 個工作天。<b>這週五前</b>確認的話，年前來得及出貨。</p><p>有要改的地方直接回信跟我說。</p><p>林艾咪<br>紙盒行</p>", thread: ["s:1"]),
        Mail(id: "m:2", who: "陳小姐", address: "chen.office@example.com", subject: "想訂 20 份年節禮盒", preview: "您好，公司尾牙想訂 20 份禮盒，請問一月中可以出貨嗎？需要開三聯式發票。", hours: 3.2, unread: true,
             text: "您好，公司尾牙想訂 20 份禮盒，請問一月中可以出貨嗎？\n\n需要開三聯式發票，謝謝。\n\n陳小姐"),
        Mail(id: "m:3", who: "zed77@outlook.example", address: "zed77@outlook.example", subject: "Re: You have an invitation", preview: "Hi, Just a quick reminder about our last mail. We look forward to your answer.", hours: 7, risk: "caution",
             reasons: ["主旨寫「Re:」像在回你的信，但你沒有寫過信給他。", "寄件人用免費信箱，第一次寫信來。"], text: "Hi,\n\nJust a quick reminder about our last mail. We look forward to your answer.\n\nThanks"),
        Mail(id: "m:4", who: "金流客服", address: "service@pay.example", subject: "支付工具審核結果通知", preview: "您的商店支付工具審核結果如下：一次付清（國內）通過。", hours: 26, text: "您的商店支付工具審核結果如下：\n\n一次付清（國內）：通過\n分期付款：審核中"),
        Mail(id: "m:5", who: "財政部電子稅務入口網", address: "taxnotice0412@outlook.example", subject: "【核定通知】營所稅補件通知書", preview: "貴營業人均鑒：隨函通知貴公司年度稅務申報案頭審查案。", hours: 15, box: "quarantine", unread: true, risk: "quarantine",
             reasons: ["自稱是財政部／國稅局，卻是從免費信箱寄來的。", "催你在期限內打開附件。", "把解壓縮密碼寫在信裡，附件躲過了掃毒。"],
             html: "<h2>財政部電子稅務入口網</h2><p>貴營業人 均鑒：</p><p>隨函通知貴公司年度稅務申報案頭審查案，請依限提示相關證明文件。</p><p>一、公文檔案解壓縮密碼為貴公司統一編號。<br>二、逾期未補件，將依規定裁處。</p><p><span style=\"display:inline-block;background:#0a9a4a;color:#fff;padding:10px 18px\">下載核定通知書</span></p>"),
        Mail(id: "s:1", who: "amy@paperbox.example", address: "amy@paperbox.example", subject: "年節禮盒打樣", preview: "艾咪你好，想做一批年節禮盒，尺寸 24×18×8 公分，麻煩先打樣。", hours: 52, box: "sent", text: "艾咪你好，\n\n想做一批年節禮盒，尺寸 24×18×8 公分，麻煩先打樣，順便報 500 個的價。\n\n晨麥手作"),
    ]

    static func list(_ args: JSONValue) -> JSONValue {
        let box = args["status"]?.string ?? "inbox"
        let q = args["query"]?.string
        let rows = mails.filter { m in
            if let q { return m.box != "quarantine" && (m.subject + m.who + m.preview).localizedCaseInsensitiveContains(q) }
            return box == "starred" ? m.starred : m.box == box
        }
        let inbox = mails.filter { $0.box == "inbox" }
        return [
            "items": .array(rows.sorted { $0.hours < $1.hours }.map { .object(row($0)) }), "next": .null,
            "counts": ["inbox": .number(Double(inbox.count)), "unread": .number(Double(inbox.filter(\.unread).count)), "drafts": 0, "quarantineNew": 1],
        ]
    }

    static func get(_ id: String) -> JSONValue? {
        if id.contains("/") { return nil }
        guard let m = mails.first(where: { $0.id == id }) else { return nil }
        let received = m.id.hasPrefix("m:")
        var o = row(m)
        o["to"] = [.string(received ? "hello@chenmai.example" : m.address)]
        o["cc"] = strings(m.cc)
        o["bcc"] = []
        o["html"] = m.html.map { .string($0) } ?? .null
        o["text"] = m.text.map { .string($0) } ?? .null
        o["locked"] = .bool(m.risk == "quarantine")
        o["reasons"] = strings(m.reasons)
        o["files"] = .array(m.files.enumerated().map { i, f in ["id": .string("\(m.id)/\(i)"), "name": .string(f.0), "type": .string(f.1), "size": .number(Double(f.2))] })
        o["reply"] = ["to": [.string(m.address)], "allTo": [.string(m.address)], "allCc": strings(m.cc)]
        o["thread"] = .array(m.thread.compactMap { t in mails.first { $0.id == t }.map { .object(row($0)) } })
        return ["mail": .object(o)]
    }

    private static func strings(_ list: [String]) -> JSONValue { .array(list.map { .string($0) }) }

    private static func row(_ m: Mail) -> [String: JSONValue] {
        [
            "id": .string(m.id), "kind": .string(m.id.hasPrefix("m:") ? "in" : "out"), "box": .string(m.box), "who": .string(m.who), "address": .string(m.address),
            "subject": .string(m.subject), "preview": .string(m.preview), "at": .string(ISO8601DateFormatter().string(from: Date.now.addingTimeInterval(-m.hours * 3600))),
            "unread": .bool(m.unread), "starred": .bool(m.starred), "attachments": .number(Double(m.files.count)), "risk": .string(m.risk),
            "reason": m.reasons.first.map { .string($0) } ?? .null,
        ]
    }
}
