import Foundation
import Observation

/// 對話裡的一項（和網頁版 lib/copilot/engine.ts 的 ViewItem 相同）
enum ChatItem: Identifiable, Equatable {
    case user(id: String, text: String)
    case assistant(id: String, text: String)
    case notice(id: String, text: String)
    case tool(ToolRecord)
    case confirm(ConfirmCard)
    case cards(CardsItem)
    case ask(AskItem)

    var id: String {
        switch self {
        case .user(let id, _), .assistant(let id, _), .notice(let id, _): id
        case .tool(let t): t.id
        case .confirm(let c): c.id
        case .cards(let c): c.id
        case .ask(let a): a.id
        }
    }
}

/// 和 Xena 的對話（console 的 /api/copilot，和網頁版的 Xena 是同一個、同一份對話紀錄）：
/// 送出一句話、把串流事件接成畫面、處理確認卡片。打開 App 時接著最近的一串。
@Observable
final class XenaSession {
    enum Phase: Equatable {
        case idle
        /// 查資料、呼叫工具
        case thinking
        /// 回答中
        case speaking
        /// 有確認卡片等你按
        case waitingForYou
    }

    static let starters = ["今天有什麼要我注意的？", "有誰在等我回覆？", "昨天賣了多少？", "這週流量怎麼樣？"]

    private(set) var items: [ChatItem] = []
    private(set) var phase: Phase = .idle
    private(set) var threadID: String?
    private(set) var threadTitle: String?
    /// 不能用的原因（方案、設定）
    private(set) var problem: String?
    private(set) var threads: [ThreadSummaryDTO] = []
    /// 每次畫面有變加一：捲到最下面
    private(set) var revision = 0
    /// 回答完、事情做完時加一：水滴彈一下
    private(set) var pulse = 0
    private(set) var deciding: Set<String> = []
    private(set) var loaded = false

    /// 她還在回答時又交代的一句（首頁的「交給 Xena」、別的頁面的「問 Xena」）：這一句答完照順序送出，不會被吃掉
    struct Queued {
        let text: String
        let answering: String?
        /// 真的送出時叫（首頁「交給 Xena」這時才把那件事從清單拿掉）
        let onStart: (() -> Void)?
    }

    private(set) var queue: [Queued] = []

    /// Xena 動手改了東西（確認卡片執行成功）：App 重新拿資料
    @ObservationIgnored var onDidWrite: (() -> Void)?
    /// 危險動作確認前的驗證（AppModel 接到 Face ID）；回 false 就不送出
    @ObservationIgnored var verify: ((String) async -> Bool)?
    /// 還沒同意用雲端 AI 時：先問（AppModel.withCloudAI），同意了才送
    @ObservationIgnored var askConsent: ((@escaping () -> Void) -> Void)?
    @ObservationIgnored private let api: ConsoleAPI
    @ObservationIgnored private var task: Task<Void, Never>?
    /// 第幾輪：停掉、換掉的那一輪收尾時，不要動到新的一輪
    @ObservationIgnored private var turn = 0

    /// 正在回答的那一句。App 被關掉也記得（只記編號，不記內容），再打開時去看答完了沒
    private nonisolated struct Run: Codable {
        /// 這一句的編號（別台裝置問的沒有）
        var message: String?
        var thread: String?
        var at = Date.now
    }

    private static let runKey = "xena.run"
    @ObservationIgnored private var run: Run? = UserDefaults.standard.data(forKey: XenaSession.runKey).flatMap { try? JSONDecoder().decode(Run.self, from: $0) } {
        didSet { UserDefaults.standard.set(run.flatMap { try? JSONEncoder().encode($0) }, forKey: XenaSession.runKey) }
    }
    @ObservationIgnored private let background = BackgroundTime()
    /// 在背景待太久被 iOS 暫停過：手上的連線不能用了
    @ObservationIgnored private var suspended = false
    @ObservationIgnored private var leftAt: Date?
    /// 沒送出去的那一句：放回輸入框，不用重打
    var unsent: String?

    init(api: ConsoleAPI) {
        self.api = api
        // 放了大半天的不用接了：對話紀錄裡看得到
        if let run, Date.now.timeIntervalSince(run.at) > 12 * 3600 { self.run = nil }
    }

    var isBusy: Bool { phase == .thinking || phase == .speaking }

    var mood: XenaMood {
        switch phase {
        case .idle: .idle
        case .thinking: .thinking
        case .speaking: .speaking
        case .waitingForYou: .listening
        }
    }

    private var hasPendingConfirm: Bool {
        items.contains { item in
            if case .confirm(let card) = item { return card.status == .pending }
            return false
        }
    }

    // MARK: 對話串

    /// 接著最近的一串（網頁上聊到一半的，在 App 裡也看得到）
    func loadLatest() async {
        guard !loaded else { return }
        loaded = true
        do {
            // 上次問到一半 App 就被關掉了：接著那一串
            if run != nil {
                resume()
                return
            }
            let state = try await api.copilotState()
            problem = state.problem
            // 從別的頁面「問 Xena」已經開始新的一句了：不要用舊的那串蓋掉
            guard items.isEmpty, !isBusy else { return }
            apply(thread: state.thread)
            // 那一串還在回答（別台裝置問的）：接著看
            if state.running == true, let id = state.thread?.id {
                run = Run(message: nil, thread: id)
                resume()
            }
        } catch {
            problem = error.localizedDescription
            // 下次打開再試
            loaded = false
        }
    }

    func open(thread id: String) async {
        stop()
        do {
            let state = try await api.copilotState(thread: id)
            apply(thread: state.thread)
            if state.running == true {
                run = Run(message: nil, thread: id)
                resume()
            }
        } catch {
            items.append(.notice(id: newID("notice"), text: error.localizedDescription))
        }
        bump()
    }

    func loadThreads() async {
        threads = (try? await api.copilotThreads()) ?? threads
    }

    func deleteThread(_ id: String) async {
        try? await api.deleteThread(id)
        threads.removeAll { $0.id == id }
        if id == threadID { newThread() }
    }

    /// 開新的一串
    func newThread() {
        stop()
        items = []
        threadID = nil
        threadTitle = nil
        phase = .idle
        bump()
    }

    /// 登出
    func reset() {
        queue = []
        newThread()
        run = nil
        unsent = nil
        threads = []
        problem = nil
        loaded = false
    }

    private func apply(thread: ThreadDTO?) {
        threadID = thread?.id
        threadTitle = thread?.title
        var restored: [ChatItem] = []
        for (i, item) in (thread?.view ?? []).enumerated() {
            switch item {
            case .user(let text): restored.append(.user(id: "u\(i)", text: text))
            case .assistant(let text): restored.append(.assistant(id: "a\(i)", text: text))
            case .tool(let t): restored.append(.tool(t))
            case .confirm(let c): restored.append(.confirm(c))
            case .cards(let c): restored.append(.cards(c))
            case .ask(let a): restored.append(.ask(a))
            case .unknown: break
            }
        }
        items = restored
        phase = hasPendingConfirm ? .waitingForYou : .idle
        bump()
    }

    // MARK: 說話

    /// 說一句話。她還在回答：排在後面，這一句答完再送（不會被吃掉）。
    /// 還沒同意用雲端 AI：先問，同意了才送；不同意就什麼都不做（onStart 也不會叫）。onStart：這一句真的送出時
    func send(_ text: String, answering: String? = nil, onStart: (() -> Void)? = nil) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        guard AppSettings.shared.cloudAIAllowed else {
            askConsent?({ [weak self] in self?.send(text, answering: answering, onStart: onStart) })
            return
        }
        guard !isBusy else {
            // 同一句已經排著了（例如又按了一次）：不重複問
            if queue.contains(where: { $0.text == message }) { return }
            queue.append(Queued(text: message, answering: answering, onStart: onStart))
            bump()
            return
        }
        onStart?()
        if let answering, let i = items.firstIndex(where: { $0.id == answering }), case .ask(var ask) = items[i] {
            ask.answer = message
            items[i] = .ask(ask)
        }
        items.append(.user(id: newID("user"), text: message))
        phase = .thinking
        bump()
        turn += 1
        let mine = turn
        let id = UUID().uuidString.lowercased()
        // 示範模式的回答在手機上，不用接
        run = DemoServer.enabled && !TestDrive.fake ? nil : Run(message: id, thread: threadID)
        task = Task { [weak self] in
            await self?.ask(message, id: id, answering: answering, turn: mine)
            self?.finish(turn: mine)
        }
    }

    /// 問一句、聽她回答。聽到一半斷線：她在雲端照樣答完，去把結果接回來（不重送）
    private func ask(_ message: String, id: String, answering: String?, turn mine: Int) async {
        // 剛按停止又馬上問：上一句還在收尾，等一下再送（那一句沒有開始，重送不會重複）
        for attempt in 0..<12 {
            var ended = false
            do {
                for try await event in api.copilotChat(message: message, id: id, thread: threadID, answering: answering) {
                    guard turn == mine else { return }
                    if case .done = event { ended = true }
                    if case .error = event { ended = true }
                    apply(event)
                }
                guard turn == mine, !Task.isCancelled else { return }
                if !ended { await follow(turn: mine) }
                return
            } catch is CancellationError {
                return
            } catch APIError.refused("running", _) where attempt < 11 {
                try? await Task.sleep(for: .milliseconds(800))
                guard turn == mine, !Task.isCancelled else { return }
            } catch APIError.dropped, APIError.refused("duplicate", _) {
                guard turn == mine else { return }
                await follow(turn: mine)
                return
            } catch APIError.offline {
                guard turn == mine else { return }
                notSent(message, answering: answering)
                return
            } catch {
                guard turn == mine else { return }
                notice(error.localizedDescription)
                return
            }
        }
    }

    /// 沒有網路，這一句還沒送出去：說清楚，字放回輸入框。不會等有網路時自己送出
    private func notSent(_ message: String, answering: String?) {
        if let answering, let i = items.firstIndex(where: { $0.id == answering }), case .ask(var ask) = items[i] {
            ask.answer = nil
            items[i] = .ask(ask)
        }
        unsent = message
        notice("現在沒有網路，這一句還沒送出去。連上之後再送一次就好。")
    }

    private func notice(_ text: String) {
        items.append(.notice(id: newID("notice"), text: text))
        bump()
    }

    // MARK: 離開 App、回來

    /// 切到別的 App、鎖螢幕。expecting：馬上就要問一句（用說的剛說完）
    func left(expecting: Bool = false) {
        leftAt = .now
        guard isBusy || expecting || !deciding.isEmpty else { return }
        background.begin { [weak self] in self?.suspended = true }
    }

    /// 回到 App（或剛打開）：被暫停過的連線不能用了，直接去看答到哪裡
    func returned() {
        background.end()
        let away = leftAt.map { Date.now.timeIntervalSince($0) } ?? 0
        leftAt = nil
        if suspended || away > 30 {
            suspended = false
            if isBusy, run != nil {
                task?.cancel()
                phase = .idle
            }
        }
        resume()
    }

    /// 還有一句沒看到結果：接回來
    private func resume() {
        guard !isBusy, run != nil else { return }
        turn += 1
        let mine = turn
        phase = .thinking
        bump()
        task = Task { [weak self] in
            await self?.follow(turn: mine)
            self?.finish(turn: mine)
        }
    }

    /// 看她答到哪裡，直到答完。內容都從伺服器拿，這裡不會再問一次
    private func follow(turn mine: Int) async {
        var missing = 0
        var failed = 0
        while turn == mine, !Task.isCancelled, let run {
            do {
                let state = try await api.copilotState(thread: run.thread, message: run.message)
                guard turn == mine, !Task.isCancelled else { return }
                problem = state.problem
                failed = 0
                guard let running = state.running else {
                    // 舊的伺服器：一斷線就停了
                    if run.thread != nil { show(state.thread, running: false) }
                    notice("離開 App 的時候斷掉了，這一句沒有答完，請再問一次。")
                    return
                }
                if let thread = state.thread {
                    loaded = true
                    if run.thread == nil { self.run?.thread = thread.id }
                    show(thread, running: running)
                    if !running {
                        if case .user? = thread.view.last {
                            notice(state.runError ?? "這一句沒有答完，請再問一次。")
                        } else if let error = state.runError {
                            notice(error)
                        }
                        return
                    }
                } else if !running {
                    // 找不到：再看幾次，一直沒有就是沒送到（送到了、還沒開始答的，running 是 true，接著等）
                    missing += 1
                    if missing >= 4 {
                        if items.isEmpty, let latest = try? await api.copilotState() {
                            guard turn == mine else { return }
                            loaded = true
                            apply(thread: latest.thread)
                        }
                        notice("上一句沒有送出去，請再問一次。")
                        return
                    }
                }
            } catch APIError.offline, APIError.dropped {
                failed += 1
            } catch is CancellationError {
                return
            } catch {
                guard turn == mine, !Task.isCancelled else { return }
                notice(error.localizedDescription)
                return
            }
            try? await Task.sleep(for: failed > 1 ? .seconds(2) : .seconds(1))
        }
    }

    /// 伺服器上這一串的樣子接到畫面上：同一輪只換最後一句問題後面的，已經在畫面上的字不會跳
    private func show(_ thread: ThreadDTO?, running: Bool) {
        guard let thread else { return }
        let asked = items.lastIndex { if case .user = $0 { true } else { false } }
        let start = thread.view.lastIndex { if case .user = $0 { true } else { false } }
        guard let asked, let start, threadID == nil || threadID == thread.id else {
            apply(thread: thread)
            phase = running ? .thinking : phase
            return
        }
        threadID = thread.id
        threadTitle = thread.title
        let old = items[items.index(after: asked)...].compactMap { item -> (id: String, text: String)? in
            if case .assistant(let id, let text) = item { (id, text) } else { nil }
        }
        var tail: [ChatItem] = []
        var spoken = 0
        for item in thread.view[thread.view.index(after: start)...] {
            switch item {
            case .assistant(var text):
                let id = spoken < old.count ? old[spoken].id : newID("assistant")
                // 進度每秒存一次，可能比已經聽到的少幾個字
                if running, spoken < old.count, old[spoken].text.hasPrefix(text) { text = old[spoken].text }
                spoken += 1
                tail.append(.assistant(id: id, text: text))
            case .tool(let t): tail.append(.tool(t))
            case .confirm(let c): tail.append(.confirm(c))
            case .cards(let c): tail.append(.cards(c))
            case .ask(let a): tail.append(.ask(a))
            case .user, .unknown: break
            }
        }
        let next = Array(items[...asked]) + tail
        if running {
            if case .assistant? = tail.last { phase = .speaking } else { phase = .thinking }
        }
        guard next != items else { return }
        items = next
        bump()
    }

    func stop() {
        task?.cancel()
        task = nil
        guard isBusy else { return }
        // 她在雲端跑，斷線不會停：說一聲
        if let message = run?.message {
            Task { [api] in await api.copilotStop(message: message) }
        }
        finish(turn: turn)
    }

    private func apply(_ event: CopilotEvent) {
        switch event {
        case .thread(let id, let title):
            threadID = id
            threadTitle = title
            run?.thread = id
        case .text(let chunk):
            phase = .speaking
            if case .assistant(let id, let text)? = items.last {
                items[items.count - 1] = .assistant(id: id, text: text + chunk)
            } else {
                items.append(.assistant(id: newID("assistant"), text: chunk))
            }
        case .tool(let call):
            phase = .thinking
            items.append(.tool(call))
        case .toolDone(let id, let status, let result, let ms):
            update(tool: id) {
                $0.status = status
                $0.result = result
                $0.ms = ms
            }
        case .confirm(let card):
            items.append(.confirm(card))
        case .cards(let item):
            items.append(.cards(item))
        case .ask(let item):
            items.append(.ask(item))
        case .error(let message):
            items.append(.notice(id: newID("notice"), text: message))
        case .done, .unknown:
            break
        }
        bump()
    }

    private func finish(turn mine: Int) {
        // 已經換成別的一輪了（按了停止又問、回來重新接上）
        guard turn == mine else { return }
        turn += 1
        run = nil
        if deciding.isEmpty { background.end() }
        let wasWorking = isBusy
        phase = hasPendingConfirm ? .waitingForYou : .idle
        if wasWorking { pulse += 1 }
        bump()
        sendQueued()
    }

    /// 排著的下一句：等這一輪（按了停止、換對話串）處理完再送
    private func sendQueued() {
        guard !isBusy, !queue.isEmpty else { return }
        Task { [weak self] in
            await Task.yield()
            guard let self, !self.isBusy, !self.queue.isEmpty else { return }
            let next = self.queue.removeFirst()
            self.send(next.text, answering: next.answering, onStart: next.onStart)
        }
    }

    // MARK: 確認卡片

    /// 確認執行或取消（退款、刪除要打字）。確認碼只在伺服器，App 只送決定
    func decide(_ cardID: String, approve: Bool, typed: String? = nil) {
        guard !deciding.contains(cardID) else { return }
        deciding.insert(cardID)
        bump()
        Task {
            // 退款、刪除這類：確認前再驗證一次（Face ID；設定裡可以關掉）
            if approve, let card = confirmCard(cardID), card.danger || card.typed != nil, let verify {
                guard await verify("確認：\(card.title)") else {
                    deciding.remove(cardID)
                    bump()
                    return
                }
            }
            do {
                let r = try await api.copilotDecide(card: cardID, approve: approve, typed: typed, thread: threadID)
                replace(card: cardID, with: r.card)
                if let tool = r.tool {
                    if let i = items.firstIndex(where: { $0.id == tool.id }) { items[i] = .tool(tool) } else { items.append(.tool(tool)) }
                }
                if let next = r.next { items.append(.confirm(next)) }
                if r.card.status == .done {
                    pulse += 1
                    onDidWrite?()
                }
            } catch APIError.dropped, APIError.refused("busy", _) {
                await settle(cardID)
            } catch {
                update(card: cardID) { $0.result = error.localizedDescription }
            }
            deciding.remove(cardID)
            if !isBusy { background.end() }
            phase = hasPendingConfirm ? .waitingForYou : .idle
            bump()
        }
    }

    /// 按了確認之後斷線：可能已經做了。去看那張卡片現在的樣子，不重送
    private func settle(_ cardID: String) async {
        guard let thread = threadID else { return }
        for _ in 0..<12 {
            if let state = try? await api.copilotState(thread: thread) {
                for item in state.thread?.view ?? [] {
                    if case .confirm(let card) = item, card.id == cardID, card.status != .pending {
                        replace(card: cardID, with: card)
                        if card.status == .done {
                            pulse += 1
                            onDidWrite?()
                        }
                        return
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(1500))
        }
        update(card: cardID) { $0.result = "剛剛連線斷了，還看不到結果。再按一次也不會做兩次。" }
    }

    private func update(tool id: String, _ change: (inout ToolRecord) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }), case .tool(var call) = items[i] else { return }
        change(&call)
        items[i] = .tool(call)
    }

    private func confirmCard(_ id: String) -> ConfirmCard? {
        for item in items {
            if case .confirm(let card) = item, card.id == id { return card }
        }
        return nil
    }

    private func update(card id: String, _ change: (inout ConfirmCard) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }), case .confirm(var card) = items[i] else { return }
        change(&card)
        items[i] = .confirm(card)
    }

    private func replace(card id: String, with card: ConfirmCard) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i] = .confirm(card)
    }

    private func bump() {
        revision &+= 1
    }
}

nonisolated func newID(_ prefix: String) -> String {
    "\(prefix)-\(UUID().uuidString.prefix(8).lowercased())"
}
