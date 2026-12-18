import SwiftUI
import UIKit

// MARK: - 信箱
//
// 收件匣右上角的信封打開「信箱」：自己一頁，只放信（客服信、信箱裡還沒分的信），
// 一列寫寄件人、主旨、開頭兩行、時間，還沒回的粗體加圓點（像 Mail）。
// 點一串信是整串信（不是對話泡泡）：一封一張，寄件人、收件人、時間、全文；舊的收成一行、最新的一封打開。
// 對方信裡引用的舊信、Outlook 的「From: … Sent: …」、公司的保密聲明先收起來（點了才展開），
// 同一封信重複收到的只放一封。收件匣本身照舊（對話泡泡），兩邊不混在同一頁；iPad 的信箱開在右邊那一欄。

// MARK: - 把一封信拆成：正文、聲明、引用的舊信

/// 收到的信常常一整封都是：正文＋簽名＋公司的保密聲明＋整串引用的舊信（Outlook 的 From:／Sent:、Gmail 的「… 寫道：」），
/// 甚至一行一行的空白（&nbsp;）。這裡把它拆開：正文照原樣（空白行併成一行），聲明和引用另外放、預設收起來。
struct MailText: Equatable {
    /// 這封信自己寫的（含簽名）
    var body: String
    /// 保密、免責聲明（收起來）
    var footer: String?
    /// 引用的舊信（收起來）
    var quoted: String?

    init(_ raw: String) {
        let lines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .components(separatedBy: "\n")
            .map { Self.tidy($0) }

        var main = lines
        var quoted: [String] = []
        if let q = Self.quoteStart(lines) {
            main = Array(lines[..<Self.back(lines, q)])
            quoted = Array(lines[q...])
        }
        var footer: [String] = []
        if let f = main.firstIndex(where: Self.isFooter) {
            footer = Array(main[f...])
            main = Array(main[..<Self.back(main, f)])
        }
        let text = Self.squeeze(main)
        // 整封都是引用（例如只轉寄）：正文放引用的開頭，不要空白一片
        body = text.isEmpty ? Self.squeeze(quoted) : text
        let foot = Self.squeeze(footer)
        self.footer = foot.isEmpty ? nil : foot
        let quote = Self.squeeze(quoted)
        self.quoted = quote.isEmpty || text.isEmpty ? nil : quote
    }

    /// 一行的開頭（清單、收起來的信用）：正文接成一行
    var preview: String {
        body.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !Self.isSeparator($0) }
            .joined(separator: " ")
    }

    /// 清單的一行開頭（網站給的「最後一封的開頭」也可能帶著引用）
    static func preview(_ raw: String) -> String {
        MailText(raw).preview
    }

    // MARK: 規則

    /// 引用舊信的開頭：Outlook 的 From:（下面幾行有 Sent:／To:／Subject:）、
    /// -----Original Message-----、Gmail／Apple Mail 的「On … wrote:」「… 寫道：」、我們自己的「—— 先前的往來 ——」、整段都是 > 開頭
    private static func quoteStart(_ lines: [String]) -> Int? {
        for (i, raw) in lines.enumerated() {
            let s = raw.trimmingCharacters(in: .whitespaces)
            if s.isEmpty { continue }
            if matches(s, #"^(From|寄件者|寄件人|發件人)\s*[:：]"#) {
                let near = lines[(i + 1)..<min(lines.count, i + 6)]
                if near.contains(where: { matches($0.trimmingCharacters(in: .whitespaces), #"^(Sent|Date|To|Subject|Cc|寄件日期|傳送時間|日期|收件者|收件人|主旨|副本)\s*[:：]"#) }) {
                    return i
                }
            }
            if matches(s, #"^-{2,}\s*(Original Message|Forwarded message|原始郵件|原始訊息|轉寄郵件|轉寄的郵件)"#)
                || matches(s, #"^On\s.+wrote:\s*$"#)
                || matches(s, #"^.{0,80}寫道\s*[:：]\s*$"#)
                || matches(s, #"^——\s*先前的往來\s*——"#) {
                return i
            }
            if s.hasPrefix(">"), lines[i...].allSatisfy({
                let t = $0.trimmingCharacters(in: .whitespaces)
                return t.isEmpty || t.hasPrefix(">")
            }) {
                return i
            }
        }
        return nil
    }

    private static let footerMarks = [
        "本通訊及其所有附件", "本郵件僅授權", "隱私權聲明", "免責聲明", "保密聲明", "此電子郵件及其附件",
        "The information contained in this communication", "This email message is to be viewed",
        "This e-mail and any attachments", "CONFIDENTIALITY NOTICE", "DISCLAIMER:",
    ]

    private static func isFooter(_ line: String) -> Bool {
        footerMarks.contains { line.range(of: $0, options: .caseInsensitive) != nil }
    }

    private static func isSeparator(_ s: String) -> Bool {
        matches(s, #"^[-_=─—*]{3,}$"#)
    }

    /// 往上跳過空白行、分隔線（引用、聲明前面那條 ---- 不留在正文）
    private static func back(_ lines: [String], _ index: Int) -> Int {
        var i = index
        while i > 0 {
            let s = lines[i - 1].trimmingCharacters(in: .whitespaces)
            guard s.isEmpty || isSeparator(s) else { break }
            i -= 1
        }
        return i
    }

    /// 一行：拿掉行尾空白、Outlook 留下的 <mailto:…>、只剩一個網址的 <https://…>（信裡的圖片）
    private static func tidy(_ line: String) -> String {
        var s = line
        s = s.replacingOccurrences(of: #"\s*<mailto:[^>\s]+>\s*"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"^\s*<https?://[^>\s]+>\s*$"#, with: "", options: .regularExpression)
        while let last = s.last, last.isWhitespace { s.removeLast() }
        return s
    }

    /// 連著的空白行併成一行，頭尾的空白行拿掉
    private static func squeeze(_ lines: [String]) -> String {
        var out: [String] = []
        var blank = false
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !out.isEmpty && !blank { out.append("") }
                blank = true
            } else {
                out.append(line)
                blank = false
            }
        }
        while out.last == "" { out.removeLast() }
        return out.joined(separator: "\n")
    }

    private static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

/// 「名字 <email>」拆開
enum MailAddress {
    static func name(_ s: String) -> String {
        guard let lt = s.firstIndex(of: "<") else { return s }
        let name = s[..<lt].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        return name.isEmpty ? address(s) ?? s : name
    }

    static func address(_ s: String) -> String? {
        guard let lt = s.firstIndex(of: "<"), let gt = s.lastIndex(of: ">"), lt < gt else {
            return s.contains("@") ? s.trimmingCharacters(in: .whitespaces) : nil
        }
        return String(s[s.index(after: lt)..<gt])
    }
}

// MARK: - 一串信

/// 信箱模式的一封：原本的訊息、拆好的內容、同一封重複收到幾次
struct MailEntry: Identifiable {
    let message: SupportMessage
    let text: MailText
    /// 同一封信重複收到（對方的信件系統寄了兩次）：只放一封，這裡記幾次
    var copies = 1
    var id: String { message.id }

    /// 照時間排好的訊息 → 一封一封的信：同一邊、內容一樣、15 分鐘內的併成一封
    static func entries(_ messages: [SupportMessage]) -> [MailEntry] {
        var out: [MailEntry] = []
        for m in messages {
            let text = MailText(m.body)
            if let last = out.last,
               last.message.fromCustomer == m.fromCustomer,
               last.text.body == text.body,
               last.message.attachments == m.attachments,
               abs((m.at ?? .distantPast).timeIntervalSince(last.message.at ?? .distantPast)) < 15 * 60 {
                out[out.count - 1].copies += 1
                continue
            }
            out.append(MailEntry(message: m, text: text))
        }
        return out
    }
}

// MARK: - 一串信（不是對話泡泡）

/// 客服信的信箱模式：一封一封的信，舊的收成一行（點了打開），最新的一封和沒寄出的打開
struct MailThreadList: View {
    let detail: SupportThreadDetail
    /// 網站的名字（我們寄出的信寫「黃毛丫頭」）
    let siteName: String
    var canResend = false
    var resendingID: String?
    let resend: (SupportMessage) -> Void

    /// 點過的（預設打開的點了收起來，預設收起來的點了打開）
    @State private var toggled: Set<String> = []

    var body: some View {
        let entries = MailEntry.entries(detail.messages)
        VStack(alignment: .leading, spacing: 10) {
            Text(countLine(entries))
                .textRole(.xs)
                .foregroundStyle(Theme.muted)
            ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in
                let defaultOpen = i == entries.count - 1 || (entry.message.emailError?.isEmpty == false)
                MailMessageCard(
                    entry: entry,
                    sender: sender(entry.message),
                    recipient: recipient(entry.message),
                    expanded: defaultOpen != toggled.contains(entry.id),
                    toggle: {
                        withAnimation(Motion.ease) {
                            if toggled.contains(entry.id) { toggled.remove(entry.id) } else { toggled.insert(entry.id) }
                        }
                    },
                    resend: canResend && !entry.message.fromCustomer ? { resend(entry.message) } : nil,
                    resending: resendingID == entry.id
                )
            }
        }
    }

    private func countLine(_ entries: [MailEntry]) -> String {
        let merged = detail.messages.count - entries.count
        var s = "\(entries.count) 封信"
        if merged > 0 { s += "・重複收到的 \(merged) 封已併在一起" }
        return s
    }

    /// 寄件人：客人寫的是他的名字和 email；我們寄的是網站的名字（誰回的寫在後面）
    private func sender(_ m: SupportMessage) -> (name: String, detail: String?) {
        if m.fromCustomer {
            let name = m.author.isEmpty ? detail.summary.customer : m.author
            return (name, detail.contactEmail.isEmpty || detail.contactEmail == name ? nil : detail.contactEmail)
        }
        let who = m.author.isEmpty || m.author == siteName ? nil : "\(m.author) 回覆"
        return (siteName, who)
    }

    private func recipient(_ m: SupportMessage) -> String {
        if m.fromCustomer { return "寄給 \(siteName)" }
        let name = detail.summary.customer
        if detail.contactEmail.isEmpty { return "寄給 \(name)" }
        return name == detail.contactEmail ? "寄給 \(name)" : "寄給 \(name) <\(detail.contactEmail)>"
    }
}

/// 一封信：上面寄件人、收件人、時間；打開時是全文，引用的舊信、聲明各自收起來；收起來時是一行開頭
struct MailMessageCard: View {
    let entry: MailEntry
    let sender: (name: String, detail: String?)
    let recipient: String
    let expanded: Bool
    let toggle: () -> Void
    var resend: (() -> Void)?
    var resending = false

    @State private var showQuoted = false
    @State private var showFooter = false

    private var mine: Bool { !entry.message.fromCustomer }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button(action: toggle) { header }
                .buttonStyle(.plain)
                .accessibilityHint(expanded ? "收起這封信" : "打開這封信")
            if expanded {
                content
                    .transition(.opacity)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: .rect(cornerRadius: Metric.radiusLg))
        .overlay {
            RoundedRectangle(cornerRadius: Metric.radiusLg)
                .strokeBorder(mine ? Theme.accent.opacity(0.35) : Theme.line, lineWidth: 1)
        }
        .contextMenu {
            Button("複製這封信", systemImage: "doc.on.doc") { UIPasteboard.general.string = entry.text.body }
            Button("複製原始內容", systemImage: "doc.plaintext") { UIPasteboard.general.string = entry.message.body }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Avatar(name: sender.name, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(sender.name)
                        .textRole(.h4)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    if mine { StatusBadge("我們", tone: .gold) }
                    Spacer(minLength: 6)
                    if let at = entry.message.at {
                        Text(expanded ? "\(at.dayText) \(at.clockText)" : at.shortText)
                            .textRole(.xs)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                if expanded {
                    if let detail = sender.detail {
                        Text(detail)
                            .textRole(.xs)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                    Text(recipient)
                        .textRole(.xs)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                } else {
                    Text(entry.text.preview.isEmpty ? "（沒有內容）" : entry.text.preview)
                        .textRole(.small)
                        .foregroundStyle(Theme.ink2)
                        .lineLimit(1)
                    if !entry.message.attachments.isEmpty {
                        Label("附件 \(entry.message.attachments.count)", systemImage: "paperclip")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .contentShape(.rect)
    }

    @ViewBuilder
    private var content: some View {
        Rectangle().fill(Theme.hair).frame(height: 1)
        if entry.text.body.isEmpty {
            Text("（沒有內容）")
                .textRole(.body)
                .foregroundStyle(Theme.muted)
        } else {
            Text(bubbleText(entry.text.body, markdown: false))
                .textRole(.body)
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if !entry.message.attachments.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(entry.message.attachments, id: \.self) { name in
                    Label(name, systemImage: "paperclip")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.ink2)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.soft, in: .rect(cornerRadius: Metric.radiusSm))
                }
            }
        }
        if let footer = entry.text.footer {
            fold(showFooter ? "收起聲明" : "顯示保密聲明", open: $showFooter, text: footer)
        }
        if let quoted = entry.text.quoted {
            fold(showQuoted ? "收起先前的信" : "顯示引用的先前信件", open: $showQuoted, text: quoted)
        }
        if entry.copies > 1 {
            Text("同一封信收到 \(entry.copies) 次，這裡只放一封")
                .textRole(.xs)
                .foregroundStyle(Theme.muted)
        }
        if let error = entry.message.emailError, !error.isEmpty {
            Label("信沒寄出：\(error)", systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.dangerFG)
            if let resend {
                Button(action: resend) {
                    if resending { ProgressView().controlSize(.small) } else { Text("重寄") }
                }
                .buttonStyle(.brand(.ghost, size: .sm))
                .disabled(resending)
            }
        }
    }

    /// 收起來的一段（聲明、引用的舊信）：點了展開，左邊一條線、小字
    private func fold(_ title: String, open: Binding<Bool>, text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(Motion.ease) { open.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.bold))
                        .frame(width: 26, height: 16)
                        .background(Theme.soft, in: .capsule)
                    Text(title)
                        .textRole(.xs)
                }
                .foregroundStyle(Theme.muted)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if open.wrappedValue {
                Text(text)
                    .textRole(.xs)
                    .foregroundStyle(Theme.muted)
                    .textSelection(.enabled)
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Theme.line).frame(width: 2)
                    }
                    .transition(.opacity)
            }
        }
    }
}

// MARK: - 信箱：自己一頁

/// 信箱：只放信（客服信、信箱裡還沒分的信），像 Mail 一樣一列一封；點客服信打開這串信的信件清單
struct MailboxView: View {
    @Environment(AppModel.self) private var model
    @State private var history: InboxHistory?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader("信箱", subtitle: subtitle) { EmptyView() }
                list
            }
            .pageWidth()
            .padding(.top, 16)
            .padding(.bottom, 48)
        }
        .brandPage()
        .pageTitle("信箱")
        .refreshable { await history?.restart(sites: model.sites, channel: .email) }
        .task {
            guard history == nil else { return }
            let h = InboxHistory(api: model.api)
            history = h
            await h.restart(sites: model.sites, channel: .email)
        }
    }

    private var items: [InboxItem] {
        (history?.shown ?? []).filter { $0.source == .email }
    }

    private var subtitle: String? {
        guard let history, history.loaded else { return nil }
        let waiting = items.filter(\.unread).count
        return waiting > 0 ? "\(waiting) 封還沒回" : "都回了"
    }

    @ViewBuilder
    private var list: some View {
        if let history {
            if !history.failed.isEmpty {
                ErrorNote(message: "\(history.failed.joined(separator: "、")) 這次沒讀到") {
                    Task { await history.restart(sites: model.sites, channel: .email) }
                }
            }
            if history.loading && history.items.isEmpty {
                SkeletonRows(rows: 6)
            } else if items.isEmpty && !history.hasMore {
                EmptyState(title: "信箱是空的", message: "客人、廠商寄來的信會放在這裡。")
            } else {
                RuledList {
                    ForEach(items) { item in
                        NavigationLink(value: route(item)) {
                            MailRow(item: item, site: model.sites.count > 1 ? model.site(item.site) : nil)
                        }
                        .buttonStyle(.row)
                    }
                }
                if history.hasMore {
                    LoadingRow(text: "載入更早的…")
                        .onAppear { Task { await history.loadMore() } }
                }
            }
        } else {
            SkeletonRows(rows: 6)
        }
    }

    /// 客服信用信件的樣子打開；信箱裡還沒分的信照原本的頁面
    private func route(_ item: InboxItem) -> Route {
        if case .thread(let site, let id) = item.route { return .mailThread(site: site, id: id) }
        return item.route
    }
}

// MARK: - 清單的一列（像 Mail）

/// 信箱模式的一列：還沒回的左邊一個圓點、名字和主旨粗體；寄件人、時間；主旨；開頭兩行；附件、訂單
struct MailRow: View {
    let item: InboxItem
    let site: SiteSummary?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(item.unread ? Theme.accent : .clear)
                .frame(width: 8, height: 8)
                .padding(.top, 7)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(MailAddress.name(item.name))
                        .font(.brand(16, item.unread ? .semibold : .medium, relativeTo: .headline))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if let site {
                        SiteIconView(site: site, size: 16)
                            .accessibilityLabel(site.name)
                    }
                    if let at = item.at {
                        Text(at.relativeText)
                            .textRole(.xs)
                            .foregroundStyle(item.unread ? Theme.accentText : Theme.muted)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                Text(item.subject ?? item.text)
                    .font(.brand(14.5, item.unread ? .semibold : .regular, relativeTo: .subheadline))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if let preview = item.preview, !preview.isEmpty {
                    Text(preview)
                        .textRole(.small)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                if item.status != nil || item.extra != nil {
                    FlowLayout(spacing: 6) {
                        if let status = item.status { StatusBadge(status.text, tone: status.tone) }
                        if let extra = item.extra { StatusBadge(extra.text, tone: extra.tone) }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(.vertical, 14)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(item.unread ? "還沒回" : "")
    }
}

