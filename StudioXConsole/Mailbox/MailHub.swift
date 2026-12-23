import SwiftUI

/// 信箱的一個資料夾：每個網站各翻各的頁，照時間排在一起
@Observable
final class MailHub {
    private struct Feed {
        var items: [MailListItem] = []
        var next: String?
        var counts = MailCounts()
        /// 還有更早的：這個時間以前的還沒拿到
        var horizon: Date { next == nil ? .distantPast : items.last?.at ?? .distantPast }
    }

    private let api: ConsoleAPI
    private(set) var folder = MailFolder.inbox
    private(set) var query = ""
    private(set) var loading = false
    private(set) var loaded = false
    /// 這次沒讀到的網站
    private(set) var failed: [String] = []
    private var feeds: [String: Feed] = [:]
    private var run = 0

    init(api: ConsoleAPI) { self.api = api }

    /// 看得到的：還有網站沒翻到那麼早的，先不放（不然翻下一頁時會插到中間）
    var items: [MailListItem] {
        let horizon = feeds.values.map(\.horizon).max() ?? .distantPast
        return feeds.values.flatMap(\.items)
            .filter { ($0.at ?? .distantPast) >= horizon }
            .sorted { ($0.at ?? .distantPast) > ($1.at ?? .distantPast) }
    }

    var hasMore: Bool { feeds.values.contains { $0.next != nil } }
    var counts: MailCounts { feeds.values.map(\.counts).reduce(MailCounts(), +) }

    func open(_ folder: MailFolder, query: String, sites: [SiteSummary]) async {
        let changed = folder != self.folder || query != self.query
        self.folder = folder
        self.query = query
        if changed { feeds = feeds.mapValues { var f = Feed(); f.counts = $0.counts; return f }; loaded = false }
        await reload(sites: sites)
    }

    func reload(sites: [SiteSummary]) async {
        run += 1
        let mine = run
        loading = true
        let (folder, query, api) = (folder, query, api)
        var result: [String: Feed] = [:]
        var bad: [String] = []
        await withTaskGroup(of: (SiteSummary.ID, String, Feed?).self) { group in
            for site in sites {
                let (id, name) = (site.id, site.name)
                group.addTask { @MainActor in
                    guard let r = try? await api.mails(site: id, folder: folder, query: query, before: nil) else { return (id, name, nil) }
                    return (id, name, Feed(items: r.page.items, next: r.page.next, counts: r.counts))
                }
            }
            for await (id, name, feed) in group {
                if let feed { result[id] = feed } else { bad.append(name); result[id] = feeds[id] }
            }
        }
        guard mine == run else { return }
        withAnimation(Motion.ease) { feeds = result }
        failed = bad
        loading = false
        loaded = true
    }

    /// 往前翻：翻最晚還沒翻到底的那個網站
    func more() async {
        guard !loading, let (site, feed) = feeds.filter({ $0.value.next != nil }).max(by: { $0.value.horizon < $1.value.horizon }) else { return }
        let mine = run
        loading = true
        defer { if mine == run { loading = false } }
        guard let r = try? await api.mails(site: site, folder: folder, query: query, before: feed.next), mine == run else { return }
        let have = Set(feed.items.map(\.id))
        feeds[site]?.items += r.page.items.filter { !have.contains($0.id) }
        feeds[site]?.next = r.page.next
    }

    /// 先改畫面，再告訴網站；沒成功就重新拿
    func act(_ action: String, _ item: MailListItem, sites: [SiteSummary]) async -> String? {
        withAnimation(Motion.ease) { apply(action, item) }
        do {
            _ = try await api.mailAction(site: item.site, action, ids: [item.mailID])
            return nil
        } catch {
            await reload(sites: sites)
            return error.localizedDescription
        }
    }

    private func apply(_ action: String, _ item: MailListItem) {
        guard let i = feeds[item.site]?.items.firstIndex(where: { $0.id == item.id }) else { return }
        switch action {
        case "read", "unread":
            let unread = action == "unread"
            if feeds[item.site]?.items[i].unread != unread, item.folder == .inbox { feeds[item.site]?.counts.unread += unread ? 1 : -1 }
            feeds[item.site]?.items[i].unread = unread
        case "star": feeds[item.site]?.items[i].starred = true
        case "unstar":
            if folder == .starred { feeds[item.site]?.items.remove(at: i) } else { feeds[item.site]?.items[i].starred = false }
        default:
            if item.unread, item.folder == .inbox { feeds[item.site]?.counts.unread -= 1 }
            feeds[item.site]?.items.remove(at: i)
        }
    }

    /// 打開過了：清單跟著變已讀（網站打開時就標了）
    func markOpened(_ item: MailListItem) {
        guard item.unread else { return }
        apply("read", item)
    }

    func removeDraft(_ item: MailListItem) { apply("trash", item) }
}
