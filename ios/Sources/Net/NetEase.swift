import Foundation

enum NetEase {
    static let eapiHost = "https://interface.music.163.com"
    static let weapiHost = "https://music.163.com"
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"

    static let weapiPresetKey = "0CoJUm6Qyw8W8jud"
    static let weapiIV = "0102030405060708"
    static let weapiSecretKey = "youyou2026abcDEF"
    static let weapiEncSecKey = "1edd7503cb46eb11f8330241d58dd3676768f49ce849209eae7f230b6906fa52c00c6b2ae72b14146d0296baa6ae0d79af459b815cb361ecf6b11e5af29754c4b6215bf508316542414cb199447280e42aaee64fd4240d298711477b070681a69f1485a8c617efc39013d516ed5a5193cbf0ce69d5a0f06c6a2ee4b91fe40429"
    static let eapiKey = "e82ckenh8dichen8"

    static var musicU: String? {
        get { UserDefaults.standard.string(forKey: "netease.music_u") }
        set {
            if let newValue, !newValue.isEmpty { UserDefaults.standard.set(newValue, forKey: "netease.music_u") }
            else { UserDefaults.standard.removeObject(forKey: "netease.music_u") }
        }
    }

    static func weapiForm(_ json: String) -> [String: String] {
        let data = Data(json.utf8)
        let first = Crypto.aesCBC(data, key: weapiPresetKey, iv: weapiIV)!
        let second = Crypto.aesCBC(first, key: weapiSecretKey, iv: weapiIV)!.base64EncodedString()
        return ["params": second, "encSecKey": weapiEncSecKey]
    }

    static func eapiForm(path: String, json: String) -> [String: String] {
        let message = "nobody\(path)use\(json)md5forencrypt"
        let digest = Crypto.md5(message)
        let data = "\(path)-36cd479b6b5-\(json)-36cd479b6b5-\(digest)"
        let enc = Crypto.aesECB(Data(data.utf8), key: eapiKey)!
        return ["params": enc.map { String(format: "%02X", $0) }.joined()]
    }

    static func eapiHeader() -> [String: String] {
        return [
            "os": "pc",
            "appver": "3.1.17",
            "osver": "Version 14.0 (Build 23A344)",
            "deviceId": "youyou-ios",
            "requestId": String(Int.random(in: 20_000_000...30_000_000)),
            "clientSign": "",
            "versioncode": "140",
            "buildver": String(Int(Date().timeIntervalSince1970)),
            "resolution": "1170x2532",
            "channel": ""
        ]
    }

    static func eapi(_ path: String, _ payload: [String: Any] = [:]) async throws -> Any {
        let apiPath = "/api" + path
        var body = payload
        var hdr = eapiHeader()
        if let mu = musicU { hdr["MUSIC_U"] = mu }
        body["header"] = hdr
        let form = eapiForm(path: apiPath, json: jsonString(body))
        return try await post(eapiHost + "/eapi" + path, form: form)
    }

    static func weapi(_ path: String, _ payload: [String: Any] = [:]) async throws -> Any {
        if let json = try? await weapiOnce(path, payload) { return json }
        return try await eapi(path, payload)
    }

    private static func weapiOnce(_ path: String, _ payload: [String: Any]) async throws -> Any {
        var body = payload
        body["csrf_token"] = ""
        let form = weapiForm(jsonString(body))
        return try await post(weapiHost + "/weapi" + path, form: form)
    }

    static func jsonString(_ obj: [String: Any]) -> String {
        let d = try! JSONSerialization.data(withJSONObject: obj)
        return String(data: d, encoding: .utf8)!
    }

    private static func post(_ url: String, form: [String: String]) async throws -> Any {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("os=pc; appver=3.1.17" + (musicU.map { "; MUSIC_U=" + $0 } ?? ""), forHTTPHeaderField: "Cookie")
        let body = form.map { "\($0.key)=\(esc($0.value))" }.joined(separator: "&")
        req.httpBody = body.data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        captureCookies(resp)
        if data.isEmpty {
            throw NSError(domain: "netease", code: -2, userInfo: [NSLocalizedDescriptionKey: "空响应"])
        }
        if let code = (resp as? HTTPURLResponse)?.statusCode, code >= 400 {
            throw NSError(domain: "netease", code: code, userInfo: [NSLocalizedDescriptionKey: "请求失败（\(code)）"])
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    private static func captureCookies(_ resp: URLResponse?) {
        guard let http = resp as? HTTPURLResponse else { return }
        for (k, v) in http.allHeaderFields {
            guard let key = k as? String, let val = v as? String, key.lowercased() == "set-cookie" else { continue }
            for part in val.components(separatedBy: ";") {
                let t = part.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("MUSIC_U=") {
                    musicU = String(t.dropFirst("MUSIC_U=".count))
                }
            }
        }
    }

    private static func esc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._")) ?? s
    }
}

enum NetEaseAPI {
    /// 搜索：QQ 音乐（会员音源，能秒播）+ 网易云搜索结果合并，QQ 结果优先展示。
    /// 网易云搜索最多等 2.5 秒，超时直接用 QQ 结果先显示，保证搜索响应速度。
    /// 搜索缓存：同一个关键词 5 分钟内直接复用，避免反复等网络（返回搜索页秒出）
    private static var searchCache: [String: (time: Date, values: [Track])] = [:]
    private static let searchCacheTTL: TimeInterval = 300

    private static func cacheKey(_ q: String, offset: Int, limit: Int) -> String {
        q + "|" + String(offset) + "|" + String(limit)
    }

    /// 命中缓存则直接返回（不走网络、不转圈）
    static func cachedSearch(_ q: String, limit: Int = 30, namespace: String = "") -> [Track]? {
        let key = namespace + cacheKey(q, offset: 0, limit: limit)
        if let hit = searchCache[key], Date().timeIntervalSince(hit.time) < searchCacheTTL {
            return hit.values
        }
        return nil
    }

    static func storeSearchCache(_ q: String, limit: Int = 30, values: [Track], namespace: String = "") {
        let key = namespace + cacheKey(q, offset: 0, limit: limit)
        searchCache[key] = (Date(), values)
    }

    static func search(_ q: String, offset: Int = 0, limit: Int = 30) async throws -> [Track] {
        if offset == 0, let hit = cachedSearch(q, limit: limit) {
            return hit
        }
        let result = try await searchFresh(q, offset: offset, limit: limit)
        if offset == 0 { storeSearchCache(q, limit: limit, values: result) }
        return result
    }

    /// 合并：QQ 结果在前，网易云同歌去重（QQ 能走会员线路优先）
    static func merge(qq: [Track], netease: [Track]) -> [Track] {
        func key(_ t: Track) -> String {
            let a = t.artists.first ?? ""
            return normKey(t.name) + "|" + normKey(a)
        }
        var seen = Set(qq.map(key))
        var out = qq
        for t in netease where !seen.contains(key(t)) {
            seen.insert(key(t))
            out.append(t)
        }
        return out
    }

    private static func searchFresh(_ q: String, offset: Int = 0, limit: Int = 30) async throws -> [Track] {
        async let qqTask = searchQQ(q, limit: 40)
        async let neTask = neteaseSearchTimed(q, offset: offset, limit: limit)
        let qq = await qqTask
        let netease = await neTask
        return merge(qq: qq, netease: netease)
    }

    static func neteaseSearchTimed(_ q: String, offset: Int = 0, limit: Int = 30) async -> [Track] {
        await withTaskGroup(of: [Track].self) { group in
            group.addTask {
                (try? await neteaseSearch(q, offset: offset, limit: limit)) ?? []
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                return []
            }
            let first = await group.next()
            group.cancelAll()
            return first ?? []
        }
    }

    static func normKey(_ s: String) -> String {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return String(folded.unicodeScalars.filter { sc in
            (0x30...0x39).contains(sc.value) || (0x61...0x7a).contains(sc.value) || (0x4e00...0x9fff).contains(sc.value)
        })
    }

    /// QQ 音乐搜索（走自家服务器，服务端带会员 cookie 查询曲库，一页最多 40 条）
    static func searchQQ(_ q: String, limit: Int = 40) async -> [Track] {
        let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q
        guard let d = try? await YouyouAPI.request("/search/qq?q=" + encoded + "&limit=" + String(limit), timeout: 8),
              let items = d["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { it in
            guard let mid = it["songmid"] as? String, !mid.isEmpty,
                  let name = it["name"] as? String, !name.isEmpty else { return nil }
            var h = 5381
            for b in mid.utf8 { h = (h &* 33) &+ Int(b) }
            let cover = (it["cover"] as? String) ?? ""
            return Track(id: -abs(h % 1_000_000_000) - 1,
                         name: name,
                         artists: [it["artist"] as? String ?? "未知歌手"],
                         album: it["album"] as? String ?? "",
                         coverURL: cover.isEmpty ? nil : cover,
                         durationMs: it["duration"] as? Int ?? 0,
                         source: "qq",
                         sourceId: mid)
        }
    }

    private static func neteaseSearch(_ q: String, offset: Int = 0, limit: Int = 30) async throws -> [Track] {
        let j = try await NetEase.eapi("/cloudsearch/pc", ["s": q, "type": 1, "offset": offset, "limit": limit, "total": true])
        let result = J.obj(j, "result")
        let songs = J.arr(result, "songs") ?? []
        let playable = songs.filter { d in
            let fee = d["fee"] as? Int ?? 0
            if fee == 1 || fee == 4 { return false }
            if let priv = d["privilege"] as? [String: Any] {
                let st = priv["st"] as? Int ?? 0
                if st < 0 { return false }
            }
            return true
        }
        return playable.compactMap(Track.parse)
    }

    static func songDetail(_ id: Int) async throws -> Track? {
        let j = try await NetEase.weapi("/song/detail", ["ids": "[\(id)]"])
        let songs = J.arr(j, "songs") ?? []
        return songs.first.flatMap(Track.parse)
    }

    static func toplist() async throws -> [PlaylistSummary] {
        let j = try await NetEase.eapi("/toplist", [:])
        let list = J.arr(j, "list") ?? []
        return list.compactMap(PlaylistSummary.parse)
    }

    static func highQuality(cat: String = "全部", offset: Int = 0, limit: Int = 20) async throws -> [PlaylistSummary] {
        let j = try await NetEase.eapi("/playlist/highquality/list", ["cat": cat, "limit": limit, "offset": offset])
        let arr = J.arr(j, "playlists") ?? []
        return arr.compactMap(PlaylistSummary.parse)
    }

    static func playlistDetail(_ id: Int) async throws -> (summary: PlaylistSummary, tracks: [Track]) {
        let j = try await NetEase.weapi("/v6/playlist/detail", ["id": id, "n": 100000, "s": 0])
        let pl = J.obj(j, "playlist") ?? [:]
        let tracks = (J.arr(pl, "tracks") ?? []).compactMap(Track.parse)
        let summary = PlaylistSummary(id: id, name: J.str(pl, "name") ?? "", coverURL: coverURL(J.str(pl, "coverImgUrl")), trackCount: tracks.count)
        return (summary, tracks)
    }

    static func songURL(_ id: Int, level: String = "exhigh") async throws -> (url: String?, servedLevel: String?) {
        let j = try await NetEase.eapi("/song/enhance/player/url/v1", ["ids": "[\(id)]", "level": level, "encodeType": "flac"])
        let data = J.arr(j, "data") ?? []
        let first = data.first ?? [:]
        return (J.str(first, "url"), J.str(first, "level"))
    }

    static func lyric(_ id: Int) async throws -> (lrc: String?, tlyric: String?) {
        let j = try await NetEase.weapi("/song/lyric", ["id": id, "lv": -1, "kv": -1, "tv": -1, "rv": -1])
        let lrc = J.str(J.obj(j, "lrc"), "lyric")
        let tlyric = J.str(J.obj(j, "tlyric"), "lyric")
        return (lrc, tlyric)
    }

    static func coverURL(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        var s = raw
        if s.hasPrefix("http://") { s = "https://" + s.dropFirst("http://".count) }
        if s.contains("?") { return s }
        return s + "?param=400y400"
    }

    static func qrKey() async throws -> String {
        let j = try await NetEase.weapi("/login/qrcode/unikey", ["type": 1])
        if let k = J.str(j, "unikey"), !k.isEmpty { return k }
        throw NSError(domain: "netease", code: -1, userInfo: [NSLocalizedDescriptionKey: "二维码获取失败"])
    }

    static func qrLoginURL(_ key: String) -> String {
        "https://music.163.com/login?codekey=\(key)"
    }

    static func qrCheck(_ key: String) async throws -> (code: Int, message: String) {
        let j = try await NetEase.weapi("/login/qrcode/client/login", ["key": key, "type": 1])
        return (J.int(j, "code") ?? -1, J.str(j, "message") ?? "")
    }

    struct CommentItem: Identifiable {
        let id: Int
        let nickname: String
        let text: String
        let liked: Int
    }

    static func comments(_ id: Int, limit: Int = 30) async throws -> [CommentItem] {
        let j = try await NetEase.weapi("/comment/music", ["id": id, "limit": limit, "offset": 0])
        let arr = J.arr(j, "hotComments") ?? J.arr(j, "comments") ?? []
        return arr.compactMap { d in
            guard let cid = d["commentId"] as? Int else { return nil }
            let user = d["user"] as? [String: Any] ?? [:]
            let content = d["content"] as? String ?? ""
            return CommentItem(id: cid, nickname: user["nickname"] as? String ?? "网易云用户", text: content, liked: d["likedCount"] as? Int ?? 0)
        }
    }

    static func topArtists(limit: Int = 12) async throws -> [ArtistSummary] {
        let j = try await NetEase.eapi("/top/artists", ["limit": limit, "offset": 0])
        return (J.arr(j, "artists") ?? []).compactMap(ArtistSummary.parse)
    }

    static func artistDetail(_ id: Int) async throws -> (artist: ArtistSummary, songs: [Track]) {
        if let j = try? await NetEase.weapi("/v1/artist/\(id)", [:]),
           let songs = (J.arr(j, "hotSongs")).map({ $0.compactMap(Track.parse) }), !songs.isEmpty {
            let a = J.obj(j, "artist") ?? [:]
            let summary = ArtistSummary.parse(a) ?? ArtistSummary(id: id, name: "", picURL: nil)
            return (summary, songs)
        }
        let j = try await NetEase.weapi("/artists", ["id": id])
        let a = J.obj(j, "artist") ?? [:]
        let songs = (J.arr(j, "hotSongs") ?? []).compactMap(Track.parse)
        let summary = ArtistSummary.parse(a) ?? ArtistSummary(id: id, name: "", picURL: nil)
        return (summary, songs)
    }

    static func newAlbums(limit: Int = 12) async throws -> [AlbumSummary] {
        let j = try await NetEase.weapi("/album/new", ["area": "ALL", "limit": limit, "offset": 0])
        return (J.arr(j, "albums") ?? []).compactMap(AlbumSummary.parse)
    }

    static func albumDetail(_ id: Int) async throws -> (album: AlbumSummary, songs: [Track]) {
        if let j = try? await NetEase.weapi("/v1/album/\(id)", [:]),
           let songs = (J.arr(j, "songs")).map({ $0.compactMap(Track.parse) }), !songs.isEmpty {
            let a = J.obj(j, "album") ?? [:]
            let summary = AlbumSummary.parse(a) ?? AlbumSummary(id: id, name: "", coverURL: nil, artist: "")
            return (summary, songs)
        }
        let j = try await NetEase.weapi("/album", ["id": id])
        let a = J.obj(j, "album") ?? [:]
        let songs = (J.arr(j, "songs") ?? []).compactMap(Track.parse)
        let summary = AlbumSummary.parse(a) ?? AlbumSummary(id: id, name: "", coverURL: nil, artist: "")
        return (summary, songs)
    }

    static func personalizedPlaylists(limit: Int = 12) async throws -> [PlaylistSummary] {
        let j = try await NetEase.weapi("/personalized/playlist", ["limit": limit])
        return (J.arr(j, "result") ?? []).compactMap(PlaylistSummary.parse)
    }

    static func playlistsByCategory(_ cat: String, limit: Int = 30) async throws -> [PlaylistSummary] {
        let encoded = cat.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? cat
        let offset = Int.random(in: 0...60)
        guard let url = URL(string: "https://music.163.com/api/playlist/list?cat=\(encoded)&limit=\(limit)&offset=\(offset)&order=hot") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return (J.arr(j, "playlists") ?? []).compactMap(PlaylistSummary.parse)
    }

    static func newSongs(limit: Int = 20) async throws -> [Track] {
        let j = try await NetEase.weapi("/personalized/newsong", ["limit": limit])
        let arr = J.arr(j, "result") ?? []
        return arr.compactMap { d in
            (d["song"] as? [String: Any]).flatMap(Track.parse)
        }
    }

    static func dailyRecommendSongs() async throws -> [Track] {
        let j = try await NetEase.weapi("/v3/discovery/recommend/songs", [:])
        return (J.arr(J.obj(j, "data"), "dailySongs") ?? []).compactMap(Track.parse)
    }
}
