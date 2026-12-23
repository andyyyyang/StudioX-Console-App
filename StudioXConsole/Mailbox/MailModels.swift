import Foundation

// MARK: - 信箱（網站後台的 mail、mail_action、mail_send、mail_draft）
//
// 網站後台有 mail_send 的才有這一套：資料夾、搜尋、回覆、全部回覆、轉寄、草稿、隔離區（擋釣魚）。
// 和網頁後台的「信箱」同一份資料。還沒有的網站照舊走 MailboxView（MailMode.swift）。

enum MailFolder: String, CaseIterable, Hashable {
    case inbox, starred, sent, drafts, quarantine, archive, trash

    var title: String {
        switch self {
        case .inbox: "收件匣"
        case .starred: "星號"
        case .sent: "寄件備份"
        case .drafts: "草稿"
        case .quarantine: "隔離區"
        case .archive: "封存"
        case .trash: "垃圾桶"
        }
    }

    /// 空的時候說一句（隔離區說清楚這裡是什麼）
    var empty: String {
        switch self {
        case .inbox: "收件匣是空的"
        case .quarantine: "沒有被擋下的信"
        case .drafts: "沒有草稿"
        default: "這裡沒有信"
        }
    }
}

enum MailRisk: String, Hashable { case ok, caution, quarantine }

/// 清單的一列：收到的、寄出的、草稿
struct MailListItem: Identifiable, Hashable {
    enum Kind: String { case received = "in", sent = "out", draft }

    let site: String
    /// 網站的編號（m: 收到、s: 寄出、d: 草稿）
    let mailID: String
    var kind: Kind
    var folder: MailFolder
    /// 收到的＝寄件人；寄出、草稿＝收件人
    var who: String
    var address: String
    var subject: String
    var preview: String
    var at: Date?
    var unread: Bool
    var starred: Bool
    var attachments: Int
    var risk: MailRisk
    var reason: String?
    var note: String?

    var id: String { "\(site)|\(mailID)" }

    init(site: String, _ j: JSONValue) {
        self.site = site
        mailID = j["id"]?.string ?? ""
        kind = j["kind"]?.string.flatMap(Kind.init) ?? .received
        folder = j["box"]?.string.flatMap(MailFolder.init) ?? .inbox
        address = j["address"]?.string ?? ""
        who = j["who"]?.string ?? address
        subject = j["subject"]?.string ?? "（無主旨）"
        preview = j["preview"]?.string ?? ""
        at = j["at"]?.date
        unread = j["unread"]?.bool ?? false
        starred = j["starred"]?.bool ?? false
        attachments = j["attachments"]?.int ?? 0
        risk = j["risk"]?.string.flatMap(MailRisk.init) ?? .ok
        reason = j["reason"]?.string
        note = j["note"]?.string
    }
}

struct MailCounts: Equatable {
    var unread = 0
    var drafts = 0
    var quarantineNew = 0
    /// 網站能先讀信、不標成已讀
    var peek = false

    init() {}
    init(_ j: JSONValue?, peek: Bool = false) {
        self.peek = peek
        unread = j?["unread"]?.int ?? 0
        drafts = j?["drafts"]?.int ?? 0
        quarantineNew = j?["quarantineNew"]?.int ?? 0
    }

    static func + (a: MailCounts, b: MailCounts) -> MailCounts {
        var c = a
        c.unread += b.unread
        c.drafts += b.drafts
        c.quarantineNew += b.quarantineNew
        c.peek = a.peek || b.peek
        return c
    }
}

/// 打開的一封
struct MailDetail: Equatable {
    var item: MailListItem
    var to: [String]
    var cc: [String]
    var bcc: [String]
    var text: String?
    var html: String?
    var files: [MailFile]
    var filesLocked: Bool
    /// 可疑的地方（白話），第一條最重要
    var reasons: [String]
    /// 隔離中：連結、附件鎖著
    var locked: Bool
    var sender: String?
    var replyTo: [String]
    var replyAllTo: [String]
    var replyAllCc: [String]
    /// 同一串的其他信，舊到新
    var thread: [MailListItem]
    var expired: Bool
    /// 還只有清單上的那幾樣，全文在路上
    var partial = false

    /// 點下去先畫的：清單已經有的寄件人、主旨、開頭
    init(row: MailListItem) {
        item = row
        (to, cc, bcc, files, thread) = ([], [], [], [], [])
        text = row.preview.isEmpty ? nil : MailText.preview(row.preview)
        locked = row.risk == .quarantine && row.folder != .inbox
        filesLocked = locked
        reasons = row.reason.map { [$0] } ?? []
        (replyTo, replyAllTo, replyAllCc) = ([], [], [])
        expired = false
        partial = true
    }

    init(site: String, _ json: JSONValue) {
        let m = json["mail"] ?? .null
        let strings = { (v: JSONValue?) in (v?.array ?? []).compactMap(\.string) }
        item = MailListItem(site: site, m)
        to = strings(m["to"])
        cc = strings(m["cc"])
        bcc = strings(m["bcc"])
        text = m["text"]?.string
        html = m["html"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        locked = m["locked"]?.bool ?? false
        files = (m["files"]?.array ?? []).map {
            MailFile(name: $0["name"]?.string ?? "附件", url: nil, mime: $0["type"]?.string ?? "", size: $0["size"]?.int ?? 0, ref: $0["id"]?.string)
        }
        filesLocked = locked
        reasons = strings(m["reasons"])
        sender = m["sender"]?.string
        replyTo = strings(m["reply"]?["to"])
        replyAllTo = strings(m["reply"]?["allTo"])
        replyAllCc = strings(m["reply"]?["allCc"])
        thread = (m["thread"]?.array ?? []).map { MailListItem(site: site, $0) }
        expired = m["expired"]?.bool ?? false
    }

    /// 全部回覆會比回覆多寄給人
    var hasReplyAll: Bool { !replyAllCc.isEmpty || replyAllTo.count > replyTo.count }
}

enum MailMode: String {
    case new, reply, replyAll = "reply_all", forward

    var title: String {
        switch self {
        case .new: "寫信"
        case .reply: "回覆"
        case .replyAll: "全部回覆"
        case .forward: "轉寄"
        }
    }
}

/// 已經存在網站上的附件（打開草稿時帶回來的）
struct MailStoredFile: Identifiable, Hashable {
    var url: String
    var name: String
    var mime: String
    var size: Int
    var id: String { url }

    init?(_ j: JSONValue) {
        guard let url = j["url"]?.string else { return nil }
        self.url = url
        name = j["name"]?.string ?? "附件"
        mime = j["mime"]?.string ?? ""
        size = j["size"]?.int ?? 0
    }

    var json: JSONValue { ["url": .string(url), "name": .string(name), "mime": .string(mime), "size": .number(Double(size))] }
}

/// 正在寫的一封
struct MailDraftContent {
    var mode: MailMode = .new
    /// 回覆、轉寄的是哪一封
    var sourceID: String?
    var to: [String] = []
    var cc: [String] = []
    var bcc: [String] = []
    var subject = ""
    var body = ""
    var stored: [MailStoredFile] = []
    /// 轉寄時帶上原信的附件
    var includeOriginal = true
    var draftID: String?

    init() {}

    init?(_ json: JSONValue) {
        guard let d = json["draft"], let id = d["id"]?.string else { return nil }
        let strings = { (v: JSONValue?) in (v?.array ?? []).compactMap(\.string) }
        draftID = id
        mode = d["mode"]?.string.flatMap(MailMode.init) ?? .new
        sourceID = d["sourceId"]?.string
        to = strings(d["to"])
        cc = strings(d["cc"])
        bcc = strings(d["bcc"])
        subject = d["subject"]?.string ?? ""
        body = d["body"]?.string ?? ""
        stored = (d["attachments"]?.array ?? []).compactMap(MailStoredFile.init)
        includeOriginal = d["includeOriginal"]?.bool ?? true
    }

    func args(files: [MailAttachment]) -> [String: JSONValue] {
        var a: [String: JSONValue] = [
            "mode": .string(mode.rawValue),
            "to": .array(to.map { .string($0) }), "cc": .array(cc.map { .string($0) }), "bcc": .array(bcc.map { .string($0) }),
            "subject": .string(subject), "body": .string(body),
        ]
        if let sourceID { a["sourceId"] = .string(sourceID) }
        if let draftID { a["draftId"] = .string(draftID) }
        if mode == .forward { a["includeOriginal"] = .bool(includeOriginal) }
        let attachments = stored.map(\.json) + files.map(\.json)
        if !attachments.isEmpty { a["attachments"] = .array(attachments) }
        return a
    }
}

extension SiteSummary {
    /// 有完整的信箱（回覆、轉寄、隔離區）
    var hasMailbox: Bool { tools.contains("mail_send") }
}

extension ConsoleAPI {
    /// 一頁信（新的在前）；query 搜全部資料夾（隔離區、垃圾桶裡搜就只搜那裡）
    func mails(site: String, folder: MailFolder, query: String?, before: String?, limit: Int = 30) async throws -> (page: ListPage<MailListItem>, counts: MailCounts) {
        var args: [String: JSONValue] = ["entity": "mail", "status": .string(folder.rawValue), "limit": .number(Double(limit))]
        if let query, !query.isEmpty { args["query"] = .string(query) }
        if let before { args["before"] = .string(before) }
        let r = try await tool("list", site: site, args)
        return (ListPage(items: (r["items"]?.array ?? []).map { MailListItem(site: site, $0) }, r), MailCounts(r["counts"], peek: r["peek"]?.bool ?? false))
    }

    /// peek：先拿起來放著，不標成已讀（要網站支援）
    func mail(site: String, id: String, peek: Bool = false) async throws -> MailDetail {
        var args: [String: JSONValue] = ["entity": "mail", "id": .string(id)]
        if peek { args["peek"] = true }
        return MailDetail(site: site, try await tool("get", site: site, args))
    }

    func mailDraft(site: String, id: String) async throws -> MailDraftContent {
        guard let d = MailDraftContent(try await get(site: site, entity: "mail", id: id)) else { throw APIError.tool("這封草稿已經不在了") }
        return d
    }

    /// 整理：read、star、archive、trash…直接做；release、block…按鈕本身就是確認
    func mailAction(site: String, _ action: String, ids: [String]) async throws -> WriteOutcome {
        try await confirmOnTap(try await propose("mail_action", site: site, ["action": .string(action), "ids": .array(ids.map { .string($0) })]))
    }

    func sendMail(site: String, _ content: MailDraftContent, files: [MailAttachment]) async throws -> WriteOutcome {
        try await confirmOnTap(try await propose("mail_send", site: site, content.args(files: files)))
    }

    /// 存草稿（回草稿的編號）
    func saveMailDraft(site: String, _ content: MailDraftContent, files: [MailAttachment]) async throws -> String? {
        var args = content.args(files: files)
        args["action"] = "save"
        return try await tool("mail_draft", site: site, args)["id"]?.string
    }

    func discardMailDraft(site: String, id: String) async throws {
        _ = try await tool("mail_draft", site: site, ["action": "discard", "draftId": .string(id)])
    }

    /// 要當客服處理的信：轉成客服對話，回對話的編號
    func adoptMail(site: String, id: String) async throws -> WriteOutcome {
        try await confirmOnTap(try await proposeUpdate(site: site, entity: "mailbox", id: String(id.dropFirst(2)), fields: ["action": "adopt", "category": "other"]))
    }
}
