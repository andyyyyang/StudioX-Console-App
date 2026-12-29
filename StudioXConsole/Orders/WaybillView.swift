import PDFKit
import SwiftUI
import UIKit

/// 黑貓託運單：在 App 裡看、列印、分享。
/// 上面有客人的姓名、地址、電話，網站只給登入的人：檔案用 tcat_waybill 的 download:true、經 App 自己的登入拿
/// （和出貨單一樣），不是直接打開網址。只拿已經產好的那一張 —— 不會再產一張、不會叫黑貓收件。
/// 每次打開都跟網站拿，不留在手機裡。
struct WaybillView: View {
    let site: String
    let orderID: String
    let orderNumber: String

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var pdf: PDFDocument?
    @State private var data = Data()
    @State private var error: String?
    @State private var shared: SharedFile?

    private var name: String { "黑貓託運單-\(orderNumber)" }

    var body: some View {
        NavigationStack {
            Group {
                if let pdf {
                    PDFPages(document: pdf)
                        .ignoresSafeArea(edges: .bottom)
                } else if let error {
                    ErrorNote(message: error) { Task { await load() } }
                        .padding(20)
                        .frame(maxHeight: .infinity, alignment: .top)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("黑貓託運單")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { share() } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("分享託運單")
                        .disabled(pdf == nil)
                    Button { printWaybill() } label: { Image(systemName: "printer") }
                        .accessibilityLabel("列印託運單")
                        .disabled(pdf == nil)
                }
            }
        }
        .sheet(item: $shared) { file in
            ActivitySheet(items: [file.url])
                .presentationDetents([.medium, .large])
        }
        .task { await load() }
        .onDisappear(perform: removeShared)
    }

    private func load() async {
        error = nil
        do {
            // 一定帶 download：少了它就變成「產生一張新的」（那要先確認，這裡不會幫忙確認）
            let r = try await model.api.tool("tcat_waybill", site: site, ["order": .string(orderID), "download": true])
            guard let b64 = r["pdf"]?.string, let file = Data(base64Encoded: b64), let document = PDFDocument(data: file), document.pageCount > 0 else {
                error = "網站沒有給託運單的檔案，請稍後再試"
                return
            }
            data = file
            pdf = document
        } catch {
            self.error = "打不開託運單：\(error.localizedDescription)"
        }
    }

    private var sharedURL: URL { FileManager.default.temporaryDirectory.appendingPathComponent("\(name).pdf") }

    private func share() {
        do {
            try data.write(to: sharedURL, options: [.atomic, .completeFileProtection])
            shared = SharedFile(url: sharedURL)
        } catch {
            model.show("分享不了託運單：\(error.localizedDescription)", tone: .danger)
        }
    }

    /// 關掉託運單就刪掉分享用的暫存檔（上面有客人的地址電話）
    private func removeShared() {
        try? FileManager.default.removeItem(at: sharedURL)
    }

    private func printWaybill() {
        let info = UIPrintInfo.printInfo()
        info.jobName = name
        info.outputType = .general
        let c = UIPrintInteractionController.shared
        c.printInfo = info
        c.printFormatter = nil
        c.printingItem = data
        _ = c.present(animated: true)
    }
}

/// PDF 的頁面：寬度放滿、可以放大
private struct PDFPages: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.displayMode = .singlePageContinuous
        v.autoScales = true
        v.document = document
        return v
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if view.document !== document { view.document = document }
    }
}
