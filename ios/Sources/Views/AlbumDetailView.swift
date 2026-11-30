import SwiftUI

struct AlbumDetailView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: PlayerEngine
    let albumId: Int
    let title: String
    @State private var album: AlbumSummary?
    @State private var songs: [Track] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    CoverView(url: album?.coverURL, size: 110)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(album?.name ?? title).font(.title3.bold()).lineLimit(2)
                        Text(album?.artist ?? "").font(.caption).foregroundColor(.secondary)
                        Text("\(songs.count) 首").font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal)

                if !songs.isEmpty {
                    Button {
                        player.play(songs, startAt: 0)
                    } label: {
                        HStack {
                            Image(systemName: "play.fill")
                            Text("播放全部（\(songs.count)）")
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.red)
                        .foregroundColor(.white)
                        .cornerRadius(20)
                    }
                    .padding(.horizontal)
                }

                LazyVStack(spacing: 0) {
                    ForEach(songs) { t in
                        TrackRow(
                            track: t,
                            isCurrent: player.current?.id == t.id,
                            isFavorite: session.isFavorite(t),
                            onToggleFavorite: { Task { await session.toggleFavorite(t) } },
                            onTap: { player.play(songs, startAt: songs.firstIndex(of: t) ?? 0) }
                        )
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                        Divider().padding(.leading, 70)
                    }
                }

                if loading { HStack { Spacer(); ProgressView(); Spacer() }.padding() }
                if let error { Text(error).font(.footnote).foregroundColor(.secondary).padding(.horizontal) }
            }
            .padding(.vertical)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .pageBackground()
        .task { await load() }
    }

    private func load() async {
        loading = true
        do {
            let r = try await NetEaseAPI.albumDetail(albumId)
            album = r.album
            songs = r.songs
            error = songs.isEmpty ? "这张专辑暂时没有可播放的曲目" : nil
        } catch {
            self.error = "加载失败，请稍后再试"
        }
        loading = false
    }
}
