import SwiftUI

/// 打開的一封信：主旨、寄件人、可疑的地方、附件、內文、同一串的其他信；下面是回覆、全部回覆、轉寄。
struct MailReaderView: View {
    let site: String
    let mailID: String

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var mail: MailDetail?
    @State private var error: String?
    @State private var busy = false
    @State private var showReasons = false
    @State private var showPeople = false
    @State private var images = false
    @State private var bodyHeight: CGFloat = 120
    @State private var bodyReady = false
    @State private var writing: MailWriteRequest?
    @State private var proposal: Proposal?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let mail {
                    content(mail)
                    if mail.partial, let error { ErrorNote(message: error) { Task { await load() } } }
                } else if let error {
                    ErrorNote(message: error) { Task { await load() } }
                } else {
                    SkeletonRows(rows: 4)
                }
            }
            .frame(maxWidth: Metric.readable, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metric.gutter)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .brandPage()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if let mail { tools(mail) } }
        .safeAreaInset(edge: .bottom, spacing: 0) { if let mail, !mail.locked { replyBar(mail).disabled(mail.partial) } }
        .toolbar(.hidden, for: .tabBar)
        .sheet(item: $writing, onDismiss: { Task { await load() } }) { MailWriteView(request: $0) }
        .confirmSheet($proposal, siteName: { model.site($0)?.name ?? $0 }) { _ in Task { await load() } }
        // 第一個畫面就有東西：打開過的整封、不然是清單上的寄件人、主旨、開頭
        .onAppear {
            guard mail == nil else { return }
            mail = model.mailCache.mail(site, mailID) ?? model.mailCache.row(site, mailID).map(MailDetail.init(row:))
        }
        .task { await load() }
    }

    // MARK: 內容

    @ViewBuilder
    private func content(_ m: MailDetail) -> some View {
        Text(m.item.subject)
            .textRole(.h2)
            .foregroundStyle(Theme.ink)
            .textSelection(.enabled)
        people(m)
        if !m.reasons.isEmpty, m.item.risk != .ok { warning(m) }
        if !m.files.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(m.files) { AttachmentChip(file: $0, site: site) }
            }
            .disabled(m.filesLocked)
            .opacity(m.filesLocked ? 0.5 : 1)
        }
        letter(m)
        if !m.thread.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("同一串的其他信").textRole(.xs).foregroundStyle(Theme.muted)
                ForEach(m.thread) { other in
                    NavigationLink(value: Route.mail(site: site, id: other.mailID)) { MailListRow(item: other) }
                        .buttonStyle(.row)
                    Rule()
                }
            }
            .padding(.top, 8)
        }
    }

    private func people(_ m: MailDetail) -> some View {
        Button { withAnimation(Motion.ease) { showPeople.toggle() } } label: {
            HStack(alignment: .top, spacing: 12) {
                Avatar(name: m.item.kind == .received ? m.item.who : model.site(site)?.name ?? "我們", size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(m.item.kind == .received ? m.item.who : model.site(site)?.name ?? "我們")
                            .font(.brand(16, .semibold, relativeTo: .headline))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        if let at = m.item.at {
                            Text(showPeople ? "\(at.dayText) \(at.clockText)" : at.relativeText)
                                .textRole(.xs).foregroundStyle(Theme.muted).fixedSize()
                        }
                    }
                    // 寄件人的信箱一定看得到：釣魚信多半在這裡露餡
                    if m.item.kind == .received, m.item.who != m.item.address {
                        Text(m.item.address).textRole(.small).foregroundStyle(m.item.risk == .ok ? Theme.muted : Theme.ink).lineLimit(2)
                    }
                    if showPeople {
                        line("寄給", m.to)
                        line("副本", m.cc)
                        line("密件", m.bcc)
                    } else {
                        Text(m.partial ? " " : "寄給 \(m.to.first ?? "")\(m.to.count + m.cc.count + m.bcc.count > 1 ? " 等 \(m.to.count + m.cc.count + m.bcc.count) 人" : "")")
                            .textRole(.small).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(showPeople ? "收起收件人" : "看全部收件人")
    }

    @ViewBuilder
    private func line(_ label: String, _ list: [String]) -> some View {
        if !list.isEmpty {
            Text("\(label) \(list.joined(separator: "、"))").textRole(.small).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
        }
    }

    /// 為什麼可疑（先一條，其他點開）；隔離中的可以放回收件匣、封鎖
    private func warning(_ m: MailDetail) -> some View {
        let tone = m.locked ? Tone.danger : .warning
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: m.locked ? "shield.slash.fill" : "exclamationmark.triangle.fill").foregroundStyle(tone.foreground)
                VStack(alignment: .leading, spacing: 6) {
                    Text(m.reasons[0]).font(.brand(15, .semibold, relativeTo: .subheadline)).foregroundStyle(Theme.ink)
                    if showReasons {
                        ForEach(Array(m.reasons.dropFirst().enumerated()), id: \.offset) { _, r in
                            Text(r).textRole(.small).foregroundStyle(Theme.ink2)
                        }
                    } else if m.reasons.count > 1 {
                        Button("還有 \(m.reasons.count - 1) 個可疑的地方") { withAnimation(Motion.ease) { showReasons = true } }
                            .font(.brand(13.5, .medium, relativeTo: .footnote)).foregroundStyle(tone.foreground)
                    }
                    if m.locked { Text("信裡的連結和附件先鎖著，按了不會打開。").textRole(.small).foregroundStyle(Theme.ink2) }
                }
            }
            HStack(spacing: 8) {
                if m.locked {
                    Button("這封沒問題") { act("release", say: "放回收件匣了") }.buttonStyle(.brand(.ghost, size: .sm))
                    Button("封鎖寄件人") { act("block", say: "之後對方寄來的都進隔離區") }.buttonStyle(.brand(.ghost, size: .sm))
                } else {
                    Button("隔離") { act("quarantine", say: "移到隔離區了", leave: true) }.buttonStyle(.brand(.ghost, size: .sm))
                    Button("我認識對方") { act("trust", say: "之後對方寄來的不再標可疑") }.buttonStyle(.brand(.ghost, size: .sm))
                }
            }
            .disabled(busy)
            .padding(.leading, 28)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.background, in: .rect(cornerRadius: Metric.radiusLg))
    }

    @ViewBuilder
    private func letter(_ m: MailDetail) -> some View {
        if m.partial {
            // 全文在路上：先看得到開頭
            VStack(alignment: .leading, spacing: 14) {
                if let text = m.text { Text(text).textRole(.body).foregroundStyle(Theme.ink) }
                if error == nil { ProgressView().controlSize(.small).accessibilityLabel("載入全文") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let html = m.html {
            VStack(alignment: .leading, spacing: 10) {
                MailBodyView(html: html, locked: m.locked, images: images, height: $bodyHeight, ready: $bodyReady)
                    .frame(height: bodyHeight)
                    .opacity(bodyReady ? 1 : 0)
                    .clipShape(.rect(cornerRadius: Metric.radiusLg))
                    .overlay { RoundedRectangle(cornerRadius: Metric.radiusLg).strokeBorder(Theme.line, lineWidth: 1).opacity(bodyReady ? 1 : 0) }
                    // 排版還在畫：先放開頭的文字，不留空白
                    .overlay(alignment: .topLeading) {
                        if !bodyReady, !m.item.preview.isEmpty {
                            Text(MailText.preview(m.item.preview)).textRole(.body).foregroundStyle(Theme.ink).lineLimit(5)
                                .accessibilityHidden(true)
                        }
                    }
                if !images, !m.locked, MailBodyView.remoteImages(html) {
                    Button("顯示圖片") { images = true }
                        .buttonStyle(.brand(.ghost, size: .sm))
                        .accessibilityHint("寄件人可能會知道你打開了")
                }
            }
        } else if let text = m.text, !text.isEmpty {
            let parts = MailText(text)
            Text(m.locked ? AttributedString(parts.body) : bubbleText(parts.body, markdown: false))
                .textRole(.body)
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let quoted = parts.quoted {
                DisclosureGroup("引用的先前信件") {
                    Text(quoted).textRole(.small).foregroundStyle(Theme.muted).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                }
                .font(.brand(13.5, .medium, relativeTo: .footnote))
                .tint(Theme.muted)
            }
        } else {
            Text(m.expired ? "這封信太久了，內文已經拿不到" : "（沒有內容）").textRole(.body).foregroundStyle(Theme.muted)
        }
    }

    // MARK: 動作

    @ToolbarContentBuilder
    private func tools(_ m: MailDetail) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            switch m.item.folder {
            case .trash: Button("放回去", systemImage: "arrow.uturn.backward") { act("restore", say: "放回去了", leave: true) }
            case .archive: Button("放回收件匣", systemImage: "tray.and.arrow.down") { act("unarchive", say: "放回收件匣了", leave: true) }
            case .inbox: Button("封存", systemImage: "archivebox") { act("archive", say: "封存了", leave: true) }
            default: EmptyView()
            }
            if m.item.folder != .trash { Button("刪除", systemImage: "trash") { act("trash", say: "丟到垃圾桶了", leave: true) } }
            Menu("更多", systemImage: "ellipsis") {
                if m.item.folder != .trash, !m.locked {
                    Button(m.item.starred ? "拿掉星號" : "加星號", systemImage: m.item.starred ? "star.slash" : "star") { act(m.item.starred ? "unstar" : "star") }
                }
                if m.item.kind == .received {
                    Button("標成未讀", systemImage: "envelope.badge") { act("unread", leave: true) }
                    if m.item.risk == .ok, m.item.folder == .inbox {
                        Button("這是釣魚信，隔離", systemImage: "shield.slash") { act("quarantine", say: "移到隔離區了", leave: true) }
                    }
                    if m.sender == "blocked" {
                        Button("解除封鎖寄件人", systemImage: "person.badge.shield.checkmark") { act("unblock", say: "解除封鎖了") }
                    } else {
                        Button("封鎖寄件人", systemImage: "nosign") { act("block", say: "之後對方寄來的都進隔離區") }
                    }
                    if m.sender == "trusted" { Button("不再信任寄件人", systemImage: "person.badge.minus") { act("untrust", say: "之後照一般規則檢查") } }
                    if !m.locked, m.item.note != "已轉客服" {
                        Button("轉成客服對話", systemImage: "bubble.left.and.bubble.right") { adopt() }
                    }
                }
            }
        }
    }

    /// 有副本的信，主要的按鈕是全部回覆（少寄給人比多寄更常出錯）
    private func replyBar(_ m: MailDetail) -> some View {
        HStack(spacing: 8) {
            if m.hasReplyAll {
                Button("全部回覆") { write(.replyAll, m) }.buttonStyle(.brand(.accent, size: .md, fullWidth: true))
                Button("只回寄件人") { write(.reply, m) }.buttonStyle(.brand(.ghost, size: .md, fullWidth: true))
            } else {
                Button("回覆") { write(.reply, m) }.buttonStyle(.brand(.accent, size: .md, fullWidth: true))
            }
            Button("轉寄") { write(.forward, m) }.buttonStyle(.brand(.ghost, size: .md, fullWidth: true))
        }
        .frame(maxWidth: Metric.readable)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Metric.gutter)
        .padding(.vertical, 10)
        .background(Theme.page)
        .overlay(alignment: .top) { Rule() }
    }

    private func write(_ mode: MailMode, _ m: MailDetail) {
        var c = MailDraftContent()
        c.mode = mode
        c.sourceID = mailID
        switch mode {
        case .reply: c.to = m.replyTo
        case .replyAll: (c.to, c.cc) = (m.replyAllTo, m.replyAllCc)
        default: break
        }
        let subject = m.item.subject == "（無主旨）" ? "" : m.item.subject
        let prefix = mode == .forward ? "Fwd: " : "Re: "
        let has = subject.range(of: mode == .forward ? #"^(fwd?|轉寄)\s*[:：]"# : #"^(re|回覆)\s*[:：]"#, options: [.regularExpression, .caseInsensitive]) != nil
        c.subject = has ? subject : prefix + subject
        writing = MailWriteRequest(site: site, content: c, originalFiles: mode == .forward ? m.files.map(\.name) : [])
    }

    private func load() async {
        error = nil
        model.mailCache.markOpened(site, mailID)
        do {
            let m = try await model.api.mail(site: site, id: mailID)
            model.mailCache.remember(m)
            if m != mail { mail = m }
            if DemoServer.screenshots, writing == nil, let mode = UserDefaults.standard.string(forKey: "demoReply").flatMap(MailMode.init), !Self.demoOpened {
                Self.demoOpened = true
                write(mode, m)
            }
        } catch {
            if mail?.partial ?? true { self.error = error.localizedDescription }
        }
    }

    private static var demoOpened = false

    /// leave：信離開這個資料夾了，回清單
    private func act(_ action: String, say: String? = nil, leave: Bool = false) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                switch try await model.api.mailAction(site: site, action, ids: [mailID]) {
                case .needsConfirmation(let p): proposal = p
                case .done:
                    model.mailCache.forget(site, mailID)
                    if let say { model.show(say) }
                    if leave { dismiss() } else { await load() }
                }
            } catch {
                model.show(error.localizedDescription, tone: .danger)
            }
        }
    }

    private func adopt() {
        busy = true
        Task {
            defer { busy = false }
            do {
                switch try await model.api.adoptMail(site: site, id: mailID) {
                case .needsConfirmation(let p): proposal = p
                case .done(let r):
                    model.show("轉成客服對話了")
                    if let id = r["threadId"]?.string ?? r["row"]?["threadId"]?.string { model.open(.thread(site: site, id: id)) } else { dismiss() }
                }
            } catch {
                model.show(error.localizedDescription, tone: .danger)
            }
        }
    }
}
