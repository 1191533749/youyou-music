import Foundation
import SwiftUI

@MainActor
final class Session: ObservableObject {
    @Published var token: String?
    @Published var profile: UserProfile?
    @Published var favorites: [FavoriteRef] = []
    @Published var playlists: [YouyouPlaylist] = []
    @Published var busy = false
    @Published var error: String?
    @Published var banMessage: String?
    @Published var hideMiniBar = false

    private let tokenKey = "youyou.token"
    private let profileKey = "youyou.profile"
    private let favoritesKey = "youyou.favorites.cache"
    private let playlistsKey = "youyou.playlists.cache"

    var isLoggedIn: Bool { token != nil && profile != nil }

    init() {
        token = UserDefaults.standard.string(forKey: tokenKey)
        YouyouAPI.authToken = token
        PlaylistStore.token = token
        if let d = UserDefaults.standard.data(forKey: profileKey),
           let p = try? JSONDecoder().decode(UserProfile.self, from: d) {
            profile = p
        }
        // 本地缓存：启动/断网时也能看到上次的收藏与歌单
        if let d = UserDefaults.standard.data(forKey: favoritesKey),
           let f = try? JSONDecoder().decode([FavoriteRef].self, from: d) {
            favorites = f
        }
        if let d = UserDefaults.standard.data(forKey: playlistsKey),
           let p = try? JSONDecoder().decode([YouyouPlaylist].self, from: d) {
            playlists = p
        }
    }

    func sendCode(_ email: String) async throws -> Int {
        try await YouyouAPI.sendCode(email)
    }

    func login(_ email: String, _ code: String) async {
        busy = true; defer { busy = false }
        do {
            let (tok, prof) = try await YouyouAPI.verify(email, code)
            token = tok
            YouyouAPI.authToken = tok
            PlaylistStore.token = tok
            profile = prof
            UserDefaults.standard.set(tok, forKey: tokenKey)
            if let d = try? JSONEncoder().encode(prof) { UserDefaults.standard.set(d, forKey: profileKey) }
            await refresh()
        } catch {
            let msg = error.localizedDescription
            self.error = msg
            if msg.contains("封禁") {
                banMessage = "您的账户已被封禁，请联系管理员解封（QQ 1191533749）"
            }
        }
    }

    /// 三个模块各自独立刷新：一个接口抖动不影响其它数据，失败时保留上一次成功的数据
    func refresh() async {
        guard let token else { return }
        async let p: Void = refreshProfile(token)
        async let f: Void = refreshFavorites(token)
        async let l: Void = refreshPlaylists(token)
        _ = await (p, f, l)
    }

    private func refreshProfile(_ token: String) async {
        do {
            let p = try await YouyouAPI.me(token: token)
            profile = p
            if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: profileKey) }
        } catch {
            handleError(error)
        }
    }

    private func refreshFavorites(_ token: String) async {
        do {
            favorites = try await YouyouAPI.favorites(token: token)
            saveFavoritesCache()
        } catch {
            handleError(error)
        }
    }

    private func refreshPlaylists(_ token: String) async {
        do {
            playlists = try await YouyouAPI.playlists(token: token)
            savePlaylistsCache()
        } catch {
            handleError(error)
        }
    }

    private func saveFavoritesCache() {
        if let d = try? JSONEncoder().encode(favorites) { UserDefaults.standard.set(d, forKey: favoritesKey) }
    }

    private func savePlaylistsCache() {
        if let d = try? JSONEncoder().encode(playlists) { UserDefaults.standard.set(d, forKey: playlistsKey) }
    }

    private func handleError(_ error: Error) {
        let msg = error.localizedDescription
        if msg.contains("封禁") {
            Task { await logout() }
            banMessage = "您的账户已被封禁，请联系管理员解封（QQ 1191533749）"
            return
        }
        let ns = error as NSError
        if ns.domain == "youyou" && ns.code == 401 {
            // 令牌失效：清掉登录态，让用户重新登录
            Task { await logout() }
            return
        }
        self.error = msg
    }

    func toggleFavorite(_ track: Track) async {
        guard let token else { return }
        let ref = FavoriteRef(
            key: "\(track.source):\(track.sourceId)",
            source: track.source,
            sourceId: track.sourceId,
            name: track.name,
            artist: track.artistText,
            album: track.album,
            cover: track.coverURL,
            durationMs: track.durationMs
        )
        let like = !isFavorite(track)
        // 立即更新界面
        if like {
            favorites.insert(ref, at: 0)
        } else {
            favorites.removeAll { $0.key == ref.key }
        }
        saveFavoritesCache()
        do {
            try await YouyouAPI.setFavorite(token: token, item: ref, like: like)
            // 服务端已确认写入成功：之后拉列表失败也绝不回滚
            if let server = try? await YouyouAPI.favorites(token: token) {
                favorites = server
                saveFavoritesCache()
            }
        } catch {
            let ns = error as NSError
            let rejected = ns.domain == "youyou" && (400...499).contains(ns.code)
            if rejected {
                // 服务端明确拒绝才回滚
                if like {
                    favorites.removeAll { $0.key == ref.key }
                } else {
                    favorites.insert(ref, at: 0)
                }
                saveFavoritesCache()
            } else {
                // 网络结果不确定：保留当前状态，几秒后与服务端对账
                Task {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    await self.refreshFavorites(token)
                }
            }
            self.error = error.localizedDescription
        }
    }

    func isFavorite(_ track: Track) -> Bool {
        favorites.contains { $0.source == track.source && $0.sourceId == track.sourceId }
    }

    func isFavorite(_ ref: FavoriteRef) -> Bool {
        favorites.contains { $0.key == ref.key }
    }

    func removeFavorite(_ ref: FavoriteRef) async {
        guard let token else { return }
        favorites.removeAll { $0.key == ref.key }
        saveFavoritesCache()
        do {
            try await YouyouAPI.setFavorite(token: token, item: ref, like: false)
            if let server = try? await YouyouAPI.favorites(token: token) {
                favorites = server
                saveFavoritesCache()
            }
        } catch {
            self.error = error.localizedDescription
            Task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                await self.refreshFavorites(token)
            }
        }
    }

    func createPlaylist(_ name: String) async {
        guard let token else { return }
        do {
            try await YouyouAPI.createPlaylist(token: token, name: name)
            await refreshPlaylists(token)
        } catch { self.error = error.localizedDescription }
    }

    func deletePlaylist(_ id: Int) async {
        guard let token else { return }
        do {
            try await YouyouAPI.deletePlaylist(token: token, id: id)
            await refreshPlaylists(token)
        } catch { self.error = error.localizedDescription }
    }

    func deleteAccount(mode: String) async -> Bool {
        guard let token else { return false }
        do {
            try await YouyouAPI.deleteAccount(token: token, mode: mode)
            await logout()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func logout() async {
        let oldToken = token
        // 立即清本地状态退出（不等待网络）
        token = nil
        profile = nil
        favorites = []
        playlists = []
        UserDefaults.standard.removeObject(forKey: tokenKey)
        UserDefaults.standard.removeObject(forKey: profileKey)
        UserDefaults.standard.removeObject(forKey: favoritesKey)
        UserDefaults.standard.removeObject(forKey: playlistsKey)
        YouyouAPI.authToken = nil
        PlaylistStore.token = nil
        // 后台通知服务端注销令牌，不阻塞退出
        if let t = oldToken {
            Task { try? await YouyouAPI.logout(token: t) }
        }
    }
}
