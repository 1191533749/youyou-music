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
            // QQ 结果优先展示
            let qq = all.filter { $0.source == "qq" }
            if !qq.isEmpty {
                results = qq
                loading = false
            }
            // 网易云结果先校验，能播的才和 QQ 合并显示，避免出现后又消失
            let netease = all.filter { $0.source != "qq" }
            var bad = Set<Int>()
            let targets = Array(netease.prefix(24))
            await withTaskGroup(of: (Int, Bool).self) { group in
                var it = targets.makeIterator()
                for _ in 0..<8 { if let t = it.next() { group.addTask { await player.verifyOne(t) } } }
                for await (id, good) in group {
                    if !good { bad.insert(id) }
                    if let t = it.next() { group.addTask { await player.verifyOne(t) } }
                }
            }
            results = all.filter { !bad.contains($0.id) }
            loading = false
        }
    }
}
