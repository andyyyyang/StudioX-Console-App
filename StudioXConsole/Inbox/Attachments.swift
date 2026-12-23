import CryptoKit
import QuickLook
import SwiftUI
import UniformTypeIdentifiers
import UIKit

// MARK: - 打開附件（信裡的附件、黑貓託運單）
//
// 點了先下載到 App 的暫存資料夾，再用 Quick Look 在 App 裡打開：PDF、Excel、Word、照片都看得到，
// 右上角可以分享、存到「檔案」、列印。
// 網址是網站的檔案空間（公開的）；下載不到（網路擋、檔案空間設定不同）就改從網站拿
// （get support_attachment「訊息 id:第幾個」，網站讀出來回 base64）。

enum AttachmentFetch {
    /// 下載好的檔案（同一個檔案第二次點直接開）
    static func local(name: String, url: URL?, ref: String?, mime: String, site: String, api: ConsoleAPI) async throws -> URL {
        let key = SHA256.hash(data: Data("\(site)|\(ref ?? "")|\(url?.absoluteString ?? "")|\(name)".utf8))
            .prefix(8).map { String(format: "%02x", $0) }.joined()
        let dir = FileManager.default.temporaryDirectory.appending(path: "attachments/\(key)", directoryHint: .isDirectory)
        let dest = dir.appending(path: fileName(name, mime: mime))
        if FileManager.default.fileExists(atPath: dest.path) { return dest }

        let data: Data
        if DemoServer.enabled {
            data = demoData(name: name, mime: mime)
        } else {
            data = try await download(url: url, ref: ref, site: site, api: api)
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: dest, options: .atomic)
        return dest
    }

    private static func download(url: URL?, ref: String?, site: String, api: ConsoleAPI) async throws -> Data {
        var failure: (any Error)?
        if let url {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), !data.isEmpty { return data }
                failure = AttachmentError.http((response as? HTTPURLResponse)?.statusCode ?? 0)
            } catch {
                failure = error
            }
        }
        if let ref {
            let r = try await api.tool("get", site: site, ["entity": .string(ref.contains("/") ? "mail_attachment" : "support_attachment"), "id": .string(ref)])
            if let b64 = r["content"]?.string, let data = Data(base64Encoded: b64), !data.isEmpty { return data }
            throw AttachmentError.empty
        }
        throw failure ?? AttachmentError.empty
    }

    /// 檔名拿掉路徑；沒有副檔名的照類型補上（Quick Look 看副檔名決定怎麼開）
    static func fileName(_ name: String, mime: String) -> String {
        var s = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespaces)
        if s.isEmpty { s = "附件" }
        if (s as NSString).pathExtension.isEmpty,
           let ext = UTType(mimeType: mime)?.preferredFilenameExtension {
            s += ".\(ext)"
        }
        return s
    }

    /// 示範模式（UI 截圖）：沒有網路，照片畫一張、其他的做一份 PDF
    private static func demoData(name: String, mime: String) -> Data {
        if mime.hasPrefix("image/") {
            let size = CGSize(width: 1200, height: 900)
            let image = UIGraphicsImageRenderer(size: size).image { ctx in
                UIColor(red: 0.93, green: 0.89, blue: 0.82, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
            }
            return image.jpegData(compressionQuality: 0.8) ?? Data()
        }
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            ctx.beginPage()
            let title: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 22)]
            let body: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14)]
            (name as NSString).draw(at: CGPoint(x: 48, y: 64), withAttributes: title)
            ("商店名稱：晨麥手作\n申請項目：關閉 IP 交易限制\n負責人簽名：＿＿＿＿＿＿\n公司大小章：" as NSString)
                .draw(in: CGRect(x: 48, y: 120, width: 500, height: 200), withAttributes: body)
            UIColor.gray.setStroke()
            UIBezierPath(rect: CGRect(x: 48, y: 300, width: 499, height: 260)).stroke()
        }
    }
}

enum AttachmentError: LocalizedError {
    case http(Int), empty
    var errorDescription: String? {
        switch self {
        case .http(let code): "檔案伺服器回應 \(code)"
        case .empty: "拿到的檔案是空的"
        }
    }
}

/// 信裡的一個附件：點了在 App 裡打開（下載的時候圖示換成轉圈）；長按可以分享
struct AttachmentChip: View {
    let file: MailFile
    let site: String
    var compact = false

    @Environment(AppModel.self) private var model
    @State private var opening = false
    @State private var preview: URL?

    var body: some View {
        Button(action: open) {
            HStack(spacing: 7) {
                Group {
                    if opening {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: file.icon)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.accentText)
                    }
                }
                .frame(width: 16)
                Text(file.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if file.size > 0 && !compact {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))
                        .font(.caption2)
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Theme.soft, in: .rect(cornerRadius: Metric.radiusSm))
            .contentShape(.rect)
        }
        .buttonStyle(PressScale(scale: 0.96))
        .disabled(opening)
        .accessibilityLabel("打開附件 \(file.name)")
        .quickLookPreview($preview)
        .onAppear {
            // UI 截圖：一打開就點第一個附件（-demoOpenAttachment）
            if DemoServer.enabled, UserDefaults.standard.bool(forKey: "demoOpenAttachment"),
               !AttachmentChip.demoOpened, file.mime == "application/pdf" {
                AttachmentChip.demoOpened = true
                open()
            }
        }
    }

    @MainActor static var demoOpened = false

    private func open() {
        guard !opening else { return }
        opening = true
        Task {
            defer { opening = false }
            do {
                preview = try await AttachmentFetch.local(name: file.name, url: file.url, ref: file.ref, mime: file.mime, site: site, api: model.api)
            } catch {
                model.show("打不開「\(file.name)」：\(error.localizedDescription)", tone: .danger)
            }
        }
    }
}

/// 一個網址的檔案（黑貓託運單）：點了在 App 裡打開
struct RemoteFileButton<Label: View>: View {
    let url: URL
    let name: String
    let mime: String
    let site: String
    @ViewBuilder let label: (Bool) -> Label

    @Environment(AppModel.self) private var model
    @State private var opening = false
    @State private var preview: URL?

    var body: some View {
        Button {
            guard !opening else { return }
            opening = true
            Task {
                defer { opening = false }
                do {
                    preview = try await AttachmentFetch.local(name: name, url: url, ref: nil, mime: mime, site: site, api: model.api)
                } catch {
                    model.show("打不開「\(name)」：\(error.localizedDescription)", tone: .danger)
                }
            }
        } label: { label(opening) }
        .quickLookPreview($preview)
    }
}
