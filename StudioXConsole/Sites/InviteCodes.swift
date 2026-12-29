import LinkPresentation
import SwiftUI

// 負責人在 App 裡發邀請碼（console 的 /api/app/invite-codes，和網頁的 /codes 同一套）：
// 選職能、幾個人、幾天 → 拿到碼 → 「傳給對方」打開 iPhone 的分享（AirDrop、LINE、訊息…）。
// 傳出去的是帶著碼的連結：對方打開、登入或註冊後就能加入，不用自己打碼。

struct InviteCode: Identifiable, Hashable {
    let id: String
    let code: String
    let url: URL
    let level: String
    let uses: Int
    let maxUses: Int
    let expiresAt: Date?

    init?(_ j: JSONValue) {
        guard let id = j["id"]?.string, let code = j["code"]?.string, let url = j["url"]?.string.flatMap(URL.init(string:)) else { return nil }
        self.id = id
        self.code = code
        self.url = url
        level = j["level"]?.string ?? "staff"
        uses = j["uses"]?.int ?? 0
        maxUses = j["maxUses"]?.int ?? 1
        expiresAt = j["expiresAt"]?.date
    }

    /// 1月5日前
    var until: String { expiresAt.map { "到 \($0.dayText)" } ?? "" }
}

struct InviteCodeSheet: View {
    let site: SiteSummary
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var codes: [InviteCode]?
    @State private var level = "staff"
    @State private var people = 1
    @State private var days = 7
    /// 剛產生的那一個：整頁顯示，直接傳出去
    @State private var made: InviteCode?
    @State private var sharing: InviteCode?
    @State private var stopping: InviteCode?
    @State private var busy = false
    @State private var error: String?

    /// 不能給負責人（console 也擋）；門市人員要網站後台有這個職能，由 console 說
    nonisolated static let everySite = ["staff", "fulfillment", "manager"]
    @State private var levels = InviteCodeSheet.everySite

    private var hint: String {
        switch level {
        case "manager": "改網站內容、管訂單、退款、庫存、折價券和行銷"
        case "fulfillment": "處理訂單：出貨、退款、回客服、發補償折價券"
        case "store": "叫號、看叫號和領券的報表，看不到網路訂單和客人資料"
        default: "看訂單和客戶、填貨運單號、回客服，不能退款"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let made { result(made) } else { form }
                }
                .padding(24)
                .animation(Motion.ease, value: made)
            }
            .safeAreaInset(edge: .bottom) { action }
            .background { Theme.sheet.ignoresSafeArea() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(made == nil ? "取消" : "完成") { dismiss() } }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large])
        .task { await load() }
        .sheet(item: $sharing) { c in
            InviteShareSheet(url: c.url, title: "加入「\(site.name)」的 StudioX 後台", message: "邀請你加入「\(site.name)」的 StudioX 後台。打開連結，用 Apple 或 Email 註冊就能加入。邀請碼：\(c.code)")
                .presentationDetents([.medium, .large])
                .ignoresSafeArea()
        }
        .confirmationDialog("停用這個邀請碼？", isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }), titleVisibility: .visible, presenting: stopping) { c in
            Button("停用 \(c.code)", role: .destructive) { Task { await stop(c) } }
        } message: { _ in
            Text("還沒加入的人就不能再用它；已經加入的人不受影響。")
        }
    }

    // MARK: 選職能、幾個人、幾天

    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 6) {
            Headline("發邀請碼", role: .h2)
            Text("邀請別人一起管理「\(site.name)」")
                .textRole(.small)
                .foregroundStyle(Theme.ink2)
        }
        AdminPicker(label: "職能", selection: $level, options: levels.map { ($0, ConsoleLevel.label($0)) }, hint: hint)
        HStack(alignment: .top, spacing: 14) {
            AdminPicker(label: "幾個人用", selection: $people, options: [1, 2, 3, 5, 10, 20].map { ($0, "\($0) 個人") })
            AdminPicker(label: "幾天有效", selection: $days, options: [1, 7, 14, 30].map { ($0, "\($0) 天") })
        }
        if let error { ErrorNote(message: error) }
        if let codes, !codes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("還能用的邀請碼", role: .h3) { EmptyView() }
                RuledList {
                    ForEach(codes) { row($0) }
                }
            }
            .padding(.top, 6)
        }
    }

    private func row(_ c: InviteCode) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(c.code)
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.ink)
                Text("\(ConsoleLevel.label(c.level))・\(c.uses)／\(c.maxUses) 人・\(c.until)")
                    .textRole(.xs)
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            Button("傳送") { sharing = c }
                .buttonStyle(.brand(.ghost, size: .sm))
            Button("停用") { stopping = c }
                .buttonStyle(.brand(.quiet, size: .sm))
        }
        .disabled(busy)
        .padding(.vertical, 11)
    }

    // MARK: 產生好了

    @ViewBuilder private func result(_ c: InviteCode) -> some View {
        Headline("邀請碼好了", role: .h2)
        Text(c.code)
            .font(.system(size: 38, weight: .semibold, design: .monospaced))
            .foregroundStyle(Theme.ink)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 30)
            .background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: Metric.radius))
        Text("「\(site.name)」的\(ConsoleLevel.label(c.level))，\(c.maxUses) 個人可以用，\(c.until)。對方打開連結就帶好邀請碼，不用自己打。")
            .textRole(.small)
            .foregroundStyle(Theme.ink2)
            .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 10) {
            CopyButton(text: c.url.absoluteString, title: "複製連結")
            Button("再發一個") { made = nil }
                .buttonStyle(.brand(.quiet, size: .sm))
        }
    }

    private var action: some View {
        Button {
            if let made { sharing = made } else { Task { await make() } }
        } label: {
            if busy { ProgressView().tint(Theme.page) } else { Text(made == nil ? "產生邀請碼" : "傳給對方") }
        }
        .buttonStyle(.brand(.accent, size: .lg, fullWidth: true))
        .disabled(busy)
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .background(Theme.sheet)
    }

    // MARK: 資料

    private func load() async {
        do {
            let r = try await model.api.inviteCodes(site: site.id)
            codes = r.codes
            levels = r.levels
        } catch {
            self.error = error.localizedDescription
        }
        // UI 截圖：-demoInvite made|share 直接產生、打開分享
        if DemoServer.screenshots, let scene = UserDefaults.standard.string(forKey: "demoInvite"), scene != "form", made == nil {
            level = "fulfillment"
            await make()
            if scene == "share" { sharing = made }
        }
    }

    private func make() async {
        busy = true
        defer { busy = false }
        error = nil
        do {
            let r = try await model.api.makeInviteCode(site: site.id, level: level, people: people, days: days)
            codes = r.codes
            made = r.codes.first { $0.id == r.id }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func stop(_ c: InviteCode) async {
        busy = true
        defer { busy = false }
        error = nil
        do {
            codes = try await model.api.stopInviteCode(site: site.id, id: c.id)
            model.show("停用了 \(c.code)")
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - 分享

/// iPhone 的分享選單。AirDrop 只給連結（混了文字，對方收到的會是檔案而不是直接打開網頁）；LINE、訊息、信件多帶一段說明
private struct InviteShareSheet: UIViewControllerRepresentable {
    let url: URL
    let title: String
    let message: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [LinkItem(url: url, title: title), MessageItem(text: message)], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}

    private final class LinkItem: NSObject, UIActivityItemSource {
        let url: URL
        let title: String

        init(url: URL, title: String) {
            self.url = url
            self.title = title
        }

        func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { url }
        func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? { url }
        func activityViewController(_ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?) -> String { title }

        func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
            let data = LPLinkMetadata()
            data.originalURL = url
            data.url = url
            data.title = title
            return data
        }
    }

    private final class MessageItem: NSObject, UIActivityItemSource {
        let text: String

        init(text: String) { self.text = text }

        func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { text }
        func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? {
            type == .airDrop || type == .copyToPasteboard ? nil : text
        }
    }
}
