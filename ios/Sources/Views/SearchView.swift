import SwiftUI

struct SearchView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: PlayerEngine
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var searched = false
    @State private var searching = false

    var body: some View {
        NavigationStack {
            Group {
                if results.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 40))
                            .foregroundColor(.secondary)
                        Text(searched ? "没有找到「\(query)」" : "搜索歌曲、歌手")
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        Button {
                            player.play(results, startAt: 0)
                        } label: {
                            HStack {
                                Image(systemName: "play.fill")
                                Text("播放全部（\(results.count)）")
                            }
                            .foregroundColor(.orange)
                        }
                        ForEach(results) { t in
                            TrackRow(
                                track: t,
                                isCurrent: player.current?.id == t.id,
                                isFavorite: session.isFavorite(t),
                                onToggleFavorite: { Task { await session.toggleFavorite(t) } },
                                onTap: { player.play(results, startAt: results.firstIndex(of: t) ?? 0) }
                            )
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .pageBackground()
        .navigationTitle("搜索")
            .searchable(text: $query, prompt: "搜索歌曲、歌手")
            .onSubmit(of: .search) { Task { await doSearch() } }
            .overlay { if searching { ProgressView() } }
        }
    }

    private func doSearch() async {
        guard !query.isEmpty else { return }
        searching = true
        do {
            let all = try await NetEaseAPI.search(query)
            // 秒出结果，然后后台逐条校验音源，播不了的自动移除（官网铁律）
            results = all
            searched = true
            searching = false
            await verifyAndFilter(all)
        } catch {
            results = []
            searched = true
            searching = false
        }
    }

    private func verifyAndFilter(_ all: [Track]) async {
        await withTaskGroup(of: (Int, Bool).self) { group in
            var it = all.prefix(24).makeIterator()
            for _ in 0..<8 { if let t = it.next() { group.addTask { await player.verifyOne(t) } } }
            for await (id, good) in group {
                if !good {
                    withAnimation { results.removeAll { $0.id == id } }
                }
                if let t = it.next() { group.addTask { await player.verifyOne(t) } }
            }
        }
    }
}
