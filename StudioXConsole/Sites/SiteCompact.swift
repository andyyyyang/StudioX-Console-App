import SwiftUI

// 手機的網站頁：一打開就看到要改的東西在哪。
// 頁首一行、數字一行（點了看完整報表）、下面是這個網站可以管理的所有內容（兩欄、照常用的順序分組）。

/// 圖示、名稱、網址：一行
struct CompactSiteHeader: View {
    let site: SiteSummary

    var body: some View {
        HStack(spacing: 14) {
            SiteIconView(site: site, size: 44)
            VStack(alignment: .leading, spacing: 1) {
                Headline(site.name, role: .h2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(site.host)
                    .textRole(.xs)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
        }
    }
}

/// 右上角的 ⋯：看網站、開啟網頁版後台、發邀請碼（負責人）
struct SiteLinksMenu: View {
    let site: SiteSummary
    @Environment(\.openURL) private var openURL
    @State private var inviting = false

    var body: some View {
        Menu {
            if let url = site.url {
                Button("看網站", systemImage: "safari") { openURL(url) }
            }
            if let url = site.adminURL {
                Button("開啟網頁版後台", systemImage: "arrow.up.right.square") { openURL(url) }
            }
            if site.inviteURL != nil {
                Button("發邀請碼給同事", systemImage: "person.badge.plus") { inviting = true }
            }
        } label: {
            HeroIcon("ellipsis-horizontal", size: 20)
                .foregroundStyle(Theme.ink)
        }
        .accessibilityLabel(site.inviteURL == nil ? "看網站、開啟後台" : "看網站、開啟後台、發邀請碼")
        .sheet(isPresented: $inviting) { InviteCodeSheet(site: site) }
        .onAppear { if DemoServer.screenshots, UserDefaults.standard.string(forKey: "demoInvite") != nil { inviting = true } }
    }
}

/// 一行數字：收款、訂單、訪客、在線；門市人員是號碼牌、叫到、領券（期間在右上角換；點數字看完整報表）
struct SiteFigures: View {
    let site: SiteSummary
    @Environment(AppModel.self) private var model
    @State private var report: TrafficReport?
    @State private var ops: OpsReport?
    @State private var queue: JSONValue?
    @State private var error: String?

    private var range: ReportRange { model.reportRange(site.id) }

    var body: some View {
        if site.hasTraffic || site.hasOrders || site.queueOnly {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Menu {
                        Picker("期間", selection: Binding(get: { range.isCustom ? 0 : range.days }, set: { model.analyticsRanges[site.id] = .last($0) })) {
                            ForEach(AnalyticsRange.presets, id: \.self) { Text(AnalyticsRange.title($0)).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(range.phrase)
                            HeroIcon("chevron-down", size: 11)
                        }
                        .textRole(.small)
                        .foregroundStyle(Theme.ink2)
                        .frame(minHeight: 32)
                        .contentShape(.rect)
                    }
                    Spacer()
                    if report == nil && ops == nil && queue == nil && error == nil { ProgressView().controlSize(.mini) }
                }
                // 數字長短不一（NT$7.7萬、2,047）：中間平均留白，不會黏在一起
                HStack(alignment: .top, spacing: 0) {
                    if site.queueOnly {
                        figure(queue.map { ($0["tickets"]?.int ?? 0).formatted() }, "號碼牌", .report(site: site.id))
                        Spacer(minLength: 12)
                        figure(queue.map { ($0["calls"]?["called"]?.int ?? 0).formatted() }, "叫到", .report(site: site.id))
                        Spacer(minLength: 12)
                        figure(queue.map { ($0["gift"]?["claimed"]?.int ?? 0).formatted() }, "領券", .report(site: site.id))
                    }
                    if site.hasOrders {
                        figure(ops.map { ntdShort(cents: $0.revenueCents) }, "收款", .report(site: site.id))
                        Spacer(minLength: 12)
                        figure(ops.map { "\($0.createdTotal)" }, "訂單", .report(site: site.id))
                    }
                    if site.hasTraffic {
                        if site.hasOrders { Spacer(minLength: 12) }
                        figure(report.map { $0.visitors.formatted() }, "訪客", .traffic(site: site.id))
                        Spacer(minLength: 12)
                        figure(report.map { "\($0.live)" }, "在線", .traffic(site: site.id), live: (report?.live ?? 0) > 0)
                    }
                }
                if let error {
                    Text(error).textRole(.xs).foregroundStyle(Theme.muted)
                }
            }
            .padding(.vertical, 12)
            .overlay(alignment: .top) { Rule() }
            .task(id: range.key) { await load() }
        }
    }

    private func figure(_ value: String?, _ label: String, _ route: Route, live: Bool = false) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if live { LiveDot() }
                    Text(value ?? "—")
                        .font(.brand(20, .medium, relativeTo: .title3).monospacedDigit())
                        .foregroundStyle(value == nil ? Theme.faint : Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                Text(label)
                    .textRole(.xs)
                    .foregroundStyle(Theme.muted)
            }
            .frame(minWidth: 52, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
    }

    private func load() async {
        error = nil
        do {
            if site.hasTraffic { report = try await model.api.traffic(site: site.id, range: range, interval: TrendInterval.standard(days: range.days)) }
            if site.hasOrders { ops = try await model.api.ops(site: site.id, range: range) }
            if site.queueOnly { queue = try await model.api.tool("queue_report", site: site.id, range.args) }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// 這個網站可以管理的所有內容：兩欄、一格一個，最常用的（商店、行銷、顧客）在上面
struct SiteIndex: View {
    let site: SiteSummary
    @Environment(AppModel.self) private var model
    @State private var schema: SiteSchema?

    private struct Item: Identifiable {
        let id: String
        let icon: String
        let title: String
        let route: Route
    }

    private static let order = ["商店", "行銷", "顧客", "內容", "網站設定", "自動化"]

    private var reports: [Item] {
        var out: [Item] = []
        if site.hasReport { out.append(Item(id: "ops", icon: "presentation-chart-line", title: "營運報表", route: .report(site: site.id))) }
        if site.hasTraffic { out.append(Item(id: "traffic", icon: "chart-bar", title: "流量", route: .traffic(site: site.id))) }
        if site.tools.contains("search_report") { out.append(Item(id: "search", icon: "magnifying-glass", title: "Google 搜尋", route: .searchConsole(site: site.id))) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            if let schema {
                let groups = EntityStyle.groups(for: schema).sorted {
                    (Self.order.firstIndex(of: $0.title) ?? 99) < (Self.order.firstIndex(of: $1.title) ?? 99)
                }
                ForEach(groups, id: \.title) { group in
                    section(group.title, group.entities.map { e in
                        Item(id: e.key, icon: EntityStyle.icon(e.key), title: e.label,
                             route: e.singleton ? .record(site: site.id, entity: e.key, id: nil) : .collection(site: site.id, entity: e.key))
                    })
                }
            } else if let error = model.schemaErrors[site.id] {
                ErrorNote(message: error) { Task { schema = await model.schema(for: site.id, reload: true) } }
            } else {
                SkeletonRows(rows: 5)
            }
            if !reports.isEmpty { section("報表", reports) }
        }
        .task { schema = await model.schema(for: site.id) }
    }

    private func section(_ title: String, _ items: [Item]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .textRole(.xs)
                .foregroundStyle(Theme.muted)
                .padding(.bottom, 4)
            let rows = stride(from: 0, to: items.count, by: 2).map { Array(items[$0..<min($0 + 2, items.count)]) }
            VStack(spacing: 0) {
                ForEach(rows, id: \.first?.id) { row in
                    Rule(color: Theme.hair)
                    HStack(spacing: 16) {
                        ForEach(row) { cell($0) }
                        if row.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                    }
                }
                Rule(color: Theme.hair)
            }
        }
    }

    private func cell(_ item: Item) -> some View {
        NavigationLink(value: item.route) {
            HStack(spacing: 12) {
                HeroIcon(item.icon, size: 19)
                    .foregroundStyle(Theme.ink2)
                    .frame(width: 22)
                Text(item.title)
                    .textRole(.h4)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.row)
    }
}
