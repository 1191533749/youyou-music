import Foundation

struct NowPlayingSnapshot {
    var title: String
    var artist: String
    var isPlaying: Bool
    var isLiked: Bool
    var progress: Double
    var coverURL: String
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
            isLiked: d.bool(forKey: "isLiked"),
            progress: d.double(forKey: "progress"),
            coverURL: d.string(forKey: "coverURL") ?? "",
            coverData: d.data(forKey: "coverData")
        )
    }

    static func write(title: String, artist: String, isPlaying: Bool, progress: Double, coverURL: String, coverData: Data?) {
        let d = defaults
        d.set(title, forKey: "title")
        d.set(artist, forKey: "artist")
        d.set(isPlaying, forKey: "isPlaying")
        d.set(progress, forKey: "progress")
        d.set(coverURL, forKey: "coverURL")
        if let coverData { d.set(coverData, forKey: "coverData") }
    }

    static func writeLiked(_ liked: Bool) {
        let d = defaults
        d.set(liked, forKey: "isLiked")
    }
}
