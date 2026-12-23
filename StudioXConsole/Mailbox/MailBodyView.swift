import SwiftUI
import WebKit

/// 信的排版（HTML）：關在自己的框裡，不跑程式、不送表單；外部的圖先擋著（寄件人會知道你打開了），按了才載。
/// 連結點了開瀏覽器；隔離中的信（locked）連結點了沒反應，圖也不載。
struct MailBodyView: UIViewRepresentable {
    let html: String
    let locked: Bool
    let images: Bool
    @Binding var height: CGFloat
    /// 內文畫好了
    @Binding var ready: Bool

    /// 這封信有沒有外部的圖
    static func remoteImages(_ html: String) -> Bool {
        html.range(of: #"(<img\b[^>]*\bsrc\s*=\s*["']?\s*(https?:)?//)|(url\(\s*["']?\s*(https?:)?//)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func makeCoordinator() -> Coordinator { Coordinator(height: $height, ready: $ready) }

    func makeUIView(context: Context) -> WKWebView {
        let web = MailWebPool.take()
        web.navigationDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .white
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.showsVerticalScrollIndicator = false
        web.allowsLinkPreview = false
        context.coordinator.watch(web)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.locked = locked
        let document = Self.document(html, images: images && !locked)
        guard context.coordinator.shown != document else { return }
        context.coordinator.shown = document
        web.loadHTMLString(document, baseURL: nil)
    }

    private static func document(_ html: String, images: Bool) -> String {
        let csp = "default-src 'none'; style-src 'unsafe-inline'; img-src data:\(images ? " https:" : "")"
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="\(csp)">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>body{margin:16px;font:16px/1.6 -apple-system,sans-serif;color:#1d1d1b;background:#fff;overflow-wrap:anywhere;-webkit-text-size-adjust:100%}
        img{max-width:100%;height:auto}table{max-width:100%}pre{white-space:pre-wrap}</style></head><body>\(html)</body></html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var shown: String?
        var locked = false
        private let height: Binding<CGFloat>
        private let ready: Binding<Bool>
        private var watching: NSKeyValueObservation?

        init(height: Binding<CGFloat>, ready: Binding<Bool>) { (self.height, self.ready) = (height, ready) }

        /// 內容多高，框就多高（整頁只有一個捲動區）
        func watch(_ web: WKWebView) {
            watching = web.scrollView.observe(\.contentSize) { [weak self, weak web] _, _ in
                MainActor.assumeIsolated {
                    guard let self, let web else { return }
                    self.measure(web)
                }
            }
        }

        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            measure(web)
            // 量不到高度也不能一直空白
            Task { [ready] in
                try? await Task.sleep(for: .seconds(1))
                if !ready.wrappedValue { ready.wrappedValue = true }
            }
        }

        /// 系統把網頁的程序收掉了（放背景太久）：重新畫
        func webViewWebContentProcessDidTerminate(_ web: WKWebView) {
            if let shown { web.loadHTMLString(shown, baseURL: nil) }
        }

        /// 問網頁內容本身多高。contentSize 不會比框矮，框一旦太高就縮不回來
        private func measure(_ web: WKWebView) {
            guard web.bounds.width > 50 else { return }
            web.evaluateJavaScript("document.documentElement.getBoundingClientRect().height") { [weak self, weak web] value, _ in
                guard let self, let web, let css = value as? Double else { return }
                let h = (css * web.scrollView.zoomScale).rounded(.up)
                if h > 0, abs(h - self.height.wrappedValue) > 1 { self.height.wrappedValue = h }
                if h > 0, self.shown != nil, !web.isLoading, !self.ready.wrappedValue { self.ready.wrappedValue = true }
            }
        }

        func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.navigationType == .other, action.targetFrame?.isMainFrame != false, action.request.url?.scheme == "about" { return .allow }
            guard !locked, action.navigationType == .linkActivated, let url = action.request.url,
                  ["https", "http", "mailto", "tel"].contains(url.scheme ?? "") else { return .cancel }
            await UIApplication.shared.open(url)
            return .cancel
        }
    }
}
