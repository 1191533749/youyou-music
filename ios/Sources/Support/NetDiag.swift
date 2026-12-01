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
        return "GET 成功 \(getOK) · 重试 \(getRetry) · 失败 \(getFail)\nPOST 成功 \(postOK) · 重试 \(postRetry) · 失败 \(postFail)"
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
        if fails.isEmpty { return "暂无失败记录" }
        return fails.sorted { $0.1 > $1.1 }.prefix(5)
            .map { "\($0.0)：失败 \($0.1) / 成功 \(oks[$0.0] ?? 0)" }
            .joined(separator: "\n")
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: pathKey)
    }
}
