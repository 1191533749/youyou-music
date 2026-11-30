import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

struct NetEaseQRView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var qrImage: UIImage?
    @State private var status = "获取二维码…"
    @State private var failed = false

    var body: some View {
        VStack(spacing: 20) {
            Text("网易云扫码登录").font(.title2.bold())
            if let qrImage {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 220, height: 220)
            } else {
                ProgressView()
            }
            Text(status).font(.footnote).foregroundColor(.secondary).multilineTextAlignment(.center)
            if failed {
                Button("重试") { failed = false; Task { await start() } }
            }
            Button("关闭") { dismiss() }
        }
        .padding()
        .task { await start() }
    }

    private func start() async {
        do {
            let key = try await NetEaseAPI.qrKey()
            qrImage = Self.makeQR(NetEaseAPI.qrLoginURL(key))
            status = "用网易云音乐 App 扫码"
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                let r = (try? await NetEaseAPI.qrCheck(key)) ?? (code: -1, message: "网络错误")
                switch r.code {
                case 803:
                    status = "登录成功"
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    dismiss()
                    return
                case 802: status = "已扫码，请在手机上确认"
                case 800: status = "二维码已过期"; failed = true; return
                case 801: status = "等待扫码…"
                default: status = r.message.isEmpty ? "扫码失败，请重试" : r.message
                }
            }
        } catch {
            status = "失败：\(error.localizedDescription)"
            failed = true
        }
    }

    static func makeQR(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let out = filter.outputImage else { return nil }
        let scaled = out.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let ctx = CIContext()
        guard let cg = ctx.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
