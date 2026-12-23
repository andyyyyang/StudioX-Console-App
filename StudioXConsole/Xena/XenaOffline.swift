import Foundation

/// 沒網路時在手機上回答的一句（打字和用說的走同一條）：
///   - 打開哪一頁、哪一張訂單：馬上做
///   - 手機裡有的（等出貨、誰在等回覆、昨天的收款）：照上一次拿到的資料回，說清楚是幾點的
///   - 其他的（要查雲端、要改東西、要傳給客人）：先記下來，等有網路時拿出來，他按了才做。不會自己送出
enum XenaOffline {
    enum Reply {
        case say(String)
        case open(String, () -> Void)
        case hold
    }

    private static let writes = ["標成", "標記", "出貨給", "退款", "退錢", "回覆", "回他", "回她", "改成", "改價", "上架", "下架", "發送", "寄給", "傳給", "取消", "刪", "新增", "加一", "幫我寫"]
    private static let verbs = ["打開", "開啟", "回到", "切到", "去", "看"]

    static func reply(to text: String, model: AppModel) -> Reply {
        let b = model.briefing
        let stamp = b.updatedAt.map { "（\($0.clockText) 的資料）" } ?? ""
        if writes.contains(where: text.contains) { return .hold }
        let ship = b.toShip.values.flatMap { $0 }
        // 打開某個人的訂單
        if let order = ship.first(where: { !$0.customer.isEmpty && text.contains($0.customer) }) {
            return .open("好，打開\(order.customer)的訂單。") { model.open(.order(site: order.site, id: order.id)) }
        }
        let opens = text.count <= 5 || verbs.contains(where: text.contains)
        let asks = ["?", "？", "多少", "幾", "誰", "什麼", "怎麼"].contains(where: text.contains)
        if opens && !asks {
            if text.contains("訂單") { return .open("好，打開訂單。") { model.showXena = false; model.tab = .orders } }
            if text.contains("收件") || text.contains("客服") { return .open("好，打開收件匣。") { model.openNeedsYou() } }
            if text.contains("設定") { return .open("好，打開設定。") { model.showXena = false; model.goToAccount() } }
            if let site = model.sites.first(where: { text.contains($0.name) }) { return .open("好，打開\(site.name)。") { model.open(.site(site.id)) } }
        }
        guard b.updatedAt != nil else { return .hold }
        if text.contains("出貨") {
            guard !ship.isEmpty else { return .say("沒有等出貨的訂單\(stamp)。") }
            let names = ship.prefix(6).map { "\($0.customer)　\($0.totalLabel)" }.map { "- \($0)" }.joined(separator: "\n")
            return .say("有 **\(ship.count) 筆**等出貨\(stamp)：\n\n\(names)")
        }
        if text.contains("回覆") || text.contains("在等") || text.contains("客人") {
            guard !b.awaiting.isEmpty || !b.handoffs.isEmpty else { return .say("沒有客人在等\(stamp)。") }
            var lines = b.awaiting.map { "- \($0.customer)：\($0.subject)" }
            lines += b.handoffs.map { "- \($0.contactName ?? "訪客")：\($0.preview ?? $0.firstQuestion ?? "等專人")" }
            return .say("這幾位在等\(stamp)：\n\n" + lines.prefix(6).joined(separator: "\n"))
        }
        if text.contains("昨天"), ["賣", "收", "訂單", "業績"].contains(where: text.contains) {
            let lines = model.orderSites.compactMap { s in b.ops[s.id].map { "\(s.name)昨天 **\($0.createdTotal) 筆**訂單、收款 \(ntd(cents: $0.revenueCents))" } }
            if !lines.isEmpty { return .say(lines.joined(separator: "；") + stamp + "。") }
        }
        return .hold
    }
}

/// 沒網路時交代的一件事：還沒做，等他按
struct HeldAsk: Identifiable, Equatable {
    let id: String
    let text: String
    let at: Date
}
