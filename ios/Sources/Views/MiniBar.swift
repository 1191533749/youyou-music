import SwiftUI

struct MiniBar: View {
    @EnvironmentObject var player: PlayerEngine
    @Binding var showPlayer: Bool

    var body: some View {
        if let t = player.current {
            HStack(spacing: 10) {
                CoverView(url: t.coverURL, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.name).font(.footnote.bold()).lineLimit(1)
                    Text(t.artistText).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Button { player.playPrevious() } label: { Image(systemName: "backward.fill") }
                Button { player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                Button { player.playNext() } label: { Image(systemName: "forward.fill") }
            }
            .font(.system(size: 15))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .contentShape(Capsule())
            .onTapGesture { showPlayer = true }
            .padding(.horizontal, 12)
            .padding(.bottom, 58)
        }
    }
}
