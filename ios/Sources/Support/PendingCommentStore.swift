import Foundation

/// 待发送评论：网络不通时先落盘，回到前台/网络恢复后自动补发
struct PendingComment: Codable, Identifiable {
    let id: String
    let trackId: Int
    let text: String
    let at: TimeInterval
}

enum PendingCommentStore {
    private static let key = "youyou.pendingComments"

    static func all() -> [PendingComment] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([PendingComment].self, from: d) else { return [] }
        return list
    }

    static func add(trackId: Int, text: String) {
        var list = all()
        let item = PendingComment(id: UUID().uuidString, trackId: trackId, text: text,
                                  at: Date().timeIntervalSince1970)
        list.append(item)
        if list.count > 20 { list = Array(list.suffix(20)) }
        save(list)
    }

    static func remove(id: String) {
        var list = all()
        list.removeAll { $0.id == id }
        save(list)
    }

    static func removeAll() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    static var count: Int { all().count }

    private static func save(_ list: [PendingComment]) {
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: key) }
    }
}
