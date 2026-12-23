import UIKit

/// 離開 App 後跟 iOS 要一點時間（約半分鐘）把手上的事送完、聽完。時間到了 iOS 會把 App 暫停，連線就斷了
final class BackgroundTime {
    private var id: UIBackgroundTaskIdentifier = .invalid

    func begin(onExpire: @escaping () -> Void) {
        guard id == .invalid else { return }
        id = UIApplication.shared.beginBackgroundTask(withName: "xena") { [weak self] in
            MainActor.assumeIsolated {
                onExpire()
                self?.end()
            }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
