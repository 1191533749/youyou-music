import Foundation

/// 已下载歌曲的本地索引：即使文件系统枚举偶发异常，也能在「已下载」里看到记录
struct DownloadedTrack: Codable, Identifiable, Equatable {
    var id: String { fileName }
    let fileName: String
    let title: String
    let artist: String
    let cover: String?
    let at: TimeInterval
}

enum DownloadStore {
    private static let key = "youyou.downloads.index"

    static func all() -> [DownloadedTrack] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([DownloadedTrack].self, from: d) else { return [] }
        return list
    }

    static func add(_ t: DownloadedTrack) {
        var list = all()
        list.removeAll { $0.fileName == t.fileName }
        list.insert(t, at: 0)
        if list.count > 500 { list = Array(list.prefix(500)) }
        save(list)
    }

    static func remove(fileName: String) {
        var list = all()
        list.removeAll { $0.fileName == fileName }
        save(list)
    }

    private static func save(_ list: [DownloadedTrack]) {
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: key) }
    }
}
