import SwiftUI

/// 營運報表的「叫號與領券」：號碼牌、叫到、過號、平均等候、打開叫號頁、領券，和每一天的數字。
/// 看得到營運報表的人都有這一段（ops_report section=queue）；門市人員的營運報表只有這一段（queue_report）——
/// 給誰什麼由網站決定，兩邊的欄位一樣，沒有訂單、金額和客人的資料。
struct QueueCallsSection: View {
    let report: JSONValue
    /// 今天、最近 7 天、10/1 – 10/15
    let phrase: String
    @State private var showsAll = false

    /// 一開始列幾天
    private static let firstDays = 7

    private struct Day: Identifiable {
        let id: String
        let title: String
        let counts: [Int]
    }

    var body: some View {
        let calls = report["calls"] ?? .null
        let gift = report["gift"] ?? .null
        let claimed = gift["claimed"]?.int ?? 0
        let days = days
        VStack(alignment: .leading, spacing: 20) {
            SectionHead("叫號與領券・\(phrase)", role: .h3)
            StatGrid {
                Stat(value: report["tickets"]?.double ?? 0, label: "號碼牌")
                Stat(value: Double(claimed), label: "領券", note: claimed > 0 ? "新會員 \(gift["newMembers"]?.int ?? 0) 位・用掉 \(gift["used"]?.int ?? 0) 張" : nil)
                Stat(value: calls["called"]?.double ?? 0, label: "叫到")
                Stat(value: report["scanned"]?.double ?? 0, label: "打開叫號頁")
                Stat(value: calls["missed"]?.double ?? 0, label: "過號")
                Stat(value: calls["avgWaitSeconds"]?.double ?? 0, label: "平均等候", format: { _ in Self.minutes(calls["avgWaitSeconds"]?.double) })
            }
            // 只有一天的話上面就是那一天
            if days.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    row("每一天", ["號碼牌", "叫到", "看叫號頁", "領券"], head: true)
                    RuledList {
                        ForEach(showsAll ? days : Array(days.prefix(Self.firstDays))) { day in
                            row(day.title, day.counts.map { $0.formatted() }, head: false)
                                .padding(.vertical, 12)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(day.title)，號碼牌 \(day.counts[0])，叫到 \(day.counts[1])，看叫號頁 \(day.counts[2])，領券 \(day.counts[3])")
                        }
                    }
                    if days.count > Self.firstDays {
                        Button(showsAll ? "收起來" : "看 \(days.count) 天") {
                            withAnimation(Motion.ease) { showsAll.toggle() }
                        }
                        .buttonStyle(.brand(.ghost, size: .sm))
                        .padding(.top, 8)
                    }
                }
            }
        }
    }

    /// 日期＋四個數字（標題列與每一天同樣的寬度，直的對得齊）
    private func row(_ title: String, _ values: [String], head: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .textRole(head ? .xs : .small)
                .foregroundStyle(head ? Theme.muted : Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(values.indices, id: \.self) { i in
                Group {
                    if head {
                        Text(values[i])
                            .textRole(.xs)
                            .foregroundStyle(Theme.muted)
                    } else {
                        Text(values[i])
                            .font(.brand(14, i == values.count - 1 ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(Theme.ink)
                    }
                }
                .frame(width: 56, alignment: .trailing)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var days: [Day] {
        (report["daily"]?.array ?? []).compactMap { d in
            guard let date = d["date"]?.string else { return nil }
            return Day(id: date, title: Self.title(date), counts: ["tickets", "called", "scanned", "claimed"].map { d[$0]?.int ?? 0 })
        }
    }

    /// 2026-12-29 → 12/29 週二
    private static func title(_ ymd: String) -> String {
        let p = ymd.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return ymd }
        let cal = Calendar.taipei
        let short = "\(p[1])/\(p[2])"
        guard let date = cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return short }
        return "\(short) 週" + ["日", "一", "二", "三", "四", "五", "六"][cal.component(.weekday, from: date) - 1]
    }

    private static func minutes(_ seconds: Double?) -> String {
        guard let seconds else { return "—" }
        return seconds < 60 ? "不到 1 分" : "\(Int((seconds / 60).rounded())) 分"
    }
}
