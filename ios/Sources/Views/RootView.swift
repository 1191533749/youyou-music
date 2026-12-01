import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: PlayerEngine
    @State private var showPlayer = false
    @State private var tab = 0
    @State private var update: UpdateInfo?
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
            Task { await CommentAPI.flushPending(token: session.token) }
        }
        .task {
            Notify.remindLater()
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

    private func handleDeepLink(_ url: URL) {
        // youyou://track/<neteaseId>
        guard url.scheme == "youyou" else { return }
        let parts = url.path.split(separator: "/").map(String.init)
        guard let idStr = parts.last, let id = Int(idStr) else { return }
        Task {
            if let t = try? await NetEaseAPI.songDetail(id) {
                player.play([t], startAt: 0)
                showPlayer = true
            }
        }
    }
}
