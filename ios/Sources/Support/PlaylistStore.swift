import Foundation

struct SavedPlaylist: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let cover: String?
    let count: Int
}

/// 收藏歌单：本地持久化 + 云端同步。
/// 同步策略：
/// - 删除是「墓碑」记在本地，合并云端数据时跳过墓碑，避免删除后被旧云端数据合并回来；
/// - 有未同步改动时先推送再合并，避免云端旧数据覆盖本地；
/// - 推送失败不吞错：标记 dirty 并指数退避重试，下次进页面/冷启动继续补推。
@MainActor
enum PlaylistStore {
    private static let key = "youyou.savedPlaylists"
    private static let tombstoneKey = "youyou.savedPlaylists.deleted"
    private static let dirtyKey = "youyou.savedPlaylists.dirty"
    /// 登录后由 Session 写入，用于云端同步
    static var token: String?

    private static var retryTask: Task<Void, Never>?
    private static var syncing = false

    static func all() -> [SavedPlaylist] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([SavedPlaylist].self, from: d) else { return [] }
        return list
    }

    static func isSaved(_ id: Int) -> Bool { all().contains { $0.id == id } }

    static func toggle(_ p: SavedPlaylist) {
        var list = all()
        var tombstones = deletedIds()
        if let i = list.firstIndex(where: { $0.id == p.id }) {
            list.remove(at: i)
            tombstones.insert(p.id)
        } else {
            list.insert(p, at: 0)
            tombstones.remove(p.id)
        }
        saveList(list)
        saveTombstones(tombstones)
        markDirty()
        Task { await pushToServer() }
    }

    /// 登录后与云端合并（云端优先，本地独有的补传；墓碑中的不恢复）
    static func syncFromServer() async {
        guard let token, !syncing else { return }
        syncing = true
        defer { syncing = false }

        // 本地有未同步改动：先推一次，避免随后被云端旧数据回滚
        if isDirty() {
            await pushToServer()
        }

        guard let d = try? await YouyouAPI.request("/auth/saved", token: token),
              let items = d["items"] as? [[String: Any]] else { return }
        let remote = items.compactMap { it -> SavedPlaylist? in
            guard let id = it["id"] as? Int else { return nil }
            return SavedPlaylist(id: id,
                                 name: it["name"] as? String ?? "",
                                 cover: it["cover"] as? String,
                                 count: it["count"] as? Int ?? 0)
        }
        let tombstones = deletedIds()
        var merged = remote.filter { !tombstones.contains($0.id) }
        let local = all()
        for p in local where !merged.contains(where: { $0.id == p.id }) && !tombstones.contains(p.id) {
            merged.append(p)
        }
        // 保持「新收藏在前」的顺序
        merged.sort { a, b in
            let ai = local.firstIndex(where: { $0.id == a.id }) ?? Int.max
            let bi = local.firstIndex(where: { $0.id == b.id }) ?? Int.max
            return ai < bi
        }
        saveList(merged)
        if merged.count != remote.count {
            await pushToServer()
        } else {
            clearDirty()
        }
    }

    private static func pushToServer() async {
        guard let token else { return }
        let items: [[String: Any]] = all().map {
            ["id": $0.id, "name": $0.name, "cover": $0.cover ?? "", "count": $0.count]
        }
        do {
            _ = try await YouyouAPI.request("/auth/saved", method: "POST", body: ["items": items], token: token)
            clearDirty()
        } catch {
            markDirty()
            scheduleRetry()
        }
    }

    private static func scheduleRetry() {
        guard retryTask == nil else { return }
        retryTask = Task {
            defer { retryTask = nil }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard token != nil, isDirty() else { return }
            await pushToServer()
            if isDirty() {
                // 第二次重试，间隔更长
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if token != nil, isDirty() { await pushToServer() }
            }
        }
    }

    // MARK: - 存储

    private static func saveList(_ list: [SavedPlaylist]) {
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: key) }
    }

    private static func deletedIds() -> Set<Int> {
        guard let d = UserDefaults.standard.data(forKey: tombstoneKey),
              let ids = try? JSONDecoder().decode([Int].self, from: d) else { return [] }
        return Set(ids)
    }

    private static func saveTombstones(_ ids: Set<Int>) {
        if let d = try? JSONEncoder().encode(Array(ids)) { UserDefaults.standard.set(d, forKey: tombstoneKey) }
    }

    private static func isDirty() -> Bool { UserDefaults.standard.bool(forKey: dirtyKey) }

    private static func markDirty() { UserDefaults.standard.set(true, forKey: dirtyKey) }

    private static func clearDirty() { UserDefaults.standard.set(false, forKey: dirtyKey) }
}
