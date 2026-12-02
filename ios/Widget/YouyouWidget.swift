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
    let coverURL: String
    let cover: UIImage?
}

// ---- 交互意图：在扩展进程里执行，写命令 + Darwin 通知唤醒 App ----
struct PrevIntent: AppIntent {
    static var title: LocalizedStringResource = "上一首"
    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.send("prev")
        return .result()
    }
}
struct NextIntent: AppIntent {
    static var title: LocalizedStringResource = "下一首"
    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.send("next")
        return .result()
    }
}
struct PlayPauseIntent: AppIntent {
    static var title: LocalizedStringResource = "播放/暂停"
    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.send("playpause")
        return .result()
    }
}
struct LikeIntent: AppIntent {
    static var title: LocalizedStringResource = "喜欢"
    func perform() async throws -> some IntentResult {
        WidgetCommandCenter.send("like")
        return .result()
    }
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), title: "悠悠音乐", artist: "打开 App 播放歌曲", isPlaying: false, isLiked: false, coverURL: "", cover: nil)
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
        return NowPlayingEntry(date: Date(), title: s.title, artist: s.artist, isPlaying: s.isPlaying, isLiked: s.isLiked, coverURL: s.coverURL, cover: cover)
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
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var placeholder: some View {
        ZStack {
            Color.secondary.opacity(0.18)
            Image(systemName: "music.note").foregroundColor(.secondary)
        }
    }

    private var controls: some View {
        HStack(spacing: 26) {
            Button(intent: PrevIntent()) {
                Image(systemName: "backward.fill").font(.title2)
            }
            Button(intent: PlayPauseIntent()) {
                Image(systemName: entry.isPlaying ? "pause.fill" : "play.fill").font(.title).foregroundColor(.red)
            }
            Button(intent: NextIntent()) {
                Image(systemName: "forward.fill").font(.title2)
            }
            Button(intent: LikeIntent()) {
                Image(systemName: entry.isLiked ? "heart.fill" : "heart").font(.title2).foregroundColor(.red)
            }
        }
        .buttonStyle(.plain)
        .tint(.primary)
    }

    private var mediumView: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                coverView.frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.title.isEmpty ? "悠悠音乐" : entry.title).font(.headline).lineLimit(2)
                    Text(entry.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            controls
        }
        .padding(14)
    }

    private var smallView: some View {
        VStack(spacing: 8) {
            coverView.frame(width: 48, height: 48)
            Button(intent: PlayPauseIntent()) {
                Image(systemName: entry.isPlaying ? "pause.fill" : "play.fill").font(.title2).foregroundColor(.red)
            }
            .buttonStyle(.plain)
            HStack(spacing: 18) {
                Button(intent: PrevIntent()) { Image(systemName: "backward.fill").font(.title3) }
                Button(intent: NextIntent()) { Image(systemName: "forward.fill").font(.title3) }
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
