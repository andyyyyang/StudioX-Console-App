import Foundation

/// 只在測試分支：首頁主題的假網站（規則和真的網站一樣）。示範的店、主題、圖都是編的。
/// -demoThemes <json 路徑>；測試中途用 /tmp/home-theme-control.json 改變情況（offline、picked、dates）
nonisolated enum DemoHomeTheme {
    nonisolated(unsafe) private static var state: [String: JSONValue]?
    private static let path = UserDefaults.standard.string(forKey: "demoThemes")
    static let enabled = path != nil
    private static let control = "/tmp/home-theme-control.json"

    private static func read(_ path: String) -> JSONValue? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
    }

    private static func load() -> [String: JSONValue] {
        if state == nil, let path, case .object(let o)? = read(path) { state = o }
        return state ?? [:]
    }

    static func offline(_ request: URLRequest) -> Bool {
        guard enabled, let body = request.httpBody, let c = read(control) else { return false }
        let text = String(decoding: body, as: UTF8.self)
        guard text.contains("home_theme") else { return false }
        if c["offlineConfirm"]?.bool == true { return text.contains("confirmToken") }
        return c["offline"]?.bool == true
    }

    static var schema: String {
        let update = load()["readonly"]?.bool == true ? "false" : "true"
        return #"{"key":"home_theme","label":"首頁主題","singleton":true,"ops":{"get":true,"update":\#(update)},"fields":[]}"#
    }

    static func handle(_ name: String, _ args: JSONValue) -> JSONValue {
        var s = load()
        if let c = read(control), let picked = c["picked"] { s["theme"] = picked; state = s; try? FileManager.default.removeItem(atPath: control) }
        let today = s["today"]?.string ?? ""
        let themes = s["themes"]?.array ?? []
        func json(_ v: JSONValue) -> JSONValue { ["content": [["type": "text", "text": .string(String(decoding: (try? JSONEncoder().encode(v)) ?? Data(), as: UTF8.self))]]] }
        func fail(_ m: String) -> JSONValue { ["isError": true, "content": [["type": "text", "text": .string(m)]]] }
        if name == "get" {
            let picked = s["theme"]?.string ?? "auto"
            let now = themes.first { ($0["from"]?.string ?? "") <= today && ($0["to"]?.string ?? "") >= today }?["id"]?.string ?? "off"
            return json(["homeTheme": ["theme": .string(picked), "current": .string(picked == "auto" ? now : picked), "today": .string(today),
                                       "plain": s["plain"] ?? .null, "imageFocus": s["imageFocus"] ?? .null, "themes": .array(themes)]])
        }
        guard case .object(let fields)? = args["fields"] else { return fail("沒有欄位") }
        var next = themes, lines: [String] = []
        var title = "改首頁主題的日期？", notes = ""
        for (i, t) in themes.enumerated() {
            guard case .object(var o) = t, let id = o["id"]?.string, let name = o["name"]?.string else { continue }
            let old = o
            for (k, zh) in [("from", "第一天"), ("to", "最後一天")] {
                if let v = fields["\(id)_\(k)"] { lines.append("「\(name)」\(zh)：\(o[k]?.string ?? "") → \(v.string ?? "")"); o[k] = v }
            }
            guard old != o, let from = o["from"]?.string, let to = o["to"]?.string else { continue }
            if to < from { return fail("「\(name)」的結束日比開始日還早，請改一下。") }
            for other in themes where other["id"]?.string != id && (other["from"]?.string ?? "") <= to && (other["to"]?.string ?? "") >= from {
                return fail("「\(name)」和「\(other["name"]?.string ?? "")」重疊了，一天只能掛一個，請錯開。")
            }
            if to >= today { o["nextYear"] = .null }
            next[i] = .object(o)
        }
        if let theme = fields["theme"]?.string {
            let nameOf = { (id: String) in themes.first { $0["id"]?.string == id }?["name"]?.string ?? s["plain"]?["name"]?.string ?? id }
            let label = { (id: String) in id == "auto" ? "照日期自動換" : "一直掛著「\(nameOf(id))」" }
            if theme == s["theme"]?.string { return fail("沒有任何欄位需要變更（新值和現況相同）") }
            lines.append("首頁：\(label(s["theme"]?.string ?? "auto")) → \(label(theme))")
            title = theme == "auto" ? "首頁改回照日期自動換？" : "現在就把首頁換成「\(nameOf(theme))」？"
            if theme != "auto" { notes = "\n\n客人打開首頁就會看到，一分鐘內換上。日期到了也不會自己換，直到你改回自動。" }
        }
        if args["confirmToken"] == nil {
            return json(["needsConfirmation": true, "title": .string(title), "detail": .string("首頁主題\n\n" + lines.joined(separator: "\n") + notes), "danger": false, "confirmToken": "demo"])
        }
        s["themes"] = .array(next)
        if let theme = fields["theme"] { s["theme"] = theme }
        state = s
        return json(["ok": true])
    }
}
