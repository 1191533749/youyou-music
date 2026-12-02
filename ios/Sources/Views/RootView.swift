import SwiftUI
import WidgetKit
import UIKit

struct RootView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: PlayerEngine
    @State private var showPlayer = false
    @State private var tab = 0
    @State private var update: UpdateInfo?
    @State private var neteasePlaylistLink: NeteasePlaylistDeepLink?
    @State private var youPlaylistLink: YouPlaylistDeepLink?
    @AppStorage("fx.bgColor") private var bgColor = "#FFFFFF"
    @AppStorage("fx.autoplay") private var autoplay = true
    @Environment(\.colorScheme) private var scheme

    private var pageBackground: Color {
        scheme == .dark ? Color.clear : Color(hex: bgColor)
    }

    var body: some View {
        Group {
            if session.isLoggedIn {
                ZStack(alignment: .bottom) {
                    TabView(selection: $tab) {
                        HomeView()
                            .background(pageBackground.ignoresSafeArea())
                            .tabItem { Label("推荐", systemImage: "house.fill") }
                            .tag(0)
                        ExploreView()
                            .background(pageBackground.ignoresSafeArea())
                            .tabItem { Label("精选", systemImage: "square.grid.2x2.fill") }
                            .tag(1)
                        FMView()
                            .background(pageBackground.ignoresSafeArea())
                            .tabItem { Label("漫游", systemImage: "dot.radiowaves.left.and.right") }
                            .tag(2)
                        MyView()
                            .background(pageBackground.ignoresSafeArea())
                            .tabItem { Label("我的", systemImage: "person.fill") }
                            .tag(3)
                    }
                    .tint(.red)
                    if !session.hideMiniBar && tab != 3 {
                        MiniBar(showPlayer: $showPlayer)
                    }
                }
                .fullScreenCover(isPresented: $showPlayer) {
                    NowPlayingView(onClose: { showPlayer = false })
                        .environmentObject(session)
                        .environmentObject(player)
                        .interactiveDismissDisabled(true)
                }
            } else {
                LoginView()
            }
        }
        .background(pageBackground.ignoresSafeArea())
        .onOpenURL { url in
            handleDeepLink(url)
        }
        .onChange(of: player.current?.id) { _ in
            guard let t = player.current, let token = session.token else { return }
            Task { await SocialAPI.logPlay(token: token, name: t.name, artist: t.artistText) }
        }
        .onChange(of: tab) { _ in
            // 切换底部页面时，让各页面收起搜索框（推荐页据此清空输入框）
            NotificationCenter.default.post(name: Notification.Name("yy.tabChanged"), object: nil)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task {
                await CommentAPI.flushPending(token: session.token)
                // 回到前台重新拉一次推送配置：后台改完保存，用户切回 App 就生效
                await PushManager.shared.refresh(token: session.token)
            }
        }
        .task(id: session.token) {
            await PushManager.shared.refresh(token: session.token)
        }
        .task {
            // 前台每 20 秒轮询一次推送配置：后台改完保存，App 开着也能在 20 秒内弹出
            while !Task.isCancelled {
                await PushManager.shared.refresh(token: session.token)
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("yy.widgetCommand"))) { note in
            if let cmd = note.object as? String { handleWidgetCommand(cmd) }
        }
        .onChange(of: player.current?.id) { _ in refreshWidgetLiked() }
        .onChange(of: session.favorites) { _ in refreshWidgetLiked() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("yy.openLink"))) { note in
            if let link = note.object as? String { openDeepLink(link) }
        }
        .sheet(item: $neteasePlaylistLink) { link in
            NavigationStack {
                PlaylistDetailView(playlistId: link.id, title: link.title)
            }
        }
        .sheet(item: $youPlaylistLink) { link in
            NavigationStack {
                YouyouPlaylistDetailView(playlistId: link.id, name: link.name)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { youPlaylistLink = nil }
                        }
                    }
            }
        }
        .task {
            Notify.remindLater()
            runPendingWidgetCommand()
            await CommentAPI.flushPending(token: session.token)
            try? await Task.sleep(nanoseconds: 900_000_000)
            await autoPlayIfNeeded()
            let auto = (UserDefaults.standard.object(forKey: "fx.autoUpdate") as? Bool) ?? true
            if auto { update = await UpdateChecker.check() }
        }
        .sheet(item: $update) { UpdateSheet(info: $0) }
        .alert("账户已被封禁", isPresented: Binding(
            get: { session.banMessage != nil },
            set: { if !$0 { session.banMessage = nil } }
        )) {
            Button("我知道了") { session.banMessage = nil }
        } message: {
            Text(session.banMessage ?? "您的账户已被封禁，请联系管理员解封（QQ 1191533749）")
        }
    }

    private func autoPlayIfNeeded() async {
        guard autoplay, player.current == nil, session.isLoggedIn else { return }
        guard let songs = try? await NetEaseAPI.newSongs(limit: 20), !songs.isEmpty else { return }
        player.play(songs.shuffled(), startAt: 0, roaming: false)
    }

    /// 小组件按钮命令：播放暂停/上一首/下一首/喜欢
    private func handleWidgetCommand(_ cmd: String) {
        switch cmd {
        case "playpause": player.toggle()
        case "next": player.playNext()
        case "prev": player.playPrevious()
        case "like":
            if let t = player.current { Task { await session.toggleFavorite(t) } }
        default: break
        }
    }

    /// App 冷启动被小组件唤起时，补执行落盘的命令
    private func runPendingWidgetCommand() {
        let d = UserDefaults.standard
        guard let cmd = d.string(forKey: "yy.pendingWidgetCmd"), !cmd.isEmpty else { return }
        d.removeObject(forKey: "yy.pendingWidgetCmd")
        handleWidgetCommand(cmd)
    }

    private func refreshWidgetLiked() {
        guard let t = player.current else { NowPlayingShared.writeLiked(false); return }
        NowPlayingShared.writeLiked(session.isFavorite(t))
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "youyou" else { return }
        openDeepLink(url.absoluteString)
    }

    /// 支持 youyou://track/<网易云id>、youyou://qq/<songmid>?name=&artist=、
    /// youyou://playlist/<网易云歌单id>、youyou://youplaylist/<自建歌单id>?name=
    private func openDeepLink(_ link: String) {
        guard let url = URL(string: link), url.scheme == "youyou" else { return }
        let host = url.host ?? (url.path.split(separator: "/").first.map(String.init) ?? "")
        let parts = url.path.split(separator: "/").map(String.init)
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func qv(_ name: String) -> String {
            q.first(where: { $0.name == name })?.value?.removingPercentEncoding ?? ""
        }
        let last = parts.last ?? ""
        // 桌面小组件控制：播放/暂停/上一首/下一首
        if host == "playpause" { player.toggle(); return }
        if host == "play" { if !player.isPlaying { player.toggle() }; return }
        if host == "pause" { if player.isPlaying { player.toggle() }; return }
        if host == "next" { player.playNext(); return }
        if host == "prev" { player.playPrevious(); return }
        if let id = Int(last), host == "track" || host.isEmpty {
            Task {
                if let t = try? await NetEaseAPI.songDetail(id) {
                    player.play([t], startAt: 0)
                    showPlayer = true
                }
            }
            return
        }
        if host == "qq" {
            let mid = last
            guard !mid.isEmpty else { return }
            var name = qv("name")
            var artist = qv("artist")
            var cover: String? = nil
            Task {
                // 用搜索接口补齐封面和歌手（弹窗点开后播放页要有封面）
                if !name.isEmpty {
                    let q = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
                    if let d = try? await YouyouAPI.request("/search/qq?q=" + q + "&limit=6"),
                       let items = d["items"] as? [[String: Any]] {
                        let hit = items.first(where: { ($0["songmid"] as? String) == mid }) ?? items.first
                        if let hit {
                            if let c = hit["cover"] as? String, !c.isEmpty { cover = c }
                            if artist.isEmpty { artist = hit["artist"] as? String ?? "" }
                            if name.isEmpty { name = hit["name"] as? String ?? "" }
                        }
                    }
                }
                var h = 5381
                for b in mid.utf8 { h = (h &* 33) &+ Int(b) }
                let track = Track(id: -abs(h % 1_000_000_000) - 1,
                                  name: name.isEmpty ? "QQ 音乐" : name,
                                  artists: [artist.isEmpty ? "未知歌手" : artist],
                                  album: "",
                                  coverURL: cover,
                                  durationMs: 0,
                                  source: "qq",
                                  sourceId: mid)
                player.play([track], startAt: 0)
                showPlayer = true
            }
            return
        }
        if host == "playlist", let id = Int(last) {
            neteasePlaylistLink = NeteasePlaylistDeepLink(id: id, title: "歌单")
            return
        }
        if host == "youplaylist", let id = Int(last) {
            youPlaylistLink = YouPlaylistDeepLink(id: id, name: qv("name").isEmpty ? "我的歌单" : qv("name"))
            return
        }
    }
}


struct NeteasePlaylistDeepLink: Identifiable {
    let id: Int
    let title: String
}

struct YouPlaylistDeepLink: Identifiable {
    let id: Int
    let name: String
}
