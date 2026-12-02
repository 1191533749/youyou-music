import WidgetKit
import SwiftUI
import UIKit

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let title: String
    let artist: String
    let isPlaying: Bool
    let cover: UIImage?
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), title: "悠悠音乐", artist: "打开 App 播放歌曲", isPlaying: false, cover: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(currentEntry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        // 由 App 在播放状态变化时主动 reload 时间线
        completion(Timeline(entries: [currentEntry()], policy: .never))
    }
    private func currentEntry() -> NowPlayingEntry {
        let s = NowPlayingShared.read()
        var cover: UIImage?
        if let data = s.coverData { cover = UIImage(data: data) }
        return NowPlayingEntry(date: Date(), title: s.title, artist: s.artist, isPlaying: s.isPlaying, cover: cover)
    }
}

struct YouyouWidgetView: View {
    let entry: NowPlayingEntry

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                coverView
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.title.isEmpty ? "悠悠音乐" : entry.title)
                        .font(.headline).foregroundColor(.primary).lineLimit(2)
                    Text(entry.artist)
                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 30) {
                Link(destination: URL(string: "youyou://prev")!) {
                    Image(systemName: "backward.fill").font(.title2).foregroundColor(.primary)
                }
                Link(destination: URL(string: "youyou://playpause")!) {
                    Image(systemName: entry.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title).foregroundColor(.red)
                }
                Link(destination: URL(string: "youyou://next")!) {
                    Image(systemName: "forward.fill").font(.title2).foregroundColor(.primary)
                }
            }
        }
        .padding()
        .background(Color(UIColor.systemBackground))
    }

    private var coverView: some View {
        Group {
            if let c = entry.cover {
                Image(uiImage: c).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.secondary.opacity(0.15)
                    Image(systemName: "music.note").foregroundColor(.secondary)
                }
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12))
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
        .description("显示当前播放歌曲，快捷控制播放")
        .supportedFamilies([.systemMedium, .systemSmall])
    }
}
