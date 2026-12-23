import Foundation

/// 只在測試分支：照啟動參數和 /tmp/studiox-net.txt 做事（不用點畫面，拍改前改後的截圖用）
///   -tdRefreshOff YES   斷網之後下拉重新整理一次
///   -tdSay "a|b|c"      斷網之後打開 Xena、一句一句送出
enum TestDrive {
    static func run(_ model: AppModel) {
        let d = UserDefaults.standard
        if DemoServer.screenshots { AppSettings.shared.cloudAIConsent = true }
        Task {
            while true {
                if NetSwitch.mode == "off" { Connection.shared.lost() } else { Connection.shared.reached() }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        let says = d.string(forKey: "tdSay").map { $0.split(separator: "|").map(String.init) } ?? []
        guard d.bool(forKey: "tdRefreshOff") || !says.isEmpty else { return }
        Task {
            while NetSwitch.mode != "off" { try? await Task.sleep(for: .milliseconds(300)) }
            try? await Task.sleep(for: .milliseconds(900))
            if d.bool(forKey: "tdRefreshOff") { await model.refreshAll() }
            guard !says.isEmpty else { return }
            model.showXena = true
            try? await Task.sleep(for: .seconds(1.5))
            for say in says {
                model.xena.send(say)
                try? await Task.sleep(for: .seconds(1.6))
            }
        }
    }
}
