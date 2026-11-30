import SwiftUI

struct PlaylistDetailView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: PlayerEngine
    let playlistId: Int
    let title: String
    @State private var summary: PlaylistSummary?
    @State private var tracks: [Track] = []
    @State private var loading = true
    @State private var error: String?
    @State private var saved = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !tracks.isEmpty {
                    Button {
                        player.play(tracks, startAt: 0)
                    } label: {
                        HStack { Image(systemName: "play.fill"); Text("播放全部（\(tracks.count)）") }
                            .padding(.horizontal, 18).padding(.vertical, 10)
                            .background(Color.red).foregroundColor(.white).cornerRadius(20)
                    }
                    .padding(.horizontal)
                }
                LazyVStack(spacing: 0) {
                    ForEach(tracks) { t in
                        TrackRow(track: t, isCurrent: player.current?.id == t.id, isFavorite: session.isFavorite(t),
                                 onToggleFavorite: { Task { await session.toggleFavorite(t) } },
                                 onTap: { player.play(tracks, startAt: tracks.firstIndex(of: t) ?? 0) })
                        .padding(.horizontal).padding(.vertical, 8)
                        Divider().padding(.leading, 70)
                    }
                }
                if loading { HStack { Spacer(); ProgressView(); Spacer() }.padding() }
                if let error { Text(error).font(.footnote).foregroundColor(.secondary).padding(.horizontal) }
            }
            .padding(.vertical)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    let p = SavedPlaylist(id: playlistId,
                                          name: summary?.name ?? title,
                                          cover: summary?.coverURL ?? tracks.first?.coverURL,
                                          count: tracks.count)
                    PlaylistStore.toggle(p)
                    saved = PlaylistStore.isSaved(playlistId)
                } label: {
                    Image(systemName: saved ? "heart.fill" : "heart")
                        .foregroundColor(saved ? .red : .primary)
                }
            }
        }
        .onAppear { saved = PlaylistStore.isSaved(playlistId) }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .pageBackground()
        .task { await load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                if let cover = summary?.coverURL ?? tracks.first?.coverURL, let u = URL(string: cover) {
                    AsyncImage(url: u) { phase in
                        if case .success(let img) = phase { img.resizable().scaledToFill() }
                        else { Color.secondary.opacity(0.15) }
                    }
                    .frame(height: 220)
                    .frame(maxWidth: .infinity)
                    .clipped()
                } else {
                    Rectangle().fill(Color.secondary.opacity(0.15)).frame(height: 220)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary?.name ?? title).font(.title2.bold()).foregroundColor(.white).lineLimit(2)
                    Text("\(tracks.count) 首").font(.caption).foregroundColor(.white.opacity(0.8))
                }
                .padding(14)
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .padding(.horizontal)
    }

    private func load() async {
        loading = true
        do {
            let r = try await NetEaseAPI.playlistDetail(playlistId)
            summary = r.summary
            tracks = r.tracks
            error = tracks.isEmpty ? "这个歌单暂时没有可播放的曲目" : nil
        } catch {
            self.error = "加载失败，请稍后再试"
        }
        loading = false
    }
}
