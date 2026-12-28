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
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searching = true
        // 1) 命中缓存：立刻出结果，不转圈、不走网络
        if let cached = NetEaseAPI.cachedSearch(q, limit: 30) {
            results = cached
            searched = true
            searching = false
            await verifyAndFilter(cached, for: q)
            return
        }
        // 2) 首次搜索：QQ 与网易云同时跑，谁先返回先显示谁的，全部回来后再合并替换
        var qq: [Track] = []
        var netease: [Track] = []
        await withTaskGroup(of: (Int, [Track]).self) { group in
            group.addTask { (0, await NetEaseAPI.searchQQ(q, limit: 10)) }
            group.addTask { (1, await NetEaseAPI.neteaseSearchTimed(q, offset: 0, limit: 30)) }
            for await (kind, list) in group {
                guard query.trimmingCharacters(in: .whitespacesAndNewlines) == q else {
                    group.cancelAll()
                    return
                }
                if kind == 0 { qq = list } else { netease = list }
                let merged = NetEaseAPI.merge(qq: qq, netease: netease)
                if !merged.isEmpty {
                    results = merged
                    searched = true
                    searching = false
                }
            }
        }
        guard query.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return }
        let merged = NetEaseAPI.merge(qq: qq, netease: netease)
        searched = true
        searching = false
        results = merged
        NetEaseAPI.storeSearchCache(q, limit: 30, values: merged)
        if !merged.isEmpty {
            await verifyAndFilter(merged, for: q)
        }
    }

    private func verifyAndFilter(_ all: [Track], for q: String) async {
        await withTaskGroup(of: (Int, Bool).self) { group in
            var it = all.prefix(24).makeIterator()
            for _ in 0..<8 { if let t = it.next() { group.addTask { await player.verifyOne(t) } } }
            for await (id, good) in group {
                // 用户已经换了关键词：旧搜索的校验结果不能动新结果
                guard query.trimmingCharacters(in: .whitespacesAndNewlines) == q else {
                    group.cancelAll()
                    return
                }
                if !good {
                    withAnimation { results.removeAll { $0.id == id } }
                }
                if let t = it.next() { group.addTask { await player.verifyOne(t) } }
            }
        }
    }
}
