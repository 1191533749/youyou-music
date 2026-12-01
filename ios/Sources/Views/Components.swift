import SwiftUI
import UIKit

/// 头像/背景图本地缓存（内存 + 磁盘）：加载过一次就不再重复拉取；
/// 换头像后服务端 URL 的 v 参数会变，自动视为新图重新拉。
final class ImageCache {
    static let shared = ImageCache()
    private let mem = NSCache<NSString, UIImage>()
    private let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("yyimg", isDirectory: true)

    private func key(_ url: String) -> String {
        var h = 5381
        for b in url.utf8 { h = (h &* 33) &+ Int(b) }
        return String(h & 0x7fffffff)
    }

    func image(for url: String) -> UIImage? {
        let k = key(url) as NSString
        if let m = mem.object(forKey: k) { return m }
        let f = dir.appendingPathComponent(String(k))
        if let d = try? Data(contentsOf: f), let img = UIImage(data: d) {
            mem.setObject(img, forKey: k)
            return img
        }
        return nil
    }

    func store(_ img: UIImage, for url: String) {
        let k = key(url) as NSString
        mem.setObject(img, forKey: k)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent(String(k))
        if let d = img.jpegData(compressionQuality: 0.9) { try? d.write(to: f) }
    }
}

/// 带缓存和自动重试的远程图片（头像/背景图用；网络抖动时不会一失败就白屏）
struct RemoteImage: View {
    let url: String?
    var fallback: AnyView? = nil
    @State private var image: UIImage?
    @State private var loadedURL: String?
    @State private var failed = false

    var body: some View {
        Group {
            if let image, loadedURL == url {
                Image(uiImage: image).resizable().scaledToFill()
            } else if failed {
                fallback ?? AnyView(Color.secondary.opacity(0.18))
            } else {
                Color.secondary.opacity(0.12)
            }
        }
        .task(id: url) { await load() }
        .onChange(of: url) { _ in Task { await load() } }
    }

    private func load() async {
        guard let url, let u = URL(string: url) else { await MainActor.run { self.failed = true }; return }
        // 本地文件（已下载歌曲的封面）直接读，不走网络
        if u.isFileURL {
            if let img = UIImage(contentsOfFile: u.path) {
                await MainActor.run { self.image = img; self.loadedURL = url; self.failed = false }
            } else {
                await MainActor.run { self.failed = true }
            }
            return
        }
        // 有本地缓存直接用，不联网
        if let hit = ImageCache.shared.image(for: url) {
            await MainActor.run { self.image = hit; self.loadedURL = url; self.failed = false }
            return
        }
        for attempt in 0..<3 {
            var req = URLRequest(url: u)
            // 8 秒超时 + 快速重试：网络抖动时不要在 loading 上干等
            req.timeoutInterval = 8
            req.cachePolicy = .reloadIgnoringLocalCacheData
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let code = (resp as? HTTPURLResponse)?.statusCode, code < 400,
               let img = UIImage(data: data) {
                ImageCache.shared.store(img, for: url)
                await MainActor.run { self.image = img; self.loadedURL = url; self.failed = false }
                return
            }
            if attempt < 2 { try? await Task.sleep(nanoseconds: 500_000_000) }
        }
        await MainActor.run { self.failed = true }
    }
}

struct CoverView: View {
    let url: String?
    var size: CGFloat = 44

    var body: some View {
        RemoteImage(url: url, fallback: AnyView(placeholder))
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.18))
    }

    private var placeholder: some View {
        ZStack {
            Color.secondary.opacity(0.15)
            Image(systemName: "music.note").foregroundColor(.secondary)
        }
    }
}

struct TrackRow: View {
    let track: Track
    let isCurrent: Bool
    let isFavorite: Bool
    let onToggleFavorite: () -> Void
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CoverView(url: track.coverURL, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.name)
                    .font(.body)
                    .lineLimit(1)
                    .foregroundColor(isCurrent ? .orange : .primary)
                Text("\(track.artistText) · \(track.album)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .foregroundColor(isFavorite ? .red : .secondary)
            }
            .buttonStyle(.plain)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

struct PlaylistRow: View {
    let playlist: PlaylistSummary

    var body: some View {
        HStack(spacing: 12) {
            CoverView(url: playlist.coverURL, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name).font(.body).lineLimit(1)
                Text("\(playlist.trackCount) 首").font(.caption).foregroundColor(.secondary)
            }
        }
    }
}


func track(from ref: FavoriteRef) -> Track? {
    let id = Int(ref.sourceId) ?? 0
    return Track(
        id: id,
        name: ref.name,
        artists: ref.artist.isEmpty ? ["未知歌手"] : [ref.artist],
        album: ref.album ?? "",
        coverURL: ref.cover,
        durationMs: ref.durationMs ?? 0,
        source: ref.source,
        sourceId: ref.sourceId
    )
}
