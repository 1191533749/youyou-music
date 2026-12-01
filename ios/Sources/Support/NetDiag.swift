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

    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
