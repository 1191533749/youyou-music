import Foundation

/// 后台配置的启动弹窗卡片广告：App 启动后 1~2 秒弹出，可关闭、可点卡片跳转链接。
/// 配置来自 `/auth/ad`；后台停用 / 过期 / 无内容时接口返回 ad:null，这里就不弹。
final class AdManager {
    static let shared = AdManager()
    private init() {}

    struct Ad: Codable, Identifiable, Equatable {
        var id: String
        var title: String
        var subtitle: String
        var image: String
        var buttonText: String
        var link: String
        var mode: String     // once：每条广告只弹一次；daily：每天一次；every：每次启动
        var startAt: Double  // 毫秒时间戳，0 表示不限
        var endAt: Double
        var updatedAt: Double
    }

    private let configKey = "yy.ad.config"
    private let shownKey = "yy.ad.shownId"
    private let dayKey = "yy.ad.lastDay"

    private var cached: Ad?

    /// 图片地址：后台既可填绝对地址，也可填本站相对路径（/player-api/auth/ad-image/xxx）
    static func resolveImageURL(_ raw: String) -> URL? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if s.hasPrefix("http://") || s.hasPrefix("https://") { return URL(string: s) }
        if s.hasPrefix("/") { return URL(string: "https://yy.ytw.asia" + s) }
        return URL(string: s)
    }

    /// 从服务端拉取当前生效的广告配置；没配置 / 已停用 / 已过期返回 nil（并清掉本地缓存）。
    /// 广告属于锦上添花，这里只发一次不带重试的快速请求，失败了就当没有广告，拖慢启动。
    func refresh() async -> Ad? {
        let ts = Int(Date().timeIntervalSince1970)
        guard let url = URL(string: YouyouAPI.base + "/auth/ad?t=\(ts)") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue(YouyouAPI.appKey, forHTTPHeaderField: "x-yy-app")
        req.setValue("application/json", forHTTPHeaderField: "accept")
        // 带上登录凭证：后台可把广告设为「仅指定用户可见」，服务端据此识别当前账号
        if let token = YouyouAPI.authToken, !token.isEmpty {
            req.setValue(token, forHTTPHeaderField: "x-yy-auth")
        }
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        guard let raw = j["ad"] as? [String: Any], !raw.isEmpty else {
            cached = nil
            UserDefaults.standard.removeObject(forKey: configKey)
            return nil
        }
        let ad = Ad(
            id: raw["id"] as? String ?? "",
            title: raw["title"] as? String ?? "",
            subtitle: raw["subtitle"] as? String ?? "",
            image: raw["image"] as? String ?? "",
            buttonText: raw["buttonText"] as? String ?? "",
            link: raw["link"] as? String ?? "",
            mode: raw["mode"] as? String ?? "once",
            startAt: (raw["startAt"] as? NSNumber)?.doubleValue ?? 0,
            endAt: (raw["endAt"] as? NSNumber)?.doubleValue ?? 0,
            updatedAt: (raw["updatedAt"] as? NSNumber)?.doubleValue ?? 0
        )
        guard !ad.id.isEmpty else { return nil }
        cached = ad
        if let e = try? JSONEncoder().encode(ad) { UserDefaults.standard.set(e, forKey: configKey) }
        return ad
    }

    /// 本次启动是否应该弹出该广告
    func shouldShow(_ ad: Ad) -> Bool {
        let now = Date().timeIntervalSince1970 * 1000
        if ad.startAt > 0 && now < ad.startAt { return false }
        if ad.endAt > 0 && now > ad.endAt { return false }
        if ad.title.isEmpty && ad.subtitle.isEmpty && ad.image.isEmpty { return false }
        if ad.mode == "every" { return true }
        if ad.mode == "daily" {
            return UserDefaults.standard.string(forKey: dayKey) != Self.dayString()
        }
        // once：同一条广告只弹一次；后台重新保存后 id 变化 → 重新弹
        return UserDefaults.standard.string(forKey: shownKey) != ad.id
    }

    /// 记录已展示（弹出时立即调用，避免同一次启动反复弹）
    func markShown(_ ad: Ad) {
        UserDefaults.standard.set(ad.id, forKey: shownKey)
        if ad.mode == "daily" {
            UserDefaults.standard.set(Self.dayString(), forKey: dayKey)
        }
    }

    private static func dayString() -> String {
        let f = DateFormatter()
        f.calendar = Calendar.current
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}
