import SwiftUI

struct HomeView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: PlayerEngine
    @State private var boards: [PlaylistSummary] = []
    @State private var albums: [AlbumSummary] = []
    @State private var guess: [Track] = []
    @State private var artists: [ArtistSummary] = []
    @State private var recommend: [PlaylistSummary] = []
    @State private var loading = true
    @State private var showSearch = false
    @State private var query = ""
    @State private var results: [Track] = []
    @State private var searching = false
    @State private var goResults = false
    @State private var page = 0
    /// 轮播封面（自动换新：每 30 秒换一组 6 张，候选池用完自动再拉一批）
    @State private var carouselCovers: [String] = []
    @State private var coverPool: [String] = []
    @State private var recentCovers: [String] = []
    @State private var coverRefreshing = false
    @State private var qishui: [QishuiTrack] = []

    private let themes: [(image: String, title: String, sub: String, keyword: String)] = [
        ("cover_sad", "伤感夜雨", "那些听哭过的歌", "伤感"),
        ("cover_star", "星空独白", "深夜循环 · 一个人的宇宙", "深夜"),
        ("cover_girl", "女孩心事", "甜妹与晚风", "女声"),
        ("cover_cat", "少女与猫", "软软的午后", "甜歌"),
        ("cover_boy", "少年热血", "冲就完事", "热血"),
        ("cover_neon", "城市霓虹", "夜行 · 霓虹与心跳", "夜店")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .center) {
                        Text("推荐").font(.system(size: 34, weight: .bold))
                        Spacer()
                        if showSearch {
                            HStack(spacing: 6) {
                                Image(systemName: "magnifyingglass")
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                                TextField("搜索歌曲、歌手", text: $query)
                                    .textFieldStyle(.plain)
                                    .submitLabel(.search)
                                    .frame(width: 210)
                                    .onSubmit {
                                        let q = query.trimmingCharacters(in: .whitespaces)
                                        if !q.isEmpty { goResults = true }
                                    }
                                Button {
                                    showSearch = false
                                    query = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.footnote)
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1))
                            .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
                            .transition(.scale.combined(with: .opacity))
                        } else {
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { showSearch = true }
                            } label: {
                                Image(systemName: "magnifyingglass")
                                    .font(.title3)
                                    .frame(width: 38, height: 38)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                        }
                    }
                    .padding(.horizontal)

                    TabView(selection: $page) {
                        ForEach(Array(themes.enumerated()), id: \.offset) { i, t in
                            Button {
                                playTheme(t.keyword)
                            } label: {
                                ZStack(alignment: .bottomLeading) {
                                    if i < carouselCovers.count, !carouselCovers[i].isEmpty {
                                        RemoteImage(url: carouselCovers[i],
                                                    fallback: AnyView(Image(t.image).resizable().scaledToFill()))
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    } else {
                                        Image(t.image)
                                            .resizable()
                                            .scaledToFill()
                                    }
                                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                            .tag(i)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .always))
                    .frame(height: 195)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal)
                    .task {
                        while !Task.isCancelled {
                            try? await Task.sleep(nanoseconds: 4_000_000_000)
                            withAnimation(.easeInOut) { page = (page + 1) % themes.count }
                        }
                    }
                    .task {
                        // 封面自动换新：首次立马拉一批；之后每 30 秒换一组，池子用完自动再拉新
                        await rotateCovers(forceFetch: carouselCovers.isEmpty)
                        while !Task.isCancelled {
                            try? await Task.sleep(nanoseconds: 30_000_000_000)
                            if Task.isCancelled { break }
                            await rotateCovers()
                        }
                    }

                    if !recommend.isEmpty {
                        section("推荐歌单") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(recommend) { p in
                                        NavigationLink { PlaylistDetailView(playlistId: p.id, title: p.name) } label: {
                                            VStack(alignment: .leading, spacing: 5) {
                                                CoverView(url: p.coverURL, size: 132)
                                                    .overlay(alignment: .topTrailing) {
                                                        if !p.playCountText.isEmpty {
                                                            HStack(spacing: 3) {
                                                                Image(systemName: "play.fill").font(.system(size: 8))
                                                                Text(p.playCountText).font(.caption2)
                                                            }
                                                            .foregroundColor(.white)
                                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                                            .background(.black.opacity(0.4))
                                                            .cornerRadius(8).padding(6)
                                                        }
                                                    }
                                                Text(p.name).font(.footnote).lineLimit(2).frame(width: 132, alignment: .leading)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }

                    if !qishui.isEmpty {
                        section("热门音乐") {
                            HStack {
                                Spacer()
                                Button {
                                    Task { await loadQishui() }
                                } label: {
                                    Text("换一批").font(.caption2)
                                }
                            }
                            .padding(.horizontal)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(qishui.prefix(12)) { t in
                                        Button {
                                            player.play(qishui.map(\.asTrack), startAt: qishui.firstIndex(of: t) ?? 0)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 5) {
                                                CoverView(url: t.cover, size: 118)
                                                Text(t.name).font(.caption2).lineLimit(1).frame(width: 118, alignment: .leading)
                                                Text(t.artist).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1).frame(width: 118, alignment: .leading)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }

                    if !guess.isEmpty {
                        section("猜你喜欢") {
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                                ForEach(Array(guess.prefix(9).enumerated()), id: \.element.id) { i, t in
                                    Button {
                                        player.play(guess, startAt: i)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Color.clear
                                                .aspectRatio(1, contentMode: .fit)
                                                .overlay(
                                                    AsyncImage(url: URL(string: t.coverURL ?? "")) { phase in
                                                        if case .success(let img) = phase {
                                                            img.resizable().scaledToFill()
                                                        } else {
                                                            Color.secondary.opacity(0.15)
                                                        }
                                                    }
                                                )
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                            Text(t.name).font(.caption2).lineLimit(1)
                                            Text(t.artistText).font(.system(size: 10)).foregroundColor(.secondary).lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal)
                        }
                    }

                    if !artists.isEmpty {
                        section("推荐歌手") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 18) {
                                    ForEach(artists) { a in
                                        NavigationLink { ArtistDetailView(artistId: a.id, title: a.name) } label: {
                                            VStack(spacing: 6) {
                                                if let p = a.picURL, let u = URL(string: p) {
                                                    AsyncImage(url: u) { phase in
                                                        if case .success(let img) = phase { img.resizable().scaledToFill() }
                                                        else { Color.secondary.opacity(0.15) }
                                                    }
                                                    .frame(width: 72, height: 72).clipShape(Circle())
                                                } else {
                                                    Circle().fill(Color.secondary.opacity(0.15)).frame(width: 72, height: 72)
                                                }
                                                Text(a.name).font(.caption).lineLimit(1).frame(width: 76)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }

                    if !boards.isEmpty {
                        section("排行榜") {
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                                ForEach(boards.prefix(4)) { p in
                                    NavigationLink { PlaylistDetailView(playlistId: p.id, title: p.name) } label: {
                                        BoardRow(playlist: p)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal)
                        }
                    }

                    if loading { HStack { Spacer(); ProgressView(); Spacer() }.padding() }
                }
                .padding(.top, 8)
                .padding(.bottom, 110)
            }
            .navigationBarTitleDisplayMode(.inline)
            .pageBackground()
            .toolbar {}
            .navigationDestination(isPresented: $goResults) { SearchResultsView(query: query) }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("yy.tabChanged"))) { _ in
                // 切到别的页面：收起搜索框、清空输入、退出搜索结果页（回到推荐页）
                showSearch = false
                query = ""
                goResults = false
            }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func runSearch() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { results = []; return }
        searching = true
        results = (try? await NetEaseAPI.search(q, limit: 30)) ?? []
        searching = false
    }

    private func playTheme(_ keyword: String) {
        Task {
            let songs = (try? await NetEaseAPI.search(keyword, limit: 30)) ?? []
            if !songs.isEmpty { player.play(songs, startAt: 0) }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold()).padding(.horizontal)
            content()
        }
    }

    // MARK: - 轮播封面自动换新

    private static let coverCategories = [
        "华语", "流行", "摇滚", "民谣", "说唱", "电子", "轻音乐", "欧美", "日语", "韩语",
        "粤语", "伤感", "治愈", "夜店", "怀旧", "清新", "二次元", "影视", "古典", "爵士"
    ]

    /// 拉一批新封面：个性化推荐歌单 + 随机两个分类的热门歌单，去重后打乱
    private func fetchCoverBatch() async -> [String] {
        var urls: [String] = []
        if let pl = try? await NetEaseAPI.personalizedPlaylists(limit: 40) {
            urls += pl.compactMap { $0.coverURL }
        }
        for cat in Self.coverCategories.shuffled().prefix(2) {
            if let more = try? await NetEaseAPI.playlistsByCategory(cat, limit: 30) {
                urls += more.compactMap { $0.coverURL }
            }
        }
        if urls.isEmpty,
           let hq = try? await NetEaseAPI.highQuality(cat: "全部", offset: Int.random(in: 0..<120), limit: 30) {
            urls += hq.compactMap { $0.coverURL }
        }
        var seen = Set<String>()
        return urls.shuffled().filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// 换一组 6 张新封面（不重复最近展示过的）；候选池不够时先去拉一批新的
    private func rotateCovers(forceFetch: Bool = false) async {
        if coverRefreshing { return }
        coverRefreshing = true
        defer { coverRefreshing = false }

        let validPool = coverPool.filter { !$0.isEmpty }
        if forceFetch || validPool.count < 6 {
            let batch = await fetchCoverBatch()
            var merged = batch + validPool
            var seen = Set<String>()
            merged = merged.filter { !$0.isEmpty && seen.insert($0).inserted }
            let recent = Set(carouselCovers + recentCovers)
            var fresh = merged.filter { !recent.contains($0) }
            // 实在没有没看过的（接口返回的还是老数据）才允许复用
            if fresh.count < 6 { fresh = merged }
            coverPool = fresh
        } else {
            coverPool = validPool
        }

        // 已经是完整一组 6 张时，拉不到足够新封面就保持现状，不混入内置图
        if coverPool.count < 6 && carouselCovers.count >= 6 { return }
        guard !coverPool.isEmpty else { return }
        let n = min(6, coverPool.count)
        let next = Array(coverPool.prefix(n))
        coverPool.removeFirst(n)
        recentCovers = Array((recentCovers + carouselCovers + next).suffix(60))
        withAnimation(.easeInOut(duration: 0.45)) {
            carouselCovers = next
            page = 0
        }
    }

    private func load() async {
        loading = true
        async let a = NetEaseAPI.toplist()
        async let b = NetEaseAPI.newAlbums()
        async let c = NetEaseAPI.topArtists()
        async let f = NetEaseAPI.personalizedPlaylists(limit: 30)
        if let v = try? await a, !v.isEmpty { boards = v }
        if let v = try? await b, !v.isEmpty { albums = v }
        if let v = try? await c, !v.isEmpty { artists = v }
        if let v = try? await f, !v.isEmpty { recommend = v.shuffled() }
        if let g = try? await NetEaseAPI.newSongs(limit: 60), !g.isEmpty {
            guess = Array(g.shuffled().prefix(18))
        }
        // 汽水音乐推荐（服务端只给能整首播放的）
        await loadQishui()
        // 推荐歌单：验证里面前两首真能播，播不了的歌单不展示
        await filterPlayableRecommend()
        // 预取猜你喜欢前 12 首，点歌即播
        if !guess.isEmpty { player.prewarmMany(guess, count: 12) }
        loading = false
    }

    /// 只保留“里面歌曲能播”的推荐歌单（并发校验前 8 个）
    private func filterPlayableRecommend() async {
        guard let token = session.token, !recommend.isEmpty else { return }
        let candidates = Array(recommend.prefix(8))
        var good: [PlaylistSummary] = []
        await withTaskGroup(of: PlaylistSummary?.self) { group in
            for p in candidates {
                group.addTask { await Self.playlistPlayable(p, token: token) }
            }
            for await r in group {
                if let r { good.append(r) }
            }
        }
        await MainActor.run { self.recommend = good }
    }

    private static func playlistPlayable(_ p: PlaylistSummary, token: String) async -> PlaylistSummary? {
        guard let res = try? await NetEaseAPI.playlistDetail(p.id) else { return nil }
        for t in res.tracks.prefix(2) {
            let path = "/auth/stream-token?id=\(t.id)&fast=1"
            if let d = try? await YouyouAPI.request(path, token: token, timeout: 7), (d["ok"] as? Bool) == true {
                return p
            }
        }
        return nil
    }

    private func loadQishui() async {
        guard let token = session.token else { return }
        if let d = try? await YouyouAPI.request("/auth/qishui/feed?count=8", token: token),
           let items = d["items"] as? [[String: Any]] {
            let list: [QishuiTrack] = items.compactMap { it in
                guard let id = it["id"] as? String, let name = it["name"] as? String, !name.isEmpty else { return nil }
                let cover = (it["cover"] as? String) ?? ""
                return QishuiTrack(id: id,
                                   name: name,
                                   artist: it["artist"] as? String ?? "",
                                   album: it["album"] as? String ?? "",
                                   cover: cover.isEmpty ? nil : cover,
                                   durationMs: (it["duration"] as? NSNumber)?.intValue ?? 0,
                                   playlist: it["playlist"] as? String ?? "")
            }
            await MainActor.run { self.qishui = list }
            if !list.isEmpty { player.prewarmMany(list.map(\.asTrack), count: 6) }
        }
    }
}

struct BoardRow: View {
    let playlist: PlaylistSummary
    var body: some View {
        HStack(spacing: 10) {
            CoverView(url: playlist.coverURL, size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(playlist.name).font(.subheadline.bold()).lineLimit(1)
                Text("定期更新").font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
        }
    }
}

struct AlbumCard: View {
    let album: AlbumSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverView(url: album.coverURL, size: 132)
            Text(album.name).font(.footnote).lineLimit(1).frame(width: 132, alignment: .leading)
            Text(album.artist).font(.caption2).foregroundColor(.secondary).lineLimit(1).frame(width: 132, alignment: .leading)
        }
    }
}

struct CoverCard: View {
    let playlist: PlaylistSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverView(url: playlist.coverURL, size: 132)
                .overlay(alignment: .topTrailing) {
                    if !playlist.playCountText.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "play.fill").font(.system(size: 8))
                            Text(playlist.playCountText).font(.caption2)
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.4))
                        .cornerRadius(8).padding(6)
                    }
                }
            Text(playlist.name).font(.footnote).lineLimit(2).frame(width: 132, alignment: .leading)
        }
    }
}
