import Foundation

struct SavedPlaylist: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let cover: String?
    let count: Int
}

enum PlaylistStore {
    private static let key = "youyou.savedPlaylists"
    /// 登录后由 Session 写入，用于云端同步
    static var token: String?

    static func all() -> [SavedPlaylist] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([SavedPlaylist].self, from: d) else { return [] }
        return list
    }

    static func isSaved(_ id: Int) -> Bool { all().contains { $0.id == id } }

    static func toggle(_ p: SavedPlaylist) {
        var list = all()
        if let i = list.firstIndex(where: { $0.id == p.id }) {
            list.remove(at: i)
        } else {
            list.insert(p, at: 0)
        }
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: key) }
        Task { await pushToServer() }
    }

    /// 登录后与云端合并：云端优先，本地独有的补传上去（换设备/重装也能恢复收藏歌单）
    static func syncFromServer() async {
        guard let token else { return }
        guard let d = try? await YouyouAPI.request("/auth/saved", token: token),
              let items = d["items"] as? [[String: Any]] else { return }
        let remote = items.compactMap { it -> SavedPlaylist? in
            guard let id = it["id"] as? Int else { return nil }
            return SavedPlaylist(id: id,
                                 name: it["name"] as? String ?? "",
                                 cover: it["cover"] as? String,
                                 count: it["count"] as? Int ?? 0)
        }
        if remote.isEmpty {
            await pushToServer()
            return
        }
        var merged = remote
        for p in all() where !merged.contains(where: { $0.id == p.id }) {
            merged.append(p)
        }
        if let d = try? JSONEncoder().encode(merged) { UserDefaults.standard.set(d, forKey: key) }
        if merged.count != remote.count { await pushToServer() }
    }

    private static func pushToServer() async {
        guard let token else { return }
        let items: [[String: Any]] = all().map {
            ["id": $0.id, "name": $0.name, "cover": $0.cover ?? "", "count": $0.count]
        }
        _ = try? await YouyouAPI.request("/auth/saved", method: "POST", body: ["items": items], token: token)
    }
}
