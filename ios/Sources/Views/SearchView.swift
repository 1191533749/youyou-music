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
        // 1) QQ 曲库通常最快，先秒出结果，用户不用干等
        let quick = await NetEaseAPI.searchQQ(query, limit: 12)
        if !quick.isEmpty {
            results = quick
            searched = true
        }
        // 2) 再合并网易云结果（最多等 1.8 秒），到了就替换
        let all = try? await NetEaseAPI.search(query)
        if let all, !all.isEmpty {
            results = all
        } else if quick.isEmpty {
            results = []
        }
        searched = true
        searching = false
        if let all, !all.isEmpty {
            await verifyAndFilter(all)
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
