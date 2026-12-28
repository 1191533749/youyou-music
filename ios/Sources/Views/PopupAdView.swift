import SwiftUI
import UIKit

/// 启动弹窗卡片广告：半透明遮罩 + 居中卡片 + 右上角关闭 + 点卡片 / 按钮跳转
struct PopupAdView: View {
    let ad: AdManager.Ad
    let onClose: () -> Void
    let onTap: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var shown = false

    private var imageURL: URL? { AdManager.resolveImageURL(ad.image) }
    private var hasLink: Bool { !ad.link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var hasCover: Bool { imageURL != nil }
    private var cardBackground: Color {
        scheme == .dark ? Color(hex: "#1E1E22") : Color.white
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            card
                .padding(.horizontal, 34)
                .frame(maxWidth: 340)
                .scaleEffect(shown ? 1 : 0.92)
                .opacity(shown ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { shown = true }
        }
    }

    private var card: some View {
        Button(action: { if hasLink { onTap() } else { onClose() } }) {
            VStack(alignment: .leading, spacing: 0) {
                if hasCover {
                    cover
                }
                if !ad.title.isEmpty {
                    Text(ad.title)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 16)
                }
                if !ad.subtitle.isEmpty {
                    Text(ad.subtitle)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }
                if hasLink {
                    Text(ad.buttonText.isEmpty ? "立即查看" : ad.buttonText)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            LinearGradient(colors: [Color(hex: "#FF4D4F"), Color(hex: "#FF8A3D")],
                                           startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .padding(.top, 16)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.black.opacity(0.45)))
            }
            .buttonStyle(.plain)
            .padding(10)
            .accessibilityLabel("关闭广告")
        }
        .shadow(color: Color.black.opacity(0.28), radius: 30, x: 0, y: 14)
    }

    private var cover: some View {
        AdCoverLoader(url: imageURL, fallback: AnyView(fallbackCover))
    }

    private var fallbackCover: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#FF5A5F"), Color(hex: "#FF9F43")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.note")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
        }
    }
}

/// 弹窗广告封面：按图片真实比例自适应高度（宽图完整显示、高图限高 360 按比例缩宽度居中），不裁切、不硬占 16:10
private struct AdCoverLoader: View {
    let url: URL?
    let fallback: AnyView
    @State private var image: UIImage?
    @State private var failed = false
    private let maxHeight: CGFloat = 360

    var body: some View {
        Group {
            if let image {
                fitted(image)
            } else if failed || url == nil {
                fallback
                    .aspectRatio(16.0 / 10.0, contentMode: .fit)
            } else {
                ZStack {
                    Color.clear
                    ProgressView().tint(.secondary)
                }
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: url?.absoluteString) { await load() }
    }

    private func fitted(_ img: UIImage) -> some View {
        // 卡片最大宽 340、左右外边距各 34、卡片内左右边距各 18
        let screenW = UIScreen.main.bounds.width
        let w = max(min(340, screenW - 34 * 2) - 18 * 2, 1)
        let ratio = max(img.size.width / max(img.size.height, 1), 0.01)
        let h = min(w / ratio, maxHeight)
        let drawW = min(w, h * ratio)
        return Image(uiImage: img)
            .resizable()
            .scaledToFill()
            .frame(width: drawW, height: h)
            .clipped()
    }

    private func load() async {
        guard let url else { await MainActor.run { self.failed = true }; return }
        let key = url.absoluteString
        if let hit = ImageCache.shared.image(for: key) {
            await MainActor.run { self.image = hit; self.failed = false }
            return
        }
        for attempt in 0..<3 {
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            req.cachePolicy = .reloadIgnoringLocalCacheData
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let code = (resp as? HTTPURLResponse)?.statusCode, code < 400,
               let img = UIImage(data: data) {
                ImageCache.shared.store(img, for: key)
                await MainActor.run { self.image = img; self.failed = false }
                return
            }
            if attempt < 2 { try? await Task.sleep(nanoseconds: 500_000_000) }
        }
        await MainActor.run { self.failed = true }
    }
}
