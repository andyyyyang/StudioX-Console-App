import SwiftUI

/// 黑貓宅配（經統一金流）的兩張表單：產託運單、叫黑貓收件。
/// 這裡只收參數；按「下一步」後由訂單頁跟網站要確認內容（網站的 tcat_waybill／tcat_call_pickup），
/// 確認執行了才真的建單、叫車 —— 兩個都會讓黑貓真的來收件。
enum TcatGoods: Int, CaseIterable, Identifiable {
    case chilled = 3, frozen = 2, room = 1
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .chilled: "冷藏"
        case .frozen: "冷凍"
        case .room: "常溫"
        }
    }
}

private enum TcatDates {
    static let taipei = TimeZone(identifier: "Asia/Taipei")!

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = taipei
        return c
    }

    /// 從 date 的隔天起第一個不是週日的日子
    static func nextShipDay(after date: Date) -> Date {
        var d = calendar.date(byAdding: .day, value: 1, to: date) ?? date
        while calendar.component(.weekday, from: d) == 1 {
            d = calendar.date(byAdding: .day, value: 1, to: d) ?? d
        }
        return d
    }

    static func ymd(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = taipei
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return f.string(from: date)
    }

    static func isSunday(_ date: Date) -> Bool { calendar.component(.weekday, from: date) == 1 }
}

struct TcatWaybillSheet: View {
    /// 收好的參數（交給訂單頁跟網站要確認內容）
    let onNext: ([String: JSONValue]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var goods: TcatGoods = .chilled
    @State private var spec = 1
    @State private var shipDate = TcatDates.nextShipDay(after: .now)
    @State private var deliveryDate = TcatDates.nextShipDay(after: TcatDates.nextShipDay(after: .now))

    private var problem: String? {
        let today = TcatDates.ymd(.now)
        if TcatDates.ymd(shipDate) <= today { return "出貨日要晚於今天" }
        if TcatDates.isSunday(shipDate) { return "出貨日不能是週日" }
        if TcatDates.ymd(deliveryDate) <= TcatDates.ymd(shipDate) { return "希望配達日要晚於出貨日" }
        if TcatDates.isSunday(deliveryDate) { return "希望配達日不能是週日" }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("溫層", selection: $goods) {
                        ForEach(TcatGoods.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("箱子尺寸", selection: $spec) {
                        Text("60 公分").tag(1)
                        Text("90 公分").tag(2)
                        Text("120 公分").tag(3)
                        if goods == .room { Text("150 公分").tag(4) }
                    }
                } footer: {
                    Text("冷藏、冷凍最大 120 公分。")
                }
                Section {
                    DatePicker("出貨日", selection: $shipDate, displayedComponents: .date)
                    DatePicker("希望配達", selection: $deliveryDate, displayedComponents: .date)
                } footer: {
                    Text(problem ?? "產生託運單後，黑貓會依出貨日來收件。託運單上有黑貓單號，貨態會自動回來。")
                        .foregroundStyle(problem == nil ? Theme.muted : Theme.dangerFG)
                }
            }
            .navigationTitle("產生黑貓託運單")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("下一步") {
                        onNext([
                            "goodsType": .number(Double(goods.rawValue)),
                            "spec": .number(Double(goods == .room ? spec : min(spec, 3))),
                            "shipDate": .string(TcatDates.ymd(shipDate)),
                            "deliveryDate": .string(TcatDates.ymd(deliveryDate)),
                        ])
                        dismiss()
                    }
                    .disabled(problem != nil)
                }
            }
            .onChange(of: shipDate) { _, new in
                if TcatDates.ymd(deliveryDate) <= TcatDates.ymd(new) { deliveryDate = TcatDates.nextShipDay(after: new) }
            }
            .onChange(of: goods) { _, new in
                if new != .room && spec == 4 { spec = 3 }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct TcatCallSheet: View {
    let onNext: ([String: JSONValue]) -> Void

    @Environment(\.dismiss) private var dismiss
    // 聯絡資料記在這台裝置上，下次不用重打
    @AppStorage("tcat.call.name") private var name = ""
    @AppStorage("tcat.call.mobile") private var mobile = ""
    @AppStorage("tcat.call.area") private var area = ""
    @AppStorage("tcat.call.tel") private var tel = ""
    @AppStorage("tcat.call.address") private var address = ""
    @State private var goods: TcatGoods = .chilled
    @State private var quantity = 1
    @State private var callFirst = false

    private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool {
        !trimmed(name).isEmpty && !trimmed(address).isEmpty && (!trimmed(mobile).isEmpty || (!trimmed(tel).isEmpty && !trimmed(area).isEmpty))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("聯絡人") {
                    TextField("姓名", text: $name)
                    TextField("手機（09 開頭）", text: $mobile).keyboardType(.phonePad)
                    HStack {
                        TextField("區碼", text: $area).keyboardType(.phonePad).frame(width: 64)
                        TextField("市話", text: $tel).keyboardType(.phonePad)
                    }
                    TextField("來收件的地址", text: $address, axis: .vertical)
                }
                Section {
                    Picker("溫層", selection: $goods) {
                        ForEach(TcatGoods.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Stepper("件數：\(quantity)", value: $quantity, in: 1...99)
                    Toggle("來之前先打電話", isOn: $callFirst)
                } footer: {
                    Text("15:00 前預約，黑貓兩天內（通常 15–18 點）來收。一次只能叫一種溫層；已經跟黑貓約好固定收件的話不用叫。")
                }
            }
            .navigationTitle("叫黑貓收件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("下一步") {
                        var args: [String: JSONValue] = [
                            "contactName": .string(trimmed(name)),
                            "contactAddress": .string(trimmed(address)),
                            "goodsType": .number(Double(goods.rawValue)),
                            "quantity": .number(Double(quantity)),
                            "isContact": .bool(callFirst),
                        ]
                        if !trimmed(mobile).isEmpty { args["contactMobile"] = .string(trimmed(mobile)) }
                        if !trimmed(tel).isEmpty {
                            args["contactTelAreaCode"] = .string(trimmed(area))
                            args["contactTel"] = .string(trimmed(tel))
                        }
                        onNext(args)
                        dismiss()
                    }
                    .disabled(!ready)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
