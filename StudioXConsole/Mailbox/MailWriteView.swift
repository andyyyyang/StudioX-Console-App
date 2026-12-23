import SwiftUI

/// 要寫的一封：從哪個網站寄（空的＝還沒選）、內容、轉寄時原信有哪些附件
struct MailWriteRequest: Identifiable {
    let id = UUID()
    var site: String
    var content: MailDraftContent
    var originalFiles: [String] = []
}

/// 寫信、回覆、全部回覆、轉寄：收件人、副本、密件、主旨、內文、附件。
/// 關掉時寫了東西就問要不要存草稿；寄不出去的信網站會留在草稿。原信由網站引用在下面，這裡不放。
struct MailWriteView: View {
    let request: MailWriteRequest

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ComposeEmailView.siteKey) private var lastSite = ""
    @State private var site: String
    @State private var content: MailDraftContent
    @State private var files: [MailAttachment] = []
    @State private var signature: [String] = []
    @State private var showCopies: Bool
    @State private var attaching = false
    @State private var closing = false
    @State private var working = false
    @State private var drafting = false
    @State private var proposal: Proposal?
    /// 還沒變成收件人的字（打到一半）
    @State private var typing: [RecipientKind: String] = [:]
    @FocusState private var focus: Focus?

    enum Focus: Hashable { case people(RecipientKind), subject, body }

    init(request: MailWriteRequest) {
        self.request = request
        _site = State(initialValue: request.site)
        _content = State(initialValue: request.content)
        _showCopies = State(initialValue: !request.content.cc.isEmpty || !request.content.bcc.isEmpty)
    }

    private var sites: [SiteSummary] { model.sites.filter(\.hasMailbox) }
    private var hasText: Bool { !content.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var people: Int { content.to.count + content.cc.count + content.bcc.count }
    private var pending: Bool { typing.values.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    private var valid: Bool {
        (!content.to.isEmpty || !(typing[.to] ?? "").isEmpty) && !working && !drafting
            && (content.mode == .forward || hasText || !files.isEmpty || !content.stored.isEmpty)
            && !content.subject.trimmingCharacters(in: .whitespaces).isEmpty
    }
    private var dirty: Bool {
        hasText && content.body != request.content.body || !files.isEmpty || content.to != request.content.to || content.cc != request.content.cc
            || content.bcc != request.content.bcc || content.subject != request.content.subject || content.stored.count != request.content.stored.count || pending
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if content.mode == .new, sites.count > 1 { sitePicker }
                    RecipientField(kind: .to, list: $content.to, text: text(.to), focus: $focus) {
                        if !showCopies {
                            Button("副本") {
                                withAnimation(Motion.ease) { showCopies = true }
                                focus = .people(.cc)
                            }
                            .font(.brand(14, .medium, relativeTo: .subheadline))
                            .foregroundStyle(Theme.muted)
                        }
                    }
                    Rule()
                    if showCopies {
                        RecipientField(kind: .cc, list: $content.cc, text: text(.cc), focus: $focus) { EmptyView() }
                        Rule()
                        RecipientField(kind: .bcc, list: $content.bcc, text: text(.bcc), focus: $focus) { EmptyView() }
                        Rule()
                    }
                    TextField("主旨", text: $content.subject, axis: .vertical)
                        .focused($focus, equals: .subject)
                        .font(.brand(16, .semibold, relativeTo: .body))
                        .foregroundStyle(Theme.ink)
                        .padding(.vertical, 13)
                    Rule()
                    TextField(content.mode == .forward ? "想說的話（可以不寫）" : "內文", text: $content.body, axis: .vertical)
                        .focused($focus, equals: .body)
                        .lineLimit(8...)
                        .textRole(.body)
                        .foregroundStyle(Theme.ink)
                        .padding(.vertical, 16)
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { Theme.sheet.ignoresSafeArea() }
            .navigationTitle(content.mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { if dirty { closing = true } else { dismiss() } }
                        .confirmationDialog("這封還沒寄", isPresented: $closing, titleVisibility: .visible) {
                            Button("存成草稿") { saveDraft() }
                            Button("不要了", role: .destructive) { throwAway() }
                            Button("繼續寫", role: .cancel) {}
                        }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button { attaching = true } label: { Image(systemName: "paperclip") }
                        .accessibilityLabel("附檔案，或請 Xena 幫忙寫")
                    Button { send() } label: {
                        if working { ProgressView() } else { Text("寄出").fontWeight(.semibold) }
                    }
                    .disabled(!valid)
                }
            }
            .modifier(MailAttachMenu(isPresented: $attaching, files: $files, hasDraft: hasText, xena: xena))
            .confirmSheet($proposal, siteName: { model.site($0)?.name ?? $0 }) { _ in sent() }
        }
        .interactiveDismissDisabled(dirty || working)
        .task {
            if site.isEmpty {
                let usable = Set(sites.map(\.id))
                site = usable.contains(lastSite) ? lastSite : sites.first?.id ?? ""
            }
            focus = content.to.isEmpty ? .people(.to) : .body
        }
        .task(id: site) { signature = site.isEmpty ? [] : (try? await model.api.emailSignature(site: site)) ?? [] }
    }

    private func text(_ kind: RecipientKind) -> Binding<String> {
        Binding(get: { typing[kind] ?? "" }, set: { typing[kind] = $0 })
    }

    @ViewBuilder
    private var sitePicker: some View {
        HStack {
            Text("從").textRole(.small).foregroundStyle(Theme.muted)
            Picker("從哪個網站寄", selection: $site) {
                ForEach(sites) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.menu)
            .tint(Theme.ink)
            .labelsHidden()
            Spacer()
        }
        .padding(.vertical, 6)
        Rule()
    }

    /// 內文下面：Xena 正在寫、附件、原信的附件、簽名、會引用原信
    @ViewBuilder
    private var footer: some View {
        VStack(alignment: .leading, spacing: 14) {
            if drafting {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Xena 在寫…").textRole(.small).foregroundStyle(Theme.muted)
                }
            }
            if !signature.isEmpty { SignatureLines(lines: signature) }
            MailAttachTray(files: $files)
            ForEach(content.stored) { file in
                HStack(spacing: 8) {
                    Image(systemName: "paperclip").foregroundStyle(Theme.muted)
                    Text(file.name).textRole(.small).foregroundStyle(Theme.ink).lineLimit(1)
                    Spacer(minLength: 8)
                    Button { withAnimation(Motion.fast) { content.stored.removeAll { $0.id == file.id } } } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 32, height: 32) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.muted)
                        .accessibilityLabel("拿掉 \(file.name)")
                }
            }
            if content.mode == .forward, !request.originalFiles.isEmpty {
                Toggle(isOn: $content.includeOriginal) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("附上原信的附件").textRole(.small).foregroundStyle(Theme.ink)
                        Text(request.originalFiles.joined(separator: "、")).textRole(.xs).foregroundStyle(Theme.muted).lineLimit(2)
                    }
                }
                .tint(Theme.primary)
            }
            if content.mode != .new {
                Label(content.mode == .forward ? "下面會附上原信" : "下面會引用這封信", systemImage: "text.quote")
                    .font(.brand(13, .regular, relativeTo: .footnote))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    // MARK: 動作

    /// 打到一半的先收成收件人；不是信箱的就停下來說哪一個
    private func settle() -> Bool {
        for kind in RecipientKind.allCases {
            let raw = (typing[kind] ?? "").trimmingCharacters(in: .whitespaces)
            if raw.isEmpty { continue }
            let (ok, bad) = MailRecipients.parse(raw)
            if let bad = bad.first {
                model.show("「\(bad)」不是信箱", tone: .warning)
                focus = .people(kind)
                return false
            }
            switch kind {
            case .to: content.to = MailRecipients.merge(content.to, ok)
            case .cc: content.cc = MailRecipients.merge(content.cc, ok)
            case .bcc: content.bcc = MailRecipients.merge(content.bcc, ok)
            }
            typing[kind] = ""
        }
        return true
    }

    private func send() {
        guard !working, settle(), !content.to.isEmpty else { return }
        working = true
        focus = nil
        Task {
            defer { working = false }
            do {
                switch try await model.api.sendMail(site: site, content, files: files) {
                case .needsConfirmation(let p): proposal = p
                case .done: sent()
                }
            } catch {
                model.show(error.localizedDescription, tone: .danger)
            }
        }
    }

    private func sent() {
        lastSite = site
        model.show(people > 1 ? "寄給 \(people) 個人了" : "已寄出")
        dismiss()
    }

    private func saveDraft() {
        guard settle() else { return }
        working = true
        Task {
            defer { working = false }
            do {
                _ = try await model.api.saveMailDraft(site: site, content, files: files)
                model.show("存在草稿")
                dismiss()
            } catch {
                model.show(error.localizedDescription, tone: .danger)
            }
        }
    }

    private func throwAway() {
        if let id = content.draftID { Task { [api = model.api, site] in try? await api.discardMailDraft(site: site, id: id) } }
        dismiss()
    }

    /// Xena 照內文的重點寫成一封信、或潤飾；放回內文，不會自己寄
    private func xena(polish: Bool) {
        guard !drafting, !site.isEmpty else { return }
        guard hasText else {
            model.show("先在內文寫幾個重點，Xena 照著寫", tone: .warning)
            focus = .body
            return
        }
        let input = content.body
        drafting = true
        Task {
            defer { drafting = false }
            do {
                let written = try await model.api.replyDraft(site: site, id: "", polish: polish, text: input, kind: "compose", to: (name: "", subject: content.subject))
                withAnimation(Motion.ease) { content.body = content.body == input ? written : content.body + "\n\n" + written }
            } catch {
                model.show(error.localizedDescription, tone: .danger)
            }
        }
    }
}

/// 收件人的一列：打完一個（空白、逗號、換行）就變成小方塊，點方塊拿掉；貼上一串也拆得開
struct RecipientField<Trailing: View>: View {
    let kind: RecipientKind
    @Binding var list: [String]
    @Binding var text: String
    var focus: FocusState<MailWriteView.Focus?>.Binding
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(kind.label)
                .textRole(.small)
                .foregroundStyle(Theme.muted)
                .frame(minWidth: 44, minHeight: 32, alignment: .leading)
            FlowLayout(spacing: 6) {
                ForEach(list, id: \.self) { address in
                    Button { withAnimation(Motion.fast) { list.removeAll { $0 == address } } } label: {
                        HStack(spacing: 5) {
                            Text(address).lineLimit(1).truncationMode(.middle)
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.muted)
                        }
                        .font(.brand(14, .medium, relativeTo: .subheadline))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(Theme.soft, in: .rect(cornerRadius: Metric.radiusSm))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("拿掉 \(address)")
                }
                TextField("", text: $text)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused(focus, equals: .people(kind))
                    .submitLabel(.next)
                    .onSubmit { take() }
                    .font(.brand(15, .regular, relativeTo: .body))
                    .foregroundStyle(Theme.ink)
                    // 已經有收件人、還沒打字：游標接在後面，不多佔一行
                    .frame(maxWidth: list.isEmpty || !text.isEmpty ? .infinity : 44)
                    .frame(height: 32)
                    .accessibilityLabel(kind.label)
            }
            trailing().frame(minHeight: 32)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .onTapGesture { focus.wrappedValue = .people(kind) }
        .onChange(of: text) { _, value in
            if let last = value.last, ",; \n，、；".contains(last), value.contains("@") { take() }
        }
        .onChange(of: focus.wrappedValue) { old, _ in
            if old == .people(kind) { take() }
        }
    }

    private func take() {
        let (ok, bad) = MailRecipients.parse(text)
        guard !ok.isEmpty else { return }
        withAnimation(Motion.fast) { list = MailRecipients.merge(list, ok) }
        text = bad.joined(separator: " ")
    }
}

enum RecipientKind: CaseIterable, Hashable {
    case to, cc, bcc
    var label: String {
        switch self {
        case .to: "收件人"
        case .cc: "副本"
        case .bcc: "密件"
        }
    }
}

enum MailRecipients {
    /// 「名字 <a@b.c>」、逗號、分號、空白隔開的都認得；認不得的留著給人改
    static func parse(_ raw: String) -> (ok: [String], bad: [String]) {
        var ok: [String] = []
        var bad: [String] = []
        for part in raw.components(separatedBy: CharacterSet(charactersIn: ",;，、；\n")) {
            let s = part.trimmingCharacters(in: .whitespaces)
            if s.isEmpty { continue }
            if let inside = MailAddress.address(s), s.contains("<") { if valid(inside) { ok.append(inside.lowercased()) } else { bad.append(s) }
                continue
            }
            for word in s.split(separator: " ").map(String.init) {
                if valid(word) { ok.append(word.lowercased()) } else { bad.append(word) }
            }
        }
        return (ok, bad)
    }

    static func valid(_ s: String) -> Bool {
        s.range(of: #"^[^\s@<>,;"]+@[^\s@<>,;"]+\.[^\s@<>,;".]{2,}$"#, options: .regularExpression) != nil
    }

    static func merge(_ a: [String], _ b: [String]) -> [String] {
        var out = a
        for x in b where !out.contains(x) { out.append(x) }
        return out
    }
}
