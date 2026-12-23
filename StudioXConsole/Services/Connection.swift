import Foundation
import Network
import Observation

/// 現在連不連得上：看 iPhone 的網路狀態，也看真的送出去的請求有沒有回來（連著 Wi-Fi 但出不去的也算沒網路）
@Observable
final class Connection {
    static let shared = Connection()

    private(set) var online = true
    /// iPhone 自己說沒有網路（飛航模式、沒訊號）
    @ObservationIgnored private var pathDown = false
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let up = path.status == .satisfied
            Task { @MainActor in Connection.shared.path(up) }
        }
        monitor.start(queue: DispatchQueue(label: "tw.studiox.console.network"))
    }

    private func path(_ up: Bool) {
        pathDown = !up
        // 有網路了：先當作可以，真的送不出去再說
        set(up)
    }

    /// 有回應（不管成功還是網站說不行）＝連得上
    func reached() { set(true) }

    /// 送不出去
    func lost() { set(false) }

    private func set(_ value: Bool) {
        if online != value { online = value }
    }
}
