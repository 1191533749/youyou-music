import Foundation

struct ExternalAudio {
    let source: String
    let url: String
    let bitrate: Int?
}

enum ExternalSources {
    static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36"
    static let kuwoUA = "okhttp/3.10.0"
    static let versionMarkers = ["live", "remix", "伴奏", "dj", "cover", "翻唱", "instrumental", "karaoke"]

    static func isEnabled(_ id: String) -> Bool {
        (UserDefaults.standard.object(forKey: "src." + id) as? Bool) ?? true
    }

    static func setEnabled(_ id: String, _ on: Bool) {
        UserDefaults.standard.set(on, forKey: "src." + id)
    }

    static func resolve(_ t: Track) async -> ExternalAudio? {
        for a in await resolveAll(t) { return a }
        return nil
    }

    /// 依次询问所有已启用音源，返回全部可用地址（按音源顺序），供播放时逐个探测。
    static func resolveAll(_ t: Track) async -> [ExternalAudio] {
        var out: [ExternalAudio] = []
        if isEnabled("kuwo"), let a = await kuwo(t) { out.append(a) }
        if isEnabled("gdstudio"), let a = await gdstudio(t) { out.append(a) }
        if isEnabled("kugou"), let a = await kugou(t) { out.append(a) }
        if isEnabled("qq"), let a = await qq(t) { out.append(a) }
        if isEnabled("qishui"), let a = await qishui(t) { out.append(a) }
        return out
    }

    /// 并行 race：所有已启用音源同时开跑，谁先解析成功用谁（和 PC 端一样快）。
    /// 失败即取消其余任务，用户点歌后通常 1-2 秒内就有结果。
    static func resolveFirst(_ t: Track) async -> ExternalAudio? {
        var ops: [(String, (Track) async -> ExternalAudio?)] = []
        if isEnabled("kuwo") { ops.append(("kuwo", kuwo)) }
        if isEnabled("gdstudio") { ops.append(("gdstudio", gdstudio)) }
        if isEnabled("kugou") { ops.append(("kugou", kugou)) }
        if isEnabled("qq") { ops.append(("qq", qq)) }
        if isEnabled("qishui") { ops.append(("qishui", qishui)) }
        if ops.isEmpty { return nil }
        return await withTaskGroup(of: ExternalAudio?.self) { group in
            for (_, op) in ops {
                group.addTask { await op(t) }
            }
            for await r in group {
                if let r { group.cancelAll(); return r }
            }
            return nil
        }
    }

    static func matches(_ t: Track, title: String, artist: String, durationMS: Int) -> Bool {
        guard t.durationMs > 0, durationMS > 0 else { return false }
        // 时长容差 ±10 秒（不同平台元数据有差异，±5s 太严会大量误杀）
        if abs(durationMS - t.durationMs) > 10000 { return false }
        // 歌名：归一化后相等或互相包含（兼容「歌名(原唱)」「歌名 - 版」这类写法）
        let nt = normalize(title)
        let no = normalize(t.name)
        if nt != no && !nt.contains(no) && !no.contains(nt) { return false }
        // 版本标记必须一致：live / remix / 伴奏 / 翻唱 等不能混入
        if versionSignature(title) != versionSignature(t.name) { return false }
        // 歌手：任意一个歌手命中即可（兼容「周杰伦/温岚」「周杰伦&温岚」等写法）
        let names = artistNames(artist)
        let wants = t.artists.map { normalize($0) }.filter { !$0.isEmpty }
        guard !wants.isEmpty, !names.isEmpty else { return false }
        return wants.contains { w in names.contains { n in n.contains(w) || w.contains(n) } }
    }

    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return String(folded.unicodeScalars.filter { sc in
            (0x30...0x39).contains(sc.value) || (0x61...0x7a).contains(sc.value) ||
            (0x4e00...0x9fff).contains(sc.value) || (0x3040...0x30ff).contains(sc.value)
        })
    }

    private static func versionSignature(_ s: String) -> String {
        let n = normalize(s)
        return versionMarkers.filter { n.contains($0) }.sorted().joined(separator: "|")
    }

    private static func artistNames(_ s: String) -> [String] {
        return s.components(separatedBy: CharacterSet(charactersIn: "/&、,，;；"))
            .map { normalize($0) }
            .filter { !$0.isEmpty }
    }

    private static func keyword(_ t: Track) -> String? {
        let kw = (t.name + " " + (t.artists.first ?? "")).trimmingCharacters(in: .whitespaces)
        return kw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
    }

    static func gdstudio(_ t: Track) async -> ExternalAudio? {
        guard t.id > 0 else { return nil }
        guard let j = try? await getJSON("https://music-api.gdstudio.xyz/api.php?types=url&source=netease&id=\(t.id)&br=320"),
              let d = j as? [String: Any] else { return nil }
        var u = (d["url"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let br = d["br"] as? Int ?? 0
        guard !u.isEmpty, br > 0 else { return nil }
        if u.hasPrefix("http://") { u = "https://" + u.dropFirst(7) }
        return ExternalAudio(source: "聚合音源", url: u, bitrate: br)
    }

    static func qishui(_ t: Track) async -> ExternalAudio? {
        guard let kw = keyword(t) else { return nil }
        let searchURL = "https://api.qishui.com/luna/pc/search/all?q=\(kw)&aid=386088&offset=0&limit=20"
        let headers = ["Accept": "application/json", "Referer": "https://music.douyin.com/"]
        guard let j = try? await getJSON(searchURL, headers: headers), let d = j as? [String: Any] else { return nil }
        let groups = d["result_groups"] as? [[String: Any]] ?? []
        let trackGroup = groups.first { ($0["id"] as? String) == "tracks" } ?? groups.first
        let items = trackGroup?["data"] as? [[String: Any]] ?? []
        var matchID: String?
        for item in items {
            let tr = (item["entity"] as? [String: Any])?["track"] as? [String: Any]
            guard let tr, let id = tr["id"], let name = tr["name"] as? String else { continue }
            let artists = (tr["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: "/")
            let dur = tr["duration"] as? Int ?? 0
            if matches(t, title: name, artist: artists, durationMS: dur) {
                matchID = String(describing: id)
                break
            }
        }
        guard let matchID else { return nil }
        return await qishuiGears(matchID, expectedMS: t.durationMs)
    }

    static func qishuiGears(_ id: String, expectedMS: Int) async -> ExternalAudio? {
        let headers = ["Accept": "application/json", "Referer": "https://music.douyin.com/"]
        let url = "https://beta-luna.douyin.com/luna/h5/seo_track?track_id=\(id)&device_platform=web"
        guard let j = try? await getJSON(url, headers: headers), let d = j as? [String: Any] else { return nil }
        let raw = (d["track_player"] as? [String: Any])?["video_model"]
        var model: [String: Any]?
        if let s = raw as? String {
            model = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]
        } else {
            model = raw as? [String: Any]
        }
        let list = model?["video_list"] as? [[String: Any]] ?? []
        var best: ExternalAudio?
        for e in list {
            let url = (e["main_url"] as? String) ?? (e["backup_url"] as? String)
            guard let url, url.hasPrefix("http") else { continue }
            let meta = e["video_meta"] as? [String: Any]
            var rawBps = meta?["bitrate"] as? Int ?? 0
            if rawBps <= 0, let u = URL(string: url),
               let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "br" })?.value,
               let v = Int(q) {
                rawBps = v
            }
            guard rawBps > 0 else { continue }
            let bitrate = rawBps > 1000 ? rawBps / 1000 : rawBps
            let size = meta?["size"] as? Int ?? 0
            if size > 0 {
                let durMS = (size * 8 * 1000) / rawBps
                if expectedMS > 0 && durMS < Int(Double(expectedMS) * 0.8) { continue }
            }
            if best == nil || bitrate > (best?.bitrate ?? 0) {
                best = ExternalAudio(source: "汽水音乐", url: url, bitrate: bitrate)
            }
        }
        return best
    }

    static func kugou(_ t: Track) async -> ExternalAudio? {
        guard let kw = keyword(t) else { return nil }
        guard let j = try? await getJSON("http://mobilecdn.kugou.com/api/v3/search/song?format=json&keyword=\(kw)&page=1&pagesize=10"),
              let d = j as? [String: Any] else { return nil }
        let info = (d["data"] as? [String: Any])?["info"] as? [[String: Any]] ?? []
        var hash: String?
        for item in info.prefix(5) {
            let title = item["songname"] as? String ?? ""
            let artist = item["singername"] as? String ?? ""
            let dur = (item["duration"] as? Int ?? 0) * 1000
            if matches(t, title: title, artist: artist, durationMS: dur), let h = item["hash"] as? String {
                hash = h
                break
            }
        }
        guard let hash else { return nil }
        guard let dj = try? await getJSON("https://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=\(hash)"),
              let dd = dj as? [String: Any] else { return nil }
        var u: String?
        if let arr = dd["url"] as? [String] { u = arr.first }
        else { u = dd["url"] as? String }
        guard let u, u.hasPrefix("http") else { return nil }
        let br = dd["bitRate"] as? Int ?? 0
        return ExternalAudio(source: "酷狗音乐", url: u, bitrate: br > 0 ? br / 1000 : nil)
    }

    /// QQ 音乐：搜索 → 严格匹配 → media_mid → vkey.GetVkeyServer 取地址（PC 端同款链路）
    static func qq(_ t: Track) async -> ExternalAudio? {
        guard let kw = keyword(t) else { return nil }
        let headers = ["Accept": "application/json", "Referer": "https://y.qq.com/"]
        var songs: [[String: Any]] = []
        for entry in [
            "https://c.y.qq.com/soso/fcgi-bin/search_for_qq_cp?w=\(kw)&format=json&p=1&n=10&flag_qc=0",
            "https://c.y.qq.com/soso/fcgi-bin/client_search_cp?p=1&n=10&w=\(kw)&format=json&aggr=1&cr=1&flag_qc=0&platform=yqq.json&needNewCode=0",
        ] {
            guard let j = try? await getJSON(entry, headers: headers), let d = j as? [String: Any] else { continue }
            if let sub = d["subcode"] as? Int, sub == -10001 { continue }
            if let rc = d["retcode"] as? Int, rc == 500 { continue }
            let list = ((d["data"] as? [String: Any])?["song"] as? [String: Any])?["list"] as? [[String: Any]] ?? []
            if !list.isEmpty { songs = list; break }
        }
        guard !songs.isEmpty else { return nil }
        var songmid: String?
        for s in songs.prefix(10) {
            if let pay = (s["pay"] as? [String: Any])?["payplay"] as? Int, pay == 1 { continue }
            let title = s["songname"] as? String ?? ""
            let artist = ((s["singer"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }.joined(separator: "/")
            let dur = (s["interval"] as? Int ?? 0) * 1000
            let mid = s["songmid"] as? String ?? ""
            if !mid.isEmpty, matches(t, title: title, artist: artist, durationMS: dur) {
                songmid = mid
                break
            }
        }
        guard let smid = songmid else { return nil }
        guard let pj = try? await getJSON("https://c.y.qq.com/v8/fcg-bin/fcg_play_single_song.fcg?songmid=\(smid)&platform=yqq&format=json", headers: headers),
              let pd = pj as? [String: Any],
              let d0 = (pd["data"] as? [Any])?.first as? [String: Any],
              let file = d0["file"] as? [String: Any],
              let mediaMid = file["media_mid"] as? String, !mediaMid.isEmpty else { return nil }
        let guid = String(Int.random(in: 1_000_000_000...9_999_999_999))
        let param: [String: Any] = ["guid": guid, "songmid": [smid], "songtype": [0],
                                    "uin": "0", "loginflag": 1, "platform": "20",
                                    "filename": ["M500\(mediaMid).mp3"]]
        let data: [String: Any] = [
            "req_0": ["module": "vkey.GetVkeyServer", "method": "CgiGetVkey", "param": param],
            "comm": ["uin": 0, "format": "json", "ct": 24, "cv": 0],
        ]
        guard let jsonData = try? JSONSerialization.data(withJSONObject: data),
              let jsonStr = String(data: jsonData, encoding: .utf8),
              let encoded = jsonStr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let vk = try? await getJSON("https://u.y.qq.com/cgi-bin/musicu.fcg?format=json&data=\(encoded)", headers: headers),
              let vd = vk as? [String: Any],
              let r0 = vd["req_0"] as? [String: Any],
              let rd = r0["data"] as? [String: Any],
              let info = (rd["midurlinfo"] as? [[String: Any]])?.first,
              let purl = info["purl"] as? String, !purl.isEmpty else { return nil }
        let url = purl.hasPrefix("http") ? purl : "https://ws.stream.qqmusic.qq.com/" + purl
        return ExternalAudio(source: "QQ音乐", url: url, bitrate: 128)
    }

    static func kuwo(_ t: Track) async -> ExternalAudio? {
        guard let kw = keyword(t) else { return nil }
        let u = "https://search.kuwo.cn/r.s?&correct=1&vipver=1&stype=comprehensive&encoding=utf8&rformat=json&mobi=1&show_copyright_off=1&searchapi=6&all=\(kw)"
        guard let j = try? await getJSON(u), let d = j as? [String: Any] else { return nil }
        let content = d["content"] as? [[String: Any]] ?? []
        let musicpage = content.count > 1 ? content[1]["musicpage"] as? [String: Any] : nil
        let abslist = musicpage?["abslist"] as? [[String: Any]] ?? []
        var rid: String?
        for item in abslist.prefix(5) {
            let title = item["SONGNAME"] as? String ?? ""
            let artist = item["ARTIST"] as? String ?? ""
            // 酷我 DURATION 可能是字符串（"269"）、整数或浮点，统一按秒解析
            let rawDur = item["DURATION"]
            let durSec: Double
            if let d = rawDur as? Int { durSec = Double(d) }
            else if let d = rawDur as? Double { durSec = d }
            else if let s = rawDur as? String { durSec = Double(s) ?? 0 }
            else { durSec = 0 }
            let dur = Int(durSec * 1000)
            if matches(t, title: title, artist: artist, durationMS: dur) {
                let musicrid = item["MUSICRID"] as? String ?? ""
                if let r = musicrid.split(separator: "_").last {
                    rid = String(r)
                }
                break
            }
        }
        guard let rid else { return nil }
        guard let txt = try? await getText("https://antiserver.kuwo.cn/anti.s?type=convert_url&format=mp3&response=url&rid=MUSIC_\(rid)", ua: kuwoUA) else { return nil }
        let uu = txt.components(separatedBy: CharacterSet.whitespacesAndNewlines).first { $0.hasPrefix("http") } ?? ""
        guard !uu.isEmpty else { return nil }
        // 酷我对部分版权受限歌曲不给正片，而是给一段 4 秒左右的语音占位文件
        // （「当前歌曲仅在酷我音乐手机端最新版可播放」），体积远小于正常音轨。
        // 用 Range 探针只读响应头拿总字节数，按「总字节数 < 期望秒数 × 8000」判为占位（与 PC 端一致），
        // 命中就返回 nil，让 QQ/酷狗/汽水等其它音源继续兜底，绝不把语音当歌唱。
        if await looksLikeKuwoNotice(uu, durationMs: t.durationMs) { return nil }
        return ExternalAudio(source: "酷我音乐", url: uu, bitrate: nil)
    }

    /// 判断酷我直链是不是「语音提示占位文件」而不是正片。
    /// 探测失败或服务器不给总长度时一律返回 false（宁可放，不误杀）。
    private static func looksLikeKuwoNotice(_ url: String, durationMs: Int) async -> Bool {
        let expected = Double(durationMs) / 1000
        guard expected > 30, let u = URL(string: url) else { return false }
        var req = URLRequest(url: u)
        req.timeoutInterval = 6
        req.setValue("bytes=0-98303", forHTTPHeaderField: "Range")
        req.setValue(kuwoUA, forHTTPHeaderField: "User-Agent")
        // bytes(for:) 只拿到响应头，不消费正文，随即释放取消任务，不会把整首歌下载下来
        guard let (_, resp) = try? await URLSession.shared.bytes(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200 || http.statusCode == 206 else { return false }
        var total: Int?
        if let cr = http.value(forHTTPHeaderField: "Content-Range"),
           let slash = cr.lastIndex(of: "/") {
            // 格式：bytes 0-98303/181521（"/*" 表示总长度未知）
            let raw = cr[cr.index(after: slash)...].trimmingCharacters(in: .whitespaces)
            total = Int(raw)
        }
        if total == nil || (total ?? 0) <= 0 {
            let len = http.expectedContentLength
            if len > 0 { total = Int(len) }
        }
        if total == nil || (total ?? 0) <= 0,
           let s = http.value(forHTTPHeaderField: "Content-Length"), let v = Int(s), v > 0 {
            total = v
        }
        guard let total, total > 0 else { return false }
        return Double(total) < expected * 8_000
    }

    private static func getJSON(_ url: String, ua: String? = nil, headers: [String: String] = [:]) async throws -> Any {
        var req = URLRequest(url: URL(string: url)!)
        req.timeoutInterval = 10
        req.setValue(ua ?? userAgent, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let code = (resp as? HTTPURLResponse)?.statusCode, code >= 400 {
            throw NSError(domain: "ext", code: code, userInfo: nil)
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    private static func getText(_ url: String, ua: String) async throws -> String {
        var req = URLRequest(url: URL(string: url)!)
        req.timeoutInterval = 15
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        return String(data: data, encoding: .utf8) ?? ""
    }
}
