import Foundation

/// App 与桌面小组件共享的“当前播放”快照（通过 App Group UserDefaults 传递）
struct NowPlayingSnapshot {
    var title: String
    var artist: String
    var isPlaying: Bool
    var coverData: Data?
}

enum NowPlayingShared {
    static let appGroup = "group.asia.ytw.youyou"
    private static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    static func read() -> NowPlayingSnapshot {
        let d = defaults
        return NowPlayingSnapshot(
            title: d.string(forKey: "title") ?? "",
            artist: d.string(forKey: "artist") ?? "",
            isPlaying: d.bool(forKey: "isPlaying"),
            coverData: d.data(forKey: "coverData")
        )
    }

    static func write(title: String, artist: String, isPlaying: Bool, coverData: Data?) {
        let d = defaults
        d.set(title, forKey: "title")
        d.set(artist, forKey: "artist")
        d.set(isPlaying, forKey: "isPlaying")
        if let coverData { d.set(coverData, forKey: "coverData") }
    }
}
