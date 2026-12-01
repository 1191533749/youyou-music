import SwiftUI

struct FMView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var session: Session
    @State private var loading = false
    @State private var error: String?
    @State private var started = false
    @State private var phase: CGFloat = 0
    @State private var breathing = false

    var body: some View {
        NavigationStack {
            ZStack {
                if started {
                    roamingBackground
                }

                VStack(spacing: 16) {
                    if started && player.roaming, let t = player.current {
                        Spacer(minLength: 10)
                        CoverView(url: t.coverURL, size: 250)
                            .shadow(color: .black.opacity(0.25), radius: 24, y: 14)
                            .scaleEffect(breathing ? 1.04 : 0.98)
                            .animation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true), value: breathing)
                        VStack(spacing: 4) {
                            Text(t.name).font(.title3.bold()).lineLimit(1)
                            Text(t.artistText).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                        }

                        HStack(spacing: 34) {
                            Button { player.playNext() } label: {
                                Image(systemName: "hand.thumbsdown")
                                    .font(.title3)
                            }
                            Button { player.playPrevious() } label: {
                                Image(systemName: "backward.fill").font(.title2)
                            }
                            Button { player.toggle() } label: {
                                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 62))
                            }
                            Button { player.playNext() } label: {
                                Image(systemName: "forward.fill").font(.title2)
                            }
                            Button {
                                Task { await session.toggleFavorite(t) }
                            } label: {
                                Image(systemName: session.isFavorite(t) ? "heart.fill" : "heart")
                                    .font(.title3)
                                    .foregroundColor(session.isFavorite(t) ? .red : .primary)
                            }
                        }
                        .foregroundColor(.primary)
                        .padding(.top, 6)

                        Spacer()
                    } else {
                        Spacer()
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 64))
                            .foregroundColor(.red)
                        Text("私人漫游").font(.title2.bold())
                        Text("随机挑一批新音乐，边听边换").foregroundColor(.secondary)
                        Button {
                            Task { await start() }
                        } label: {
                            Text(loading ? "准备中…" : "开始漫游")
                                .padding(.horizontal, 30)
                                .padding(.vertical, 12)
                                .background(Color.red)
                                .foregroundColor(.white)
                                .cornerRadius(22)
                        }
                        .disabled(loading)
                        if let error { Text(error).font(.footnote).foregroundColor(.secondary) }
                        Spacer()
                    }
                }
                .padding(.horizontal, 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .pageBackground()
            .navigationTitle("漫游")
        }
    }

    private var roamingBackground: some View {
        ZStack {
            LinearGradient(colors: [Color.red.opacity(0.10), Color.orange.opacity(0.08), Color.clear],
                           startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(Color.red.opacity(0.18))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: -110 + sin(phase) * 70, y: -240 + cos(phase * 0.8) * 50)
            Circle()
                .fill(Color.orange.opacity(0.16))
                .frame(width: 300, height: 300)
                .blur(radius: 90)
                .offset(x: 130 + cos(phase * 1.3) * 60, y: 40 + sin(phase * 1.1) * 60)
            Circle()
                .fill(Color.pink.opacity(0.14))
                .frame(width: 260, height: 260)
                .blur(radius: 90)
                .offset(x: -40 + sin(phase * 1.7) * 50, y: 300 + cos(phase * 0.9) * 40)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 6).repeatForever(autoreverses: true)) { phase = .pi }
        }
    }

    private func start() async {
        loading = true
        error = nil
        let songs = Array(((try? await NetEaseAPI.newSongs(limit: 100)) ?? []).shuffled().prefix(40))
        loading = false
        if songs.isEmpty {
            error = "取不到漫游歌曲，稍后重试"
            return
        }
        player.prewarmMany(songs, count: 15)
        player.play(songs, startAt: 0, roaming: true)
        withAnimation { started = true }
        breathing = true
    }
}
