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
        // 1) 命中缓存：立刻出结果，不转圈、不走网络（缓存里已过滤过播不了的歌）
        if let cached = NetEaseAPI.cachedSearch(q, limit: 30, namespace: "searchview|") {
            results = cached
            searched = true
            searching = false
            return
        }
        // 2) 首次搜索：QQ 优先。两路同时发起，先展示 QQ 结果，网易云校验通过后才追加在后面
        async let qqTask = NetEaseAPI.searchQQ(q, limit: 40)
        async let neTask = NetEaseAPI.neteaseSearchTimed(q, offset: 0, limit: 30)
        let qq = await qqTask
        guard query.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return }
        if !qq.isEmpty {
            results = qq
            searched = true
            searching = false
        }
        let netease = await neTask
        guard query.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return }
        let playableNE = await filterPlayable(netease, for: q)
        guard query.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return }
        let merged = NetEaseAPI.merge(qq: qq, netease: playableNE)
        searched = true
        searching = false
        results = merged
        if !merged.isEmpty {
            NetEaseAPI.storeSearchCache(q, limit: 30, values: merged, namespace: "searchview|")
        }
    }

    /// 只校验网易云结果，而且校验完才一起显示：QQ 优先展示，任何已显示的歌曲都不会再被动画删掉
    private func filterPlayable(_ list: [Track], for q: String) async -> [Track] {
        let targets = Array(list.prefix(24))
        guard !targets.isEmpty else { return [] }
        var bad = Set<Int>()
        await withTaskGroup(of: (Int, Bool).self) { group in
            var it = targets.makeIterator()
            for _ in 0..<8 { if let t = it.next() { group.addTask { await player.verifyOne(t) } } }
            for await (id, good) in group {
                // 用户已经换了关键词：旧搜索的校验结果不能动新结果
                guard query.trimmingCharacters(in: .whitespacesAndNewlines) == q else {
                    group.cancelAll()
                    return
                }
                if !good { bad.insert(id) }
                if let t = it.next() { group.addTask { await player.verifyOne(t) } }
            }
        }
        guard query.trimmingCharacters(in: .whitespacesAndNewlines) == q else { return [] }
        return list.filter { !bad.contains($0.id) }
    }
}
