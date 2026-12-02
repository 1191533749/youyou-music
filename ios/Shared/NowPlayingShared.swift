import Foundation

struct NowPlayingSnapshot {
    var title: String
    var artist: String
    var isPlaying: Bool
    var isLiked: Bool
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
            coverURL: d.string(forKey: "coverURL") ?? "",
            coverData: d.data(forKey: "coverData")
        )
    }

    static func write(title: String, artist: String, isPlaying: Bool, coverURL: String, coverData: Data?) {
        let d = defaults
        d.set(title, forKey: "title")
        d.set(artist, forKey: "artist")
        d.set(isPlaying, forKey: "isPlaying")
        d.set(coverURL, forKey: "coverURL")
        if let coverData { d.set(coverData, forKey: "coverData") }
    }

    static func writeLiked(_ liked: Bool) {
        let d = defaults
        d.set(liked, forKey: "isLiked")
    }
}

/// 小组件按钮命令：扩展进程写命令 + Darwin 通知唤醒正在播放/后台的 App（无需打开 App）
enum WidgetCommandCenter {
    static let note = CFNotificationName("asia.ytw.youyou.widget.cmd" as CFString)
    static func send(_ command: String) {
        let d = UserDefaults(suiteName: NowPlayingShared.appGroup) ?? .standard
        d.set(command, forKey: "widgetCmd")
        d.set(UUID().uuidString, forKey: "widgetCmdId")
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), note, nil, nil, true)
    }
    static func takeCommand() -> String? {
        let d = UserDefaults(suiteName: NowPlayingShared.appGroup) ?? .standard
        return d.string(forKey: "widgetCmd")
    }
    static func clearCommand() {
        let d = UserDefaults(suiteName: NowPlayingShared.appGroup) ?? .standard
        d.removeObject(forKey: "widgetCmd")
        d.removeObject(forKey: "widgetCmdId")
    }
}
