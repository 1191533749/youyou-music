import SwiftUI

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
        AsyncImage(url: imageURL) { phase in
            switch phase {
            case .success(let img):
                // 完整显示整张图片（按原比例缩放，不裁切），过高的图限制最大高度
                img
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 360)
            case .failure:
                fallbackCover
                    .aspectRatio(16.0 / 10.0, contentMode: .fit)
            default:
                ZStack {
                    Color.clear
                    ProgressView().tint(.secondary)
                }
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
            }
        }
        .frame(maxWidth: .infinity)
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
