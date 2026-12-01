import Foundation

/// 网络诊断计数：GET / POST 各自的成功、重试、失败次数（用于判断是不是链路问题）
enum NetDiag {
    private static let key = "youyou.netdiag"

    static var snapshot: [String: Int] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    static func bump(_ name: String) {
        var d = snapshot
        d[name] = (d[name] ?? 0) + 1
        UserDefaults.standard.set(d, forKey: key)
    }

    static func text() -> String {
        let d = snapshot
        let getOK = d["get.ok"] ?? 0, getRetry = d["get.retry"] ?? 0, getFail = d["get.fail"] ?? 0
        let postOK = d["post.ok"] ?? 0, postRetry = d["post.retry"] ?? 0, postFail = d["post.fail"] ?? 0
        return "读取网络：成功 \(getOK) 次 · 重试 \(getRetry) 次 · 失败 \(getFail) 次\n提交网络：成功 \(postOK) 次 · 重试 \(postRetry) 次 · 失败 \(postFail) 次"
    }

    /// 接口路径翻译成人话
    private static func friendly(_ path: String) -> String {
        let map: [String: String] = [
            "/auth/login": "账号登录",
            "/auth/code": "验证码",
            "/auth/register": "注册账号",
            "/auth/stream-token": "歌曲播放地址",
            "/audio": "音频中转",
            "/auth/lyric": "歌词",
            "/auth/push": "推送设置",
            "/auth/comment": "评论",
            "/auth/comments": "评论列表",
            "/auth/comment-delete": "删除评论",
            "/auth/saved": "收藏同步",
            "/auth/me": "个人资料",
            "/auth/profile": "个人资料",
            "/auth/playlists": "我的歌单",
            "/auth/plays": "播放记录",
            "/auth/audio-source": "音源账号",
            "/auth/qishui/feed": "热门音乐",
            "/auth/qishui/stream": "汽水原声",
            "/player-api/audio": "音频中转",
            "/search/qq": "QQ 音乐搜索",
        ]
        if let v = map[path] { return v }
        return "接口 " + path
    }


    private static let pathKey = "youyou.netdiag.paths"

    static func bumpPath(_ path: String, ok: Bool) {
        var d = UserDefaults.standard.dictionary(forKey: pathKey) as? [String: Int] ?? [:]
        let k = path + "|" + (ok ? "ok" : "fail")
        d[k] = (d[k] ?? 0) + 1
        UserDefaults.standard.set(d, forKey: pathKey)
    }

    /// 失败最多的 5 个接口，用来看清是「链路全挂」还是「某几个接口慢」
    static func pathText() -> String {
        let d = UserDefaults.standard.dictionary(forKey: pathKey) as? [String: Int] ?? [:]
        var fails: [(String, Int)] = []
        var oks: [String: Int] = [:]
        for (k, v) in d {
            let parts = k.split(separator: "|")
            if parts.count != 2 { continue }
            let path = String(parts[0])
            if parts[1] == "fail" { fails.append((path, v)) } else { oks[path, default: 0] += v }
        }
        if fails.isEmpty { return "所有接口都正常，没有失败记录" }
        return fails.sorted { $0.1 > $1.1 }.prefix(5)
            .map { "\(friendly($0.0))：失败 \($0.1) 次 / 成功 \(oks[$0.0] ?? 0) 次" }
            .joined(separator: "\n")
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: pathKey)
    }
}
