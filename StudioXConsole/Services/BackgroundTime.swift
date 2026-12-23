import UIKit

/// 離開 App 後跟 iOS 要一點時間（約半分鐘）把手上的事送完、聽完。時間到了 iOS 會把 App 暫停，連線就斷了
final class BackgroundTime {
    private var id: UIBackgroundTaskIdentifier = .invalid
    private var watch: Task<Void, Never>?

    func begin(onExpire: @escaping () -> Void) {
        guard id == .invalid else { return }
        id = UIApplication.shared.beginBackgroundTask(withName: "xena") { [weak self] in
            MainActor.assumeIsolated {
                onExpire()
                self?.end()
            }
        }
        // 不等到最後一刻：剩幾秒就先還給 iOS。拖過頭（手機很忙的時候）整個 App 會被收掉
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.id != .invalid else { return }
                if UIApplication.shared.applicationState == .background, UIApplication.shared.backgroundTimeRemaining < 6 {
                    onExpire()
                    self.end()
                    return
                }
            }
        }
    }

    func end() {
        watch?.cancel()
        watch = nil
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
