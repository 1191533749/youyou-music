import Foundation

struct Track: Identifiable, Equatable, Codable {
    let id: Int
    let name: String
    let artists: [String]
    let album: String
    let coverURL: String?
    let durationMs: Int
    let source: String
    let sourceId: String

    var artistText: String { artists.joined(separator: " / ") }
    var durationText: String {
        guard durationMs > 0 else { return "" }
        let s = max(0, durationMs / 1000)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func parse(_ d: [String: Any]) -> Track? {
        guard let id = d["id"] as? Int else { return nil }
        let name = d["name"] as? String ?? ""
        let ar = (d["ar"] as? [[String: Any]]) ?? (d["artists"] as? [[String: Any]]) ?? []
        let artists = ar.compactMap { $0["name"] as? String }
        let al = (d["al"] as? [String: Any]) ?? (d["album"] as? [String: Any]) ?? [:]
        let album = al["name"] as? String ?? (d["albumName"] as? String ?? "")
        let pic = (al["picUrl"] as? String) ?? (d["picUrl"] as? String) ?? (al["coverImgUrl"] as? String)
        let dt = (d["dt"] as? Int) ?? (d["duration"] as? Int) ?? (d["durationMs"] as? Int) ?? 0
        return Track(
            id: id,
            name: name,
            artists: artists.isEmpty ? ["未知歌手"] : artists,
            album: album,
            coverURL: NetEaseAPI.coverURL(pic),
            durationMs: dt,
            source: "netease",
            sourceId: String(id)
        )
    }
}

struct PlaylistSummary: Identifiable, Equatable {
    let id: Int
    let name: String
    let coverURL: String?
    let trackCount: Int
    var playCount: Int = 0

    static func parse(_ d: [String: Any]) -> PlaylistSummary? {
        guard let id = d["id"] as? Int else { return nil }
        let name = d["name"] as? String ?? ""
        let pic = (d["coverImgUrl"] as? String) ?? (d["picUrl"] as? String) ?? (d["cover"] as? String)
        var s = PlaylistSummary(
            id: id,
            name: name,
            coverURL: NetEaseAPI.coverURL(pic),
            trackCount: (d["trackCount"] as? Int) ?? (d["totalDuration"] as? Int) ?? 0
        )
        s.playCount = d["playCount"] as? Int ?? 0
        return s
    }

    var playCountText: String {
        guard playCount > 0 else { return "" }
        if playCount >= 10000 { return String(format: "%.1f万", Double(playCount) / 10000) }
        return "\(playCount)"
    }
}

struct ArtistSummary: Identifiable, Equatable {
    let id: Int
    let name: String
    let picURL: String?

    static func parse(_ d: [String: Any]) -> ArtistSummary? {
        guard let id = d["id"] as? Int else { return nil }
        let pic = (d["picUrl"] as? String) ?? (d["img1v1Url"] as? String) ?? (d["cover"] as? String)
        return ArtistSummary(id: id, name: d["name"] as? String ?? "", picURL: NetEaseAPI.coverURL(pic))
    }
}

struct AlbumSummary: Identifiable, Equatable {
    let id: Int
    let name: String
    let coverURL: String?
    let artist: String

    static func parse(_ d: [String: Any]) -> AlbumSummary? {
        guard let id = d["id"] as? Int else { return nil }
        let artist = (d["artist"] as? [String: Any])?["name"] as? String
            ?? (d["artists"] as? [[String: Any]])?.first?["name"] as? String
            ?? ""
        return AlbumSummary(
            id: id,
            name: d["name"] as? String ?? "",
            coverURL: NetEaseAPI.coverURL((d["picUrl"] as? String) ?? (d["blurPicUrl"] as? String)),
            artist: artist
        )
    }
}

struct UserProfile: Equatable, Codable {
    let id: Int
    var email: String
    var nickname: String
    var avatar: String?
}

struct FavoriteRef: Identifiable, Equatable, Codable {
    var id: String { key }
    let key: String
    let source: String
    let sourceId: String
    let name: String
    let artist: String
    let album: String?
    let cover: String?
    let durationMs: Int?
}

struct YouyouPlaylist: Identifiable, Equatable, Codable {
    let id: Int
    let name: String
    let count: Int
}

enum SoundEffect: String, CaseIterable, Identifiable {
    case original = "原声"
    case pop = "流行"
    case rock = "摇滚"
    case electronic = "电子"
    case classical = "古典"
    case jazz = "爵士"
    case bass = "低音"
    case vocal = "清澈"

    var id: String { rawValue }
}

/// 播放模式：单曲循环 / 列表循环 / 随机播放
enum PlayMode: String, CaseIterable, Identifiable {
    case single = "单曲循环"
    case list = "列表循环"
    case shuffle = "随机播放"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .single: return "repeat.1"
        case .list: return "repeat"
        case .shuffle: return "shuffle"
        }
    }

    var next: PlayMode {
        switch self {
        case .single: return .list
        case .list: return .shuffle
        case .shuffle: return .single
        }
    }
}

enum QualityLevel: String, CaseIterable, Identifiable {
    case standard, higher, exhigh, lossless, hires, jymaster

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: return "标准"
        case .higher: return "较高"
        case .exhigh: return "极高"
        case .lossless: return "无损"
        case .hires: return "Hi-Res"
        case .jymaster: return "母带"
        }
    }

    var bitrate: Int {
        switch self {
        case .standard: return 128
        case .higher: return 192
        case .exhigh: return 320
        case .lossless: return 1411
        case .hires: return 2304
        case .jymaster: return 0
        }
    }

    var downgrade: QualityLevel? {
        let order: [QualityLevel] = [.jymaster, .hires, .lossless, .exhigh, .higher, .standard]
        guard let i = order.firstIndex(of: self), i < order.count - 1 else { return nil }
        return order[i + 1]
    }
}

/// 汽水音乐推荐歌曲（播放时按歌名+歌手匹配到 QQ/网易云音源）
struct QishuiTrack: Identifiable, Equatable {
    let id: String
    let name: String
    let artist: String
    let album: String
    let cover: String?
    let durationMs: Int
    let playlist: String

    var asTrack: Track {
        var h = 5381
        for b in id.utf8 { h = (h &* 33) &+ Int(b) }
        return Track(id: -abs(h % 1_000_000_000) - 1,
                     name: name,
                     artists: artist.isEmpty ? ["未知歌手"] : [artist],
                     album: album,
                     coverURL: cover,
                     durationMs: durationMs,
                     source: "qishui",
                     sourceId: id)
    }
}
