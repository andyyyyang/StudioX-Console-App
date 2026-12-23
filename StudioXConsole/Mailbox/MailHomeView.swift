import SwiftUI

/// 信箱：資料夾、搜尋、一列一封。左滑封存、丟垃圾桶，右滑已讀／未讀；可疑的標出來，確定是釣魚的在隔離區。
/// 有好幾個網站時排在一起，可以只看一個。還沒有新信箱的網站照舊（MailboxView）。
struct MailHomeView: View {
    @Environment(AppModel.self) private var model
    @State private var hub: MailHub?
    @State private var folder = MailFolder.inbox
    @State private var site: String?
    @State private var search = ""
    @State private var writing: MailWriteRequest?
    @State private var openingDraft: String?

    private var capable: [SiteSummary] { model.sites.filter(\.hasMailbox) }
    private var chosen: [SiteSummary] { site.map { id in capable.filter { $0.id == id } } ?? capable }
    private var others: Bool { model.sites.contains { $0.hasSupport && !$0.hasMailbox } }

    var body: some View {
        if capable.isEmpty { MailboxView() } else { content }
    }

    private var content: some View {
        List {
            Group {
                PageHeader("信箱", subtitle: subtitle)
                    .padding(.top, 12)
                FilterBar(items: folders, selection: $folder, title: \.title, count: count)
                    .padding(.vertical, 6)
                SearchField(text: $search, prompt: folder == .quarantine || folder == .trash ? "搜尋\(folder.title)" : "搜尋信件")
                    .padding(.bottom, 8)
                if let hub, !hub.failed.isEmpty {
                    ErrorNote(message: "\(hub.failed.joined(separator: "、"))這次沒讀到") { Task { await hub.reload(sites: chosen) } }
                }
            }
            .plainRow()
            rows
            if others {
                NavigationLink("其他網站的信") { MailboxView() }
                    .foregroundStyle(Theme.muted)
                    .plainRow()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .frame(maxWidth: Metric.readable)
        .frame(maxWidth: .infinity)
        .brandPage()
        .pageTitle("信箱")
        .refreshable { await hub?.reload(sites: chosen) }
        .toolbar {
            if capable.count > 1 {
                ToolbarItem(placement: .topBarTrailing) { sitePicker }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { writing = MailWriteRequest(site: site ?? "", content: MailDraftContent()) } label: { HeroIcon("pencil-square", size: 19) }
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel("寫信")
            }
        }
        .sheet(item: $writing, onDismiss: { Task { await hub?.reload(sites: chosen) } }) { MailWriteView(request: $0) }
        .task(id: MailQuery(folder: folder, site: site, text: search)) {
            let hub = hub ?? MailHub(api: model.api, cache: model.mailCache)
            self.hub = hub
            if DemoServer.screenshots, !hub.loaded, let f = UserDefaults.standard.string(forKey: "demoFolder").flatMap(MailFolder.init), f != folder {
                folder = f
                return
            }
            // 打字停一下才去搜
            if !search.isEmpty {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
            }
            await hub.open(folder, query: search.trimmingCharacters(in: .whitespaces), sites: chosen)
        }
        // 回到清單：打開過的先變已讀（重新整理由上面的 task 做）
        .onAppear {
            hub?.markOpened()
            MailWebPool.warm()
        }
        .onAppear {
            guard DemoServer.screenshots, UserDefaults.standard.bool(forKey: "demoWrite"), writing == nil else { return }
            var c = MailDraftContent()
            c.to = ["hello@paperbox.example"]
            writing = MailWriteRequest(site: capable.first?.id ?? "", content: c)
        }
    }

    private var folders: [MailFolder] { MailFolder.allCases }

    private func count(_ f: MailFolder) -> Int? {
        guard let c = hub?.counts else { return nil }
        return switch f {
        case .inbox: c.unread
        case .drafts: c.drafts
        case .quarantine: c.quarantineNew
        default: nil
        }
    }

    private var subtitle: String? {
        guard let hub, hub.loaded else { return nil }
        if folder == .quarantine { return "疑似釣魚的信先放這裡，連結和附件都鎖著" }
        let n = hub.counts.unread
        return n > 0 ? "\(n) 封未讀" : "都看過了"
    }

    private var sitePicker: some View {
        Menu {
            Picker("網站", selection: $site) {
                Text("全部網站").tag(String?.none)
                ForEach(capable) { Text($0.name).tag(String?.some($0.id)) }
            }
        } label: {
            if let one = site.flatMap({ model.site($0) }) {
                SiteIconView(site: one, size: 22)
            } else {
                Image(systemName: "line.3.horizontal.decrease").foregroundStyle(Theme.ink)
            }
        }
        .accessibilityLabel("只看一個網站")
    }

    @ViewBuilder
    private var rows: some View {
        if let hub, hub.loaded || !hub.items.isEmpty {
            if hub.items.isEmpty && !hub.hasMore {
                EmptyState(title: search.isEmpty ? folder.empty : "找不到「\(search)」", message: "")
                    .plainRow()
            }
            ForEach(hub.items) { item in
                row(item)
            }
            if hub.hasMore {
                LoadingRow(text: "載入更早的…")
                    .plainRow()
                    .onAppear { Task { await hub.more() } }
            }
        } else {
            SkeletonRows(rows: 6).plainRow()
        }
    }

    @ViewBuilder
    private func row(_ item: MailListItem) -> some View {
        let showSite = capable.count > 1 && site == nil
        Group {
            if item.kind == .draft {
                Button { open(draft: item) } label: { MailListRow(item: item, site: showSite ? model.site(item.site) : nil) }
                    .opacity(openingDraft == item.id ? 0.45 : 1)
            } else {
                // 整列就是連結，上面不再疊別的手勢（會搶走點擊）；清單自帶的箭頭不要
                NavigationLink(value: Route.mail(site: item.site, id: item.mailID)) {
                    MailListRow(item: item, site: showSite ? model.site(item.site) : nil)
                }
                .navigationLinkIndicatorVisibility(.hidden)
            }
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(Theme.hair)
        .listRowInsets(EdgeInsets(top: 0, leading: Metric.gutter, bottom: 0, trailing: Metric.gutter))
        .swipeActions(edge: .leading) {
            if item.kind == .received, item.folder != .trash {
                Button(item.unread ? "已讀" : "未讀") { act(item.unread ? "read" : "unread", item) }.tint(Theme.ink2)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: item.kind != .draft) { trailing(item) }
        .contextMenu {
            if item.kind != .draft, item.folder != .trash, item.folder != .quarantine {
                Button(item.starred ? "拿掉星號" : "加星號", systemImage: item.starred ? "star.slash" : "star") { act(item.starred ? "unstar" : "star", item) }
            }
        }
    }

    @ViewBuilder
    private func trailing(_ item: MailListItem) -> some View {
        switch item.folder {
        case .drafts:
            Button("丟掉", role: .destructive) { discard(item) }
        case .trash:
            Button("放回去") { act("restore", item) }.tint(Theme.primary)
        case .archive:
            Button("放回收件匣") { act("unarchive", item) }.tint(Theme.primary)
            Button("刪除", role: .destructive) { act("trash", item) }
        case .inbox:
            Button("封存") { act("archive", item) }.tint(Theme.primary)
            Button("刪除", role: .destructive) { act("trash", item) }
        default:
            Button("刪除", role: .destructive) { act("trash", item) }
        }
    }

    private func act(_ action: String, _ item: MailListItem) {
        Task {
            if let error = await hub?.act(action, item, sites: chosen) { model.show(error, tone: .danger) }
        }
    }

    private func open(draft item: MailListItem) {
        guard openingDraft == nil else { return }
        openingDraft = item.id
        Task {
            defer { openingDraft = nil }
            do { writing = MailWriteRequest(site: item.site, content: try await model.api.mailDraft(site: item.site, id: item.mailID)) } catch {
                model.show(error.localizedDescription, tone: .danger)
                await hub?.reload(sites: chosen)
            }
        }
    }

    private func discard(_ item: MailListItem) {
        withAnimation(Motion.ease) { hub?.removeDraft(item) }
        Task {
            do { try await model.api.discardMailDraft(site: item.site, id: item.mailID) } catch {
                model.show(error.localizedDescription, tone: .danger)
                await hub?.reload(sites: chosen)
            }
        }
    }
}

private struct MailQuery: Equatable {
    var folder: MailFolder
    var site: String?
    var text: String
}

private extension View {
    func plainRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: Metric.gutter, bottom: 4, trailing: Metric.gutter))
    }
}

/// 一列：未讀的圓點、寄件人、時間；主旨（可疑的前面標一下）；開頭一行，隔離區換成為什麼擋
struct MailListRow: View {
    let item: MailListItem
    var site: SiteSummary?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(item.unread ? Theme.accent : .clear)
                .frame(width: 8, height: 8)
                .padding(.top, 7)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(item.kind == .received ? item.who : "給 \(item.who)")
                        .font(.brand(16, item.unread ? .semibold : .medium, relativeTo: .headline))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if item.starred { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Theme.accent).accessibilityLabel("有星號") }
                    if item.attachments > 0 { Image(systemName: "paperclip").font(.system(size: 12)).foregroundStyle(Theme.muted).accessibilityLabel("有附件") }
                    if let site { SiteIconView(site: site, size: 16).accessibilityLabel(site.name) }
                    if let at = item.at {
                        Text(at.relativeText)
                            .textRole(.xs)
                            .foregroundStyle(item.unread ? Theme.accentText : Theme.muted)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                HStack(spacing: 7) {
                    if item.risk == .caution { StatusBadge("可疑", tone: .warning) }
                    Text(item.subject)
                        .font(.brand(14.5, item.unread ? .semibold : .regular, relativeTo: .subheadline))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
                Text(second)
                    .textRole(.small)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(item.risk == .quarantine ? 2 : 1)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(.vertical, 13)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(item.unread ? "未讀" : "")
    }

    private var second: String {
        if item.risk == .quarantine, let reason = item.reason { return reason }
        let s = item.preview.isEmpty ? "" : MailText.preview(item.preview)
        return s.isEmpty ? "（沒有內容）" : s
    }
}
