import UIKit

/// 只在測試分支：讀 /tmp/sx-cmd.txt 的指令做事，每 0.3 秒把狀態寫到 /tmp/sx-state.json
nonisolated enum TestDrive {
    static let fake = ProcessInfo.processInfo.arguments.contains("-fakeConsole")

    static var off: Bool { (try? String(contentsOfFile: "/tmp/sx-net.txt", encoding: .utf8)) == "off" }

    @MainActor static func run(_ model: AppModel) {
        if UserDefaults.standard.bool(forKey: "tdRefreshOff") {
            Task {
                while !off { try? await Task.sleep(for: .milliseconds(300)) }
                await model.refreshAll()
            }
        }
        guard fake else { return }
        AppSettings.shared.cloudAIConsent = true
        var last = (try? String(contentsOfFile: "/tmp/sx-cmd.txt", encoding: .utf8)) ?? ""
        Task {
            while true {
                let cmd = (try? String(contentsOfFile: "/tmp/sx-cmd.txt", encoding: .utf8)) ?? ""
                if cmd != last {
                    last = cmd
                    let part = cmd.split(separator: "\t").map(String.init)
                    if part.count > 1 {
                        let arg = part.count > 2 ? part[2] : ""
                        switch part[1] {
                        case "open": model.showXena = true
                        case "ask": model.askXena(arg)
                        case "stop": model.xena.stop()
                        case "voice": model.showVoice = true
                        case "say": model.conversation.testSay(arg)
                        case "confirm":
                            for item in model.xena.items { if case .confirm(let c) = item, c.status == .pending { model.xena.decide(c.id, approve: true) } }
                        default: break
                        }
                    }
                }
                write(model)
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    @MainActor private static func write(_ model: AppModel) {
        let x = model.xena
        let items: [[String: String]] = x.items.map {
            switch $0 {
            case .user(_, let t): ["k": "user", "t": t]
            case .assistant(_, let t): ["k": "assistant", "t": t]
            case .notice(_, let t): ["k": "notice", "t": t]
            case .tool(let t): ["k": "tool", "t": t.status.rawValue]
            case .confirm(let c): ["k": "confirm", "t": c.status.rawValue, "r": c.result ?? ""]
            default: ["k": "other", "t": ""]
            }
        }
        let state: [String: Any] = ["at": Date.now.timeIntervalSince1970, "pid": Int(getpid()), "busy": x.isBusy, "phase": "\(x.phase)", "items": items, "voice": "\(model.conversation.state)", "lines": model.conversation.testLines, "reply": model.conversation.reply, "app": UIApplication.shared.applicationState.rawValue, "deciding": x.deciding.count]
        if let d = try? JSONSerialization.data(withJSONObject: state) { try? d.write(to: URL(fileURLWithPath: "/tmp/sx-state.json"), options: .atomic) }
    }
}
