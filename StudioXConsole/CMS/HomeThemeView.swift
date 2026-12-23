import SafariServices
import SwiftUI

// 首頁主題（網站的 home_theme：聖誕節、過年…）：和網站後台「商店設定 → 首頁主題」同一份設定。
// 平常照日期自動換；一個主題一列，點開才看得到改日期、先看樣子、直接掛上，過了的收在最下面。
// 主題的名字、日期、圖都由網站給，App 不認得任何一個主題：網站加一個，這裡就多一列，不用改版。

// MARK: - 資料

struct HomeTheme: Identifiable, Hashable {
    let id: String
    let name: String
    /// 檔期（YYYY-MM-DD，頭尾兩天都算；可以直接比大小）。原本的城市沒有
    let dates: ThemeDates?
    /// 過了的主題：下一次同樣的月日
    let nextYear: ThemeDates?
    let image: URL?
    let previewURL: URL?
}

struct ThemeDates: Hashable {
    var from: String
    var to: String
}

/// 網站的主題清單和現在的設定（get home_theme）
struct HomeThemeState: Hashable {
    static let auto = "auto"

    /// auto＝照日期自動換；其他＝直接掛上的那一個
    let picked: String
    /// 首頁現在是哪一個
    let current: String
    /// 台北的今天（網站給的，不看手機的時鐘）
    let today: String
    /// 沒有排主題的日子的樣子
    let plain: HomeTheme
    let themes: [HomeTheme]
    /// 縮圖只看圖的這一塊（0–1）
    let focus: CGRect

    init?(_ json: JSONValue) {
        guard let t = json["homeTheme"], let picked = t["theme"]?.string, let today = t["today"]?.string, let plain = t["plain"] else { return nil }
        self.picked = picked
        self.today = today
        current = t["current"]?.string ?? ""
        self.plain = Self.parse(plain)
        themes = (t["themes"]?.array ?? []).map(Self.parse)
        let f = t["imageFocus"] ?? .null
        focus = CGRect(x: f["x"]?.double ?? 0, y: f["y"]?.double ?? 0, width: f["w"]?.double ?? 1, height: f["h"]?.double ?? 1)
    }

    private static func parse(_ j: JSONValue) -> HomeTheme {
        let url = { (k: String) in j[k]?.string.flatMap(URL.init(string:)) }
        return HomeTheme(id: j["id"]?.string ?? "", name: j["name"]?.string ?? "", dates: dates(j), nextYear: j["nextYear"].flatMap(dates),
                         image: url("image"), previewURL: url("previewUrl"))
    }

    private static func dates(_ j: JSONValue) -> ThemeDates? {
        guard let from = j["from"]?.string, let to = j["to"]?.string else { return nil }
        return ThemeDates(from: from, to: to)
    }

    var isAuto: Bool { picked == Self.auto }

    /// 選的主題、每個主題的日期都一樣（過了午夜「今天」會變，那不算有人改過）
    func sameSettings(as other: HomeThemeState) -> Bool {
        picked == other.picked && themes.map(\.id) == other.themes.map(\.id) && themes.map(\.dates) == other.themes.map(\.dates)
    }

    func theme(_ id: String) -> HomeTheme { themes.first { $0.id == id } ?? plain }

    /// 還沒過的，照日期排
    var coming: [HomeTheme] {
        themes.filter { ($0.dates?.to ?? "") >= today }.sorted { ($0.dates?.from ?? "") < ($1.dates?.from ?? "") }
    }

    /// 清單的順序：正在掛的在最上面，其他照日期，沒有日期的「原本」放最後
    var rows: [HomeTheme] {
        let now = theme(current)
        return [now] + coming.filter { $0.id != now.id } + (now.id == plain.id ? [] : [plain])
    }

    /// 過了的（最近過的在前）；正在掛的不算
    var past: [HomeTheme] {
        themes.filter { ($0.dates?.to ?? "") < today && $0.id != current }.sorted { ($0.dates?.to ?? "") > ($1.dates?.to ?? "") }
    }

    /// 最上面那句：現在是哪一個、接著換哪一個
    var summary: String {
        let now = theme(current)
        guard isAuto else { return "「\(now.name)」會一直掛著，日期到了也不會自己換。" }
        var s = "現在是「\(now.name)」"
        if let to = now.dates?.to { s += "，掛到 \(Self.day(to))" }
        s += "。"
        if let next = coming.first(where: { ($0.dates?.from ?? "") > today }), let from = next.dates?.from {
            s += "\(Self.day(from)) 換成「\(next.name)」。"
        }
        return s
    }

    /// 日期哪裡不對，直接給人看的一句話（和網站同一套規則；存的時候網站會再檢查一次）
    func problem(_ d: ThemeDates, for theme: HomeTheme) -> String? {
        if d.to < d.from { return "結束日比開始日還早，請改一下。" }
        for other in themes where other.id != theme.id {
            guard let o = other.dates, o.from <= d.to, o.to >= d.from else { continue }
            let from = max(d.from, o.from), to = min(d.to, o.to)
            return "和「\(other.name)」在 \(Self.day(from))\(from == to ? "" : "–\(Self.day(to))") 重疊了，一天只能掛一個，請錯開。"
        }
        return nil
    }

    /// 2026-12-31 → 12/31
    static func day(_ s: String) -> String {
        s.split(separator: "-").dropFirst().compactMap { Int($0) }.map(String.init).joined(separator: "/")
    }

    /// 12/23–12/31；離今天很遠的（明年那一檔、去年的）加上年份
    func range(_ d: ThemeDates) -> String {
        let withYear = { (s: String) in "\(s.prefix(4))/\(Self.day(s))" }
        let far = abs(Self.days(from: today, to: d.from)) > 300
        return "\(far ? withYear(d.from) : Self.day(d.from))–\(far && d.from.prefix(4) != d.to.prefix(4) ? withYear(d.to) : Self.day(d.to))"
    }

    private static func days(from a: String, to b: String) -> Int {
        let date = { (s: String) -> Date? in
            let p = s.split(separator: "-").compactMap { Int($0) }
            return p.count == 3 ? Calendar.taipei.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
        }
        guard let x = date(a), let y = date(b) else { return 0 }
        return Calendar.taipei.dateComponents([.day], from: x, to: y).day ?? 0
    }
}

// MARK: - 清單

struct HomeThemeView: View {
    let site: String
    @Environment(AppModel.self) private var model
    @State private var state: HomeThemeState?
    @State private var canEdit = false
    @State private var error: String?
    @State private var showPast = false
    @State private var editing: HomeTheme?
    @State private var proposal: Proposal?
    @State private var returning = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                PageHeader("首頁主題", eyebrow: model.site(site)?.name ?? site)
                    .reveal()
                if let error {
                    ErrorNote(message: error) { Task { await load() } }
                }
                if let state {
                    status(state)
                    list(state)
                } else if error == nil {
                    SkeletonRows(rows: 4)
                }
            }
            .frame(maxWidth: Metric.readable, alignment: .leading)
            .pageWidth()
            .padding(.top, 16)
            .padding(.bottom, 64)
        }
        .refreshable { await Task { await load() }.value }
        .brandPage()
        .pageTitle("首頁主題")
        .sheet(item: $editing) { theme in
            HomeThemeSheet(site: site, themeID: theme.id, state: $state, canEdit: canEdit)
        }
        .confirmSheet($proposal, siteName: { model.site($0)?.name ?? $0 }) { _ in
            Task { await finishedReturning() }
        }
        .task { await load() }
    }

    private func load() async {
        canEdit = await model.schema(for: site)?.entity("home_theme")?.canUpdate ?? false
        do {
            state = try await model.api.homeTheme(site: site)
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// 最上面那塊：平常是「照日期自動換」；直接掛上的時候變色，旁邊一顆改回自動
    private func status(_ s: HomeThemeState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                HeroIcon("calendar-days", size: 22)
                    .foregroundStyle(s.isAuto ? Theme.accentText : Theme.warningFG)
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.isAuto ? "照日期自動換" : "你直接掛上的")
                        .textRole(.h4)
                        .foregroundStyle(Theme.ink)
                    Text(s.summary)
                        .textRole(.small)
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            if !s.isAuto, canEdit {
                Button {
                    Task { await returnToAuto() }
                } label: {
                    HStack(spacing: 8) {
                        if returning { ProgressView().controlSize(.small).tint(Theme.page) }
                        Text("改回自動")
                    }
                }
                .buttonStyle(.brand(.primary, fullWidth: true))
                .disabled(returning)
            }
        }
        .padding(16)
        .background(s.isAuto ? Theme.accentSoft : Theme.warningFG.opacity(0.13), in: .rect(cornerRadius: Metric.radiusLg))
    }

    @ViewBuilder
    private func list(_ s: HomeThemeState) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RuledList {
                ForEach(s.rows) { row($0, s) }
            }
            if !s.past.isEmpty {
                Button {
                    withAnimation(Motion.fast) { showPast.toggle() }
                } label: {
                    HStack {
                        Text("過了的主題（\(s.past.count)）")
                            .textRole(.small)
                            .foregroundStyle(Theme.muted)
                        Spacer()
                        HeroIcon("chevron-down", size: 16)
                            .foregroundStyle(Theme.muted)
                            .rotationEffect(.degrees(showPast ? 180 : 0))
                    }
                    .frame(minHeight: 52)
                    .contentShape(.rect)
                }
                .buttonStyle(.row)
                .accessibilityValue(showPast ? "已展開" : "已收合")
                if showPast {
                    RuledList {
                        ForEach(s.past) { row($0, s) }
                    }
                }
            }
        }
    }

    private func row(_ theme: HomeTheme, _ s: HomeThemeState) -> some View {
        Button { editing = theme } label: {
            HStack(spacing: 14) {
                ThemeThumb(url: theme.image, focus: s.focus)
                VStack(alignment: .leading, spacing: 3) {
                    Text(theme.name)
                        .textRole(.h4)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(theme.dates.map(s.range) ?? "沒有排主題的日子")
                        .textRole(.xs)
                        .foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 8)
                if theme.id == s.current { StatusBadge("現在", tone: .active) }
                HeroIcon("chevron-right", size: 16)
                    .foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.row)
    }

    private func returnToAuto() async {
        guard let shown = state else { return }
        returning = true
        defer { returning = false }
        do {
            let outcome = try await model.api.proposeHomeTheme(site: site, ["theme": .string(HomeThemeState.auto)], shown: shown) { state = $0 }
            switch try await model.api.homeThemeTap(outcome) {
            case .needsConfirmation(let p): proposal = p
            case .done: await finishedReturning()
            }
        } catch {
            model.show(error.localizedDescription, tone: .danger)
        }
    }

    private func finishedReturning() async {
        model.show("改回照日期自動換了")
        await load()
    }
}

// MARK: - 一個主題：改日期、先看樣子、直接掛上

private struct HomeThemeSheet: View {
    let site: String
    let themeID: String
    @Binding var state: HomeThemeState?
    let canEdit: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// 改了還沒存的日期
    @State private var draft: ThemeDates?
    @State private var busy: Action?
    @State private var error: String?
    @State private var proposal: Proposal?
    @State private var previewing = false

    private enum Action { case dates, pin }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let state {
                    content(state.theme(themeID), state)
                        .padding(20)
                        .frame(maxWidth: Metric.readable, alignment: .leading)
                        .frame(maxWidth: .infinity)
                }
            }
            .background { Theme.sheet.ignoresSafeArea() }
            .navigationTitle(state?.theme(themeID).name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉") { dismiss() }.disabled(busy != nil)
                }
            }
        }
        .presentationDragIndicator(.visible)
        // 日期改到一半不小心往下滑：先不要關掉
        .interactiveDismissDisabled(busy != nil || draft != nil)
        .confirmSheet($proposal, siteName: { model.site($0)?.name ?? $0 }) { _ in
            Task { await finished(draft == nil ? "掛上了，一分鐘內換好" : "日期改好了") }
        }
        .fullScreenCover(isPresented: $previewing) {
            if let url = state?.theme(themeID).previewURL { SafariPage(url: url).ignoresSafeArea() }
        }
    }

    @ViewBuilder
    private func content(_ theme: HomeTheme, _ s: HomeThemeState) -> some View {
        let pinned = !s.isAuto && s.picked == theme.id
        VStack(alignment: .leading, spacing: 28) {
            RemoteImage(url: theme.image, aspect: 3 / 2, radius: Metric.radiusLg)
                .accessibilityHidden(true)

            if let saved = theme.dates {
                dates(theme, saved, s)
            }
            if let error { ErrorNote(message: error) }

            VStack(alignment: .leading, spacing: 12) {
                if theme.previewURL != nil {
                    Button("先看樣子") { previewing = true }
                        .buttonStyle(.brand(.ghost, fullWidth: true))
                }
                if canEdit, !pinned {
                    Button { Task { await pin(theme) } } label: { label("直接掛上", busy: busy == .pin) }
                        .buttonStyle(.brand(.ghost, fullWidth: true))
                        .disabled(busy != nil || draft != nil)
                }
                Text(note(pinned: pinned))
                    .textRole(.xs)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func note(pinned: Bool) -> String {
        if !canEdit { return "你的職能只能查看，要換主題請找店長或負責人。" }
        if pinned { return "現在是直接掛上的，要換掉就回上一頁按「改回自動」。" }
        if draft != nil { return "先儲存或取消日期，才能直接掛上。" }
        return "先看樣子只有你看得到。直接掛上之後，客人的首頁一分鐘內就會換，日期到了也不會自己換，直到你改回自動。"
    }

    @ViewBuilder
    private func dates(_ theme: HomeTheme, _ saved: ThemeDates, _ s: HomeThemeState) -> some View {
        let problem = draft.flatMap { s.problem($0, for: theme) }
        VStack(alignment: .leading, spacing: 16) {
            // 字放大到一排放不下時改成上下排
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 20) { fields(saved) }
                VStack(alignment: .leading, spacing: 16) { fields(saved) }
            }
            .disabled(!canEdit || busy != nil)
            if let problem {
                Text(problem)
                    .textRole(.small)
                    .foregroundStyle(Theme.dangerFG)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if draft != nil {
                HStack(spacing: 10) {
                    Button("取消") { withAnimation(Motion.fast) { draft = nil; error = nil } }
                        .buttonStyle(.brand(.ghost, fullWidth: true))
                        .disabled(busy != nil)
                    Button { Task { await saveDates(theme) } } label: { label("儲存日期", busy: busy == .dates) }
                        .buttonStyle(.brand(.accent, fullWidth: true))
                        .disabled(busy != nil || problem != nil)
                }
            } else if canEdit, let next = theme.nextYear {
                Button("填下一年的同一天") { withAnimation(Motion.fast) { draft = next } }
                    .buttonStyle(.brand(.ghost, fullWidth: true))
            }
        }
    }

    @ViewBuilder
    private func fields(_ saved: ThemeDates) -> some View {
        DateField(label: "第一天", value: bind(\.from, saved), dateOnly: true)
        DateField(label: "最後一天", value: bind(\.to, saved), dateOnly: true)
    }

    /// 改回原本的日期就當作沒改
    private func bind(_ key: WritableKeyPath<ThemeDates, String>, _ saved: ThemeDates) -> Binding<JSONValue> {
        Binding(get: { .string((draft ?? saved)[keyPath: key]) }, set: { value in
            guard let day = value.string else { return }
            var next = draft ?? saved
            next[keyPath: key] = day
            error = nil
            withAnimation(Motion.fast) { draft = next == saved ? nil : next }
        })
    }

    private func label(_ text: String, busy: Bool) -> some View {
        HStack(spacing: 8) {
            if busy { ProgressView().controlSize(.small) }
            Text(text)
        }
    }

    // MARK: 寫

    /// 只送改過的那一天，別的主題不碰
    private func saveDates(_ theme: HomeTheme) async {
        guard let draft, let saved = theme.dates else { return }
        var fields: [String: JSONValue] = [:]
        if draft.from != saved.from { fields["\(theme.id)_from"] = .string(draft.from) }
        if draft.to != saved.to { fields["\(theme.id)_to"] = .string(draft.to) }
        // 後台剛好也改成一樣的：沒有東西要存
        guard !fields.isEmpty else { self.draft = nil; return }
        await run(.dates) {
            // 「儲存日期」本身就是確認
            switch try await model.api.homeThemeTap($0(fields)) {
            case .needsConfirmation(let p): proposal = p
            case .done: await finished("日期改好了")
            }
        }
    }

    /// 客人馬上看得到：一定跳確認卡
    private func pin(_ theme: HomeTheme) async {
        await run(.pin) {
            switch try await $0(["theme": .string(theme.id)]) {
            case .needsConfirmation(let p): proposal = p
            case .done: await finished("掛上了，一分鐘內換好")
            }
        }
    }

    private func run(_ action: Action, _ work: (([String: JSONValue]) async throws -> ConsoleAPI.WriteOutcome) async throws -> Void) async {
        guard let shown = state else { return }
        busy = action
        error = nil
        defer { busy = nil }
        do {
            try await work { fields in
                try await model.api.proposeHomeTheme(site: site, fields, shown: shown) { state = $0 }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func finished(_ message: String) async {
        if let fresh = try? await model.api.homeTheme(site: site) { state = fresh }
        model.show(message)
        dismiss()
    }
}

// MARK: - 元件

/// 清單上的小圖：只放大網站指定的那一塊，看得出是哪一個主題
private struct ThemeThumb: View {
    let url: URL?
    let focus: CGRect
    private let size = CGSize(width: 72, height: 52)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metric.radius, style: .continuous)
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                // 整張圖放大到「那一塊」剛好蓋滿小圖，再移過去
                let full = CGSize(width: size.width / focus.width, height: size.height / focus.height)
                image.resizable().scaledToFill()
                    .frame(width: full.width, height: full.height)
                    .offset(x: -full.width * focus.minX, y: -full.height * focus.minY)
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
            case .failure:
                Theme.pageAlt.overlay { HeroIcon("photo", size: 18).foregroundStyle(Theme.faint) }
            default:
                Theme.pageAlt
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.line, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// 在 App 裡打開網頁（看完按完成就回來）
private struct SafariPage: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

// MARK: - 讀寫

nonisolated enum HomeThemeError: LocalizedError {
    /// 畫面打開之後，後台（或別人）改過了
    case changed
    /// 送出之後連線斷了：可能有改到
    case unsure

    var errorDescription: String? {
        switch self {
        case .changed: "剛剛有人在後台改過，已經換成最新的。看一下，要改再按一次。"
        case .unsure: "連線斷了，不確定有沒有改到。連上網路後重新整理看一下。"
        }
    }
}

extension ConsoleAPI {
    func homeTheme(site: String) async throws -> HomeThemeState {
        guard let state = HomeThemeState(try await get(site: site, entity: "home_theme", id: nil)) else {
            throw APIError.tool("網站給的主題清單看不懂，請更新 App 再試。")
        }
        return state
    }

    /// 改之前先看網站上是不是還和畫面上一樣；不一樣就更新畫面、不送出，讓人看過再按
    func proposeHomeTheme(site: String, _ fields: [String: JSONValue], shown: HomeThemeState, refresh: (HomeThemeState) -> Void) async throws -> WriteOutcome {
        let latest = try await homeTheme(site: site)
        if !latest.sameSettings(as: shown) {
            refresh(latest)
            throw HomeThemeError.changed
        }
        return try await proposeUpdate(site: site, entity: "home_theme", id: nil, fields: fields)
    }

    /// 改日期、改回自動：按鈕本身就是確認
    func homeThemeTap(_ outcome: WriteOutcome) async throws -> WriteOutcome {
        do { return try await confirmOnTap(outcome) } catch APIError.offline { throw HomeThemeError.unsure }
    }
}
