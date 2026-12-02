import WidgetKit
import SwiftUI
import UIKit
import AppIntents

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let title: String
    let artist: String
    let isPlaying: Bool
    let isLiked: Bool
    let progress: Double
    let coverURL: String
    let cover: UIImage?
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), title: "悠悠音乐", artist: "打开 App 播放歌曲", isPlaying: false, isLiked: false, progress: 0, coverURL: "", cover: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(currentEntry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        completion(Timeline(entries: [currentEntry()], policy: .never))
    }
    private func currentEntry() -> NowPlayingEntry {
        let s = NowPlayingShared.read()
        var cover: UIImage?
        if let data = s.coverData { cover = UIImage(data: data) }
        return NowPlayingEntry(date: Date(), title: s.title, artist: s.artist, isPlaying: s.isPlaying, isLiked: s.isLiked, progress: min(max(s.progress, 0), 1), coverURL: s.coverURL, cover: cover)
    }
}

struct YouyouWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: NowPlayingEntry

    var body: some View {
        Group {
            if family == .systemSmall {
                smallView
            } else {
                mediumView
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(URL(string: "youyou://openapp"))
    }

    private var coverView: some View {
        Group {
            if let c = entry.cover {
                Image(uiImage: c).resizable().scaledToFill()
            } else if !entry.coverURL.isEmpty {
                AsyncImage(url: URL(string: entry.coverURL)) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var placeholder: some View {
        ZStack {
            Color.secondary.opacity(0.18)
            Image(systemName: "music.note").font(.title).foregroundColor(.secondary)
        }
    }

    private func controlIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 16, weight: .medium))
    }

    private var mediumView: some View {
        HStack(spacing: 14) {
            // 大封面（左）
            coverView
                .frame(width: 122, height: 122)

            // 右侧：标题/歌手/进度/控制键
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.title.isEmpty ? "悠悠音乐" : entry.title)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(entry.artist)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 2)

                ProgressView(value: entry.progress)
                    .progressViewStyle(.linear)
                    .tint(.red)
                    .frame(height: 4)

                HStack(spacing: 18) {
                    Button(intent: LikeIntent()) {
                        controlIcon(entry.isLiked ? "heart.fill" : "heart").foregroundColor(.red)
                    }
                    Button(intent: PrevIntent()) {
                        controlIcon("backward.fill")
                    }
                    Button(intent: PlayPauseIntent()) {
                        Image(systemName: entry.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(.primary)
                    }
                    Button(intent: NextIntent()) {
                        controlIcon("forward.fill")
                    }
                }
                .buttonStyle(.plain)
                .tint(.primary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(14)
    }

    private var smallView: some View {
        VStack(spacing: 8) {
            coverView.frame(width: 52, height: 52)
            Button(intent: PlayPauseIntent()) {
                Image(systemName: entry.isPlaying ? "pause.fill" : "play.fill").font(.title2)
            }
            .buttonStyle(.plain)
            HStack(spacing: 16) {
                Button(intent: PrevIntent()) { controlIcon("backward.fill") }
                Button(intent: NextIntent()) { controlIcon("forward.fill") }
            }
            .buttonStyle(.plain).tint(.primary)
        }
        .padding(10)
    }
}

@main
struct YouyouWidget: Widget {
    let kind = "YouyouWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: NowPlayingProvider()) { entry in
            YouyouWidgetView(entry: entry)
        }
        .configurationDisplayName("悠悠音乐")
        .description("显示当前播放歌曲，无需打开 App 即可切歌/暂停/喜欢")
        .supportedFamilies([.systemMedium, .systemSmall])
    }
}
