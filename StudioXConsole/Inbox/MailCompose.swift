import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

// MARK: - 回信附檔（客服信、信箱的信）
//
// 輸入列左邊的迴紋針：照片、拍照、掃描文件（掃成一份 PDF，蓋好章的申請書就這樣回）、檔案。
// 選好的排在輸入框上面一排，可以點掉；按送出時跟回信一起交給網站的 reply_support（attachments：檔名＋base64），
// 網站寄出去是真正的郵件附件。網站一封最多 6 個、一個 15 MB；整封的檔案加起來壓在 10 MB 內，傳得比較穩。

struct MailAttachment: Identifiable {
    let id = UUID()
    var name: String
    var mime: String
    var data: Data
    var thumbnail: UIImage?

    var json: JSONValue {
        .object(["name": .string(name), "mime": .string(mime), "content": .string(data.base64EncodedString())])
    }
}

enum MailAttach {
    static let maxCount = 6
    static let maxFileBytes = 15 * 1024 * 1024
    static let maxTotalBytes = 10 * 1024 * 1024
    /// 照片轉成 JPEG 壓到這個大小以內（信裡的照片夠清楚就好）
    static let photoBytes = 2 * 1024 * 1024

    /// 照片（相簿、拍照、從檔案選的照片）→ JPEG
    static func photo(_ raw: Data, name: String) async -> MailAttachment? {
        let limit = photoBytes
        let jpeg = await Task.detached(priority: .userInitiated) { ReplyMedia.jpeg(from: raw, limit: limit) }.value
        guard let jpeg else { return nil }
        let base = (name as NSString).deletingPathExtension
        return MailAttachment(
            name: "\(base.isEmpty ? "照片" : base).jpg",
            mime: "image/jpeg",
            data: jpeg,
            thumbnail: UIImage(data: jpeg)?.preparingThumbnail(of: CGSize(width: 160, height: 160))
        )
    }

    /// 掃描的每一頁 → 一份 PDF（A4 寬，照片照比例放進去）
    static func pdf(from pages: [UIImage], name: String) -> MailAttachment? {
        guard !pages.isEmpty else { return nil }
        let pageSize = CGSize(width: 595, height: 842)
        let data = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize)).pdfData { ctx in
            for image in pages {
                ctx.beginPage()
                let k = min(pageSize.width / image.size.width, pageSize.height / image.size.height)
                let size = CGSize(width: image.size.width * k, height: image.size.height * k)
                let origin = CGPoint(x: (pageSize.width - size.width) / 2, y: (pageSize.height - size.height) / 2)
                // 先壓成 JPEG 再畫：PDF 才不會一頁好幾 MB
                let small = image.jpegData(compressionQuality: 0.6).flatMap(UIImage.init(data:)) ?? image
                small.draw(in: CGRect(origin: origin, size: size))
            }
        }
        return MailAttachment(name: name, mime: "application/pdf", data: data, thumbnail: pages.first?.preparingThumbnail(of: CGSize(width: 160, height: 160)))
    }
}

/// 輸入框上面一排：附上的檔案（照片是縮圖），右上角的 × 拿掉
struct MailAttachTray: View {
    @Binding var files: [MailAttachment]

    var body: some View {
        if !files.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(files) { file in
                        ZStack(alignment: .topTrailing) {
                            chip(file)
                            Button {
                                withAnimation(Motion.fast) { files.removeAll { $0.id == file.id } }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 20, height: 20)
                                    .background(Color.black.opacity(0.6), in: .circle)
                            }
                            .buttonStyle(.plain)
                            .offset(x: 6, y: -6)
                            .accessibilityLabel("拿掉 \(file.name)")
                        }
                    }
                }
                .padding(.horizontal, 2)
                .padding(.top, 6)
                .padding(.bottom, 2)
            }
            .scrollIndicators(.hidden)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private func chip(_ file: MailAttachment) -> some View {
        if file.mime.hasPrefix("image/"), let thumb = file.thumbnail {
            Image(uiImage: thumb)
                .resizable()
                .scaledToFill()
                .frame(width: 58, height: 58)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
                .accessibilityLabel("照片 \(file.name)")
        } else {
            HStack(spacing: 8) {
                Image(systemName: file.mime == "application/pdf" ? "doc.richtext" : "doc")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accentText)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(file.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(ReplyMedia.size(file.data.count))
                        .font(.caption2)
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: 170, alignment: .leading)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(Theme.bubbleIn, in: .rect(cornerRadius: 12, style: .continuous))
        }
    }
}

/// 輸入列左邊的迴紋針：選一種附檔的方式（Xena 擬回覆、潤飾也放在這裡，原本的星星按鈕位置給了迴紋針）
struct MailAttachMenu: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var files: [MailAttachment]
    let hasDraft: Bool
    let xena: (_ polish: Bool) -> Void

    @Environment(AppModel.self) private var model
    @State private var showPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var showScanner = false
    @State private var showFiles = false

    private var room: Int { MailAttach.maxCount - files.count }
    private var camera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func body(content: Content) -> some View {
        content
            .confirmationDialog("加到回信裡", isPresented: $isPresented, titleVisibility: .visible) {
                if room > 0 {
                    Button("照片") { showPhotos = true }
                    if camera { Button("拍照") { showCamera = true } }
                    if VNDocumentCameraViewController.isSupported { Button("掃描文件（PDF）") { showScanner = true } }
                    Button("檔案") { showFiles = true }
                }
                Button(hasDraft ? "請 Xena 照我寫的重點擬" : "請 Xena 擬回覆") { xena(false) }
                if hasDraft { Button("請 Xena 潤飾我寫的") { xena(true) } }
            } message: {
                Text(room > 0 ? "附件會跟著回信寄出，最多 \(MailAttach.maxCount) 個" : "已經附了 \(MailAttach.maxCount) 個，先拿掉一個才能再附")
            }
            .photosPicker(isPresented: $showPhotos, selection: $photoItems, maxSelectionCount: max(1, room), matching: .images)
            .onChange(of: photoItems) { _, items in
                guard !items.isEmpty else { return }
                photoItems = []
                Task {
                    for item in items {
                        guard let raw = try? await item.loadTransferable(type: Data.self) else {
                            model.show("有一張照片讀不到", tone: .warning)
                            continue
                        }
                        if let file = await MailAttach.photo(raw, name: "照片") { add(file) }
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    showCamera = false
                    guard let raw = image?.jpegData(compressionQuality: 0.95) else { return }
                    Task { if let file = await MailAttach.photo(raw, name: "照片") { add(file) } }
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $showScanner) {
                DocumentScanner { pages in
                    showScanner = false
                    let stamp = Date.now.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                        .replacingOccurrences(of: "/", with: "").replacingOccurrences(of: ":", with: "").replacingOccurrences(of: " ", with: "-")
                    if let file = MailAttach.pdf(from: pages, name: "掃描文件-\(stamp).pdf") { add(file) }
                }
                .ignoresSafeArea()
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: ReplyMedia.fileTypes, allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else {
                        model.show("讀不到「\(url.lastPathComponent)」", tone: .warning)
                        continue
                    }
                    let mime = ReplyMedia.mime(for: url)
                    // 從檔案選的照片（HEIC…）也轉成 JPEG，對方打得開
                    if mime.hasPrefix("image/") {
                        let name = url.lastPathComponent
                        Task { if let file = await MailAttach.photo(data, name: name) { add(file) } }
                        continue
                    }
                    add(MailAttachment(name: url.lastPathComponent, mime: mime, data: data))
                }
            }
    }

    private func add(_ file: MailAttachment) {
        guard files.count < MailAttach.maxCount else {
            model.show("一封最多附 \(MailAttach.maxCount) 個", tone: .warning)
            return
        }
        guard file.data.count <= MailAttach.maxFileBytes else {
            model.show("「\(file.name)」太大了（最多 \(ReplyMedia.size(MailAttach.maxFileBytes))）", tone: .warning)
            return
        }
        let total = files.reduce(0) { $0 + $1.data.count } + file.data.count
        guard total <= MailAttach.maxTotalBytes else {
            model.show("附件加起來太大了（最多 \(ReplyMedia.size(MailAttach.maxTotalBytes))），「\(file.name)」沒附上", tone: .warning)
            return
        }
        withAnimation(Motion.fast) { files.append(file) }
    }
}

// MARK: - 掃描文件（VisionKit：自動找紙的邊、拉正、可以掃好幾頁）

struct DocumentScanner: UIViewControllerRepresentable {
    let done: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([UIImage]) -> Void
        init(done: @escaping ([UIImage]) -> Void) { self.done = done }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            done([])
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: any Error) {
            done([])
        }
    }
}
