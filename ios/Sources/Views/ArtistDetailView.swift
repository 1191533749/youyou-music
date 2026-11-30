import SwiftUI

struct ArtistDetailView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: PlayerEngine
    let artistId: Int
    let title: String
    @State private var artist: ArtistSummary?
    @State private var songs: [Track] = []
    @State private var loading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    if let p = artist?.picURL, let u = URL(string: p) {
                        AsyncImage(url: u) { phase in
                            if case .success(let img) = phase { img.resizable().scaledToFill() }
                            else { Color.secondary.opacity(0.15) }
                        }
                        .frame(width: 84, height: 84)
                        .clipShape(Circle())
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(artist?.name ?? title).font(.title3.bold())
                        Text("热门 \(songs.count) 首").font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal)

                if !songs.isEmpty {
                    Button {
                        player.play(songs, startAt: 0)
                    } label: {
                        HStack { Image(systemName: "play.fill"); Text("播放全部（\(songs.count)）") }
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(Color.red).foregroundColor(.white).cornerRadius(20)
                    }
                    .padding(.horizontal)
                }

                LazyVStack(spacing: 0) {
                    ForEach(songs) { t in
                        TrackRow(track: t, isCurrent: player.current?.id == t.id, isFavorite: session.isFavorite(t),
                                 onToggleFavorite: { Task { await session.toggleFavorite(t) } },
                                 onTap: { player.play(songs, startAt: songs.firstIndex(of: t) ?? 0) })
                        .padding(.horizontal).padding(.vertical, 8)
                        Divider().padding(.leading, 70)
                    }
                }

                if loading { HStack { Spacer(); ProgressView(); Spacer() }.padding() }
            }
            .padding(.vertical)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .pageBackground()
        .task {
            if let r = try? await NetEaseAPI.artistDetail(artistId) {
                artist = r.artist
                songs = r.songs
            }
            loading = false
        }
    }
}
