import SwiftUI
import WebKit

/// 信箱的記憶（只在記憶體，不寫到手機；登出就清掉）：清單看過的列、打開過的信。
/// 點下去先用這裡有的畫出來，再去網站拿最新的
final class MailCache {
    /// 最多留幾封全文
    private static let limit = 40
    private let api: ConsoleAPI
    private var rows: [String: MailListItem] = [:]
    private var mails: [String: MailDetail] = [:]
    /// 最近用到的在後面
    private var order: [String] = []
    /// 這次打開過的：清單回來時變已讀
    private var opened: Set<String> = []
    private var fetching: Task<Void, Never>?

    init(api: ConsoleAPI) { self.api = api }

    private func key(_ site: String, _ id: String) -> String { "\(site)|\(id)" }

    func row(_ site: String, _ id: String) -> MailListItem? { rows[key(site, id)] }
    func mail(_ site: String, _ id: String) -> MailDetail? { mails[key(site, id)] }

    func remember(_ items: [MailListItem]) { for i in items { rows[i.id] = i } }

    func remember(_ mail: MailDetail) {
        let k = mail.item.id
        mails[k] = mail
        rows[k] = mail.item
        remember(mail.thread)
        order.removeAll { $0 == k }
        order.append(k)
        while order.count > Self.limit { mails[order.removeFirst()] = nil }
    }

    /// 動過的信（隔離、封鎖…）：內容可能變了，下次重新拿
    func forget(_ site: String, _ id: String) { mails[key(site, id)] = nil }

    func markOpened(_ site: String, _ id: String) { opened.insert(key(site, id)) }
    func takeOpened() -> Set<String> { defer { opened = [] }; return opened }

    /// 先把最上面幾封拿好。網站會把 App 拿的信標成已讀，所以未讀的只有網站支援「先看」（peek）才拿
    func prefetch(_ items: [MailListItem], peek: Set<String>, count: Int = 6) {
        fetching?.cancel()
        let want = items.prefix(count).filter { $0.kind != .draft && mails[$0.id] == nil && (!$0.unread || peek.contains($0.site)) }
        guard !want.isEmpty else { return }
        fetching = Task { [weak self, api] in
            for item in want {
                guard !Task.isCancelled else { return }
                guard let mail = try? await api.mail(site: item.site, id: item.mailID, peek: peek.contains(item.site)), !Task.isCancelled else { continue }
                if self?.mails[item.id] == nil { self?.remember(mail) }
            }
        }
    }

    func clear() {
        fetching?.cancel()
        (rows, mails, order, opened) = ([:], [:], [], [])
        MailWebPool.clear()
    }
}

/// 信的內文用網頁元件畫，第一次開很慢（手機要另外開一個程序）：進信箱時先準備好一個，打開信就直接用
enum MailWebPool {
    /// 不留 cookie、不寫硬碟；共用一份，不用每封信重開
    private static let store = WKWebsiteDataStore.nonPersistent()
    private static var ready: WKWebView?

    static func warm() {
        guard ready == nil else { return }
        let web = make()
        web.loadHTMLString("<!doctype html><title></title>", baseURL: nil)
        ready = web
    }

    static func take() -> WKWebView {
        defer { ready = nil }
        return ready ?? make()
    }

    static func clear() { ready = nil }

    private static func make() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.dataDetectorTypes = []
        return WKWebView(frame: CGRect(x: 0, y: 0, width: 360, height: 120), configuration: config)
    }
}
