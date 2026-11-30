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

    var isLoggedIn: Bool { token != nil && profile != nil }

    init() {
        token = UserDefaults.standard.string(forKey: tokenKey)
        YouyouAPI.authToken = token
        PlaylistStore.token = token
        if let d = UserDefaults.standard.data(forKey: profileKey),
           let p = try? JSONDecoder().decode(UserProfile.self, from: d) {
            profile = p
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

    func refresh() async {
        guard let token else { return }
        do {
            profile = try await YouyouAPI.me(token: token)
            favorites = try await YouyouAPI.favorites(token: token)
            playlists = try await YouyouAPI.playlists(token: token)
            if let d = try? JSONEncoder().encode(profile) { UserDefaults.standard.set(d, forKey: profileKey) }
        } catch {
            let msg = error.localizedDescription
            self.error = msg
            if msg.contains("封禁") {
                await logout()
                banMessage = "您的账户已被封禁，请联系管理员解封（QQ 1191533749）"
            }
        }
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
        // 乐观更新：界面立即变红/取消，再同步服务端；失败时回滚
        if like {
            favorites.insert(ref, at: 0)
        } else {
            favorites.removeAll { $0.key == ref.key }
        }
        do {
            try await YouyouAPI.setFavorite(token: token, item: ref, like: like)
            favorites = try await YouyouAPI.favorites(token: token)
        } catch {
            // 回滚
            if like {
                favorites.removeAll { $0.key == ref.key }
            } else {
                favorites.insert(ref, at: 0)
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
        do {
            try await YouyouAPI.setFavorite(token: token, item: ref, like: false)
            favorites = try await YouyouAPI.favorites(token: token)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func createPlaylist(_ name: String) async {
        guard let token else { return }
        do {
            try await YouyouAPI.createPlaylist(token: token, name: name)
            playlists = try await YouyouAPI.playlists(token: token)
        } catch { self.error = error.localizedDescription }
    }

    func deletePlaylist(_ id: Int) async {
        guard let token else { return }
        do {
            try await YouyouAPI.deletePlaylist(token: token, id: id)
            playlists = try await YouyouAPI.playlists(token: token)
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
        YouyouAPI.authToken = nil
        PlaylistStore.token = nil
        // 后台通知服务端注销令牌，不阻塞退出
        if let t = oldToken {
            Task { try? await YouyouAPI.logout(token: t) }
        }
    }
}
