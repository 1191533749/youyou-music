import SwiftUI

struct SearchResultsView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var session: Session
    let query: String
    @State private var results: [Track] = []
    @State private var loading = true

    var body: some View {
        List {
            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
            if !loading && results.isEmpty {
                Text("没有找到「\(query)」相关的歌").font(.footnote).foregroundColor(.secondary)
            }
            ForEach(results) { t in
                TrackRow(track: t, isCurrent: player.current?.id == t.id,
                         isFavorite: session.isFavorite(t),
                         onToggleFavorite: { Task { await session.toggleFavorite(t) } },
                         onTap: { player.play(results, startAt: results.firstIndex(of: t) ?? 0) })
            }
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle("搜索：\(query)")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let all = (try? await NetEaseAPI.search(query, limit: 40)) ?? []
            results = all
            loading = false
            // 后台逐条校验，播不了的自动移除（官网铁律）
            await withTaskGroup(of: (Int, Bool).self) { group in
                var it = all.prefix(24).makeIterator()
                for _ in 0..<8 { if let t = it.next() { group.addTask { await player.verifyOne(t) } } }
                for await (id, good) in group {
                    if !good { withAnimation { results.removeAll { $0.id == id } } }
                    if let t = it.next() { group.addTask { await player.verifyOne(t) } }
                }
            }
        }
    }
}
