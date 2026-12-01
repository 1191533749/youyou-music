import Foundation
import UIKit
import UserNotifications

/// 推送：由后台配置内容（标题/文案/链接/定时/静默时段），客户端在进入后台时安排本地系统通知。
/// 规则：用户超过 delayHours 没打开才弹；22:00-07:00 为用户设定的夜间静默时段时不打扰；
/// 点通知打开 App 并按链接跳到歌曲或歌单。
final class PushManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PushManager()

    private let lastOpenKey = "yy.push.lastOpen"
    private let shownKey = "yy.push.shownId"
    private let configKey = "yy.push.config"
    private let identifier = "yy.push.main"

    struct Config: Codable {
        var id: String
        var title: String
        var body: String
        var link: String
        var mode: String
        var showAt: Double
        var quietStart: Int
        var quietEnd: Int
        var delayHours: Int
        var updatedAt: Double
    }

    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.onForeground()
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.onBackground()
        }
        if let saved = loadConfig() {
            cached = saved
        }
    }

    private var cached: Config?

    /// 从服务端拉取最新推送配置（App 启动/回前台时调用）
    func refresh(token: String?) async {
        guard let token else { return }
        guard let d = try? await YouyouAPI.request("/auth/push", token: token),
              let raw = d["push"] as? [String: Any],
              let id = raw["id"] as? String else { return }
        let cfg = Config(
            id: id,
            title: raw["title"] as? String ?? "",
            body: raw["body"] as? String ?? "",
            link: raw["link"] as? String ?? "",
            mode: raw["mode"] as? String ?? "immediate",
            showAt: (raw["showAt"] as? NSNumber)?.doubleValue ?? 0,
            quietStart: (raw["quietStart"] as? NSNumber)?.intValue ?? 22,
            quietEnd: (raw["quietEnd"] as? NSNumber)?.intValue ?? 7,
            delayHours: (raw["delayHours"] as? NSNumber)?.intValue ?? 6,
            updatedAt: (raw["updatedAt"] as? NSNumber)?.doubleValue ?? 0
        )
        cached = cfg
        if let e = try? JSONEncoder().encode(cfg) { UserDefaults.standard.set(e, forKey: configKey) }
        // 立即推送：保存后约 8 秒就弹，前台/后台/锁屏都能收到（不需要等“未打开时长”）
        if cfg.mode == "immediate" {
            fireImmediate(cfg)
        }
    }

    private func fireImmediate(_ cfg: Config) {
        guard UserDefaults.standard.string(forKey: shownKey) != cfg.id else { return }
        let content = UNMutableNotificationContent()
        content.title = "悠悠音乐"
        content.body = cfg.body.isEmpty ? (recallBodies.randomElement() ?? "来听首歌吧") : cfg.body
        content.sound = .default
        content.userInfo = ["link": cfg.link]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 8, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request) { _ in }
        UserDefaults.standard.set(cfg.id, forKey: shownKey)
    }

    private func loadConfig() -> Config? {
        guard let d = UserDefaults.standard.data(forKey: configKey),
              let c = try? JSONDecoder().decode(Config.self, from: d) else { return nil }
        return c
    }

    private func onForeground() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastOpenKey)
        // 定时推送关了 App 就取消；立即推送保留（前台也会弹横幅，方便测试）
        if (cached ?? loadConfig())?.mode != "immediate" {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
        }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [recallIdentifier])
    }

    private func onBackground() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastOpenKey)
        scheduleIfNeeded()
    }

    private let recallIdentifier = "yy.push.recall"
    private let recallTitles = [
        "夜深了，来首安静的歌",
        "该休息啦，听首歌放松一下",
        "好久没听歌了，回来坐坐",
        "今天想听点什么？",
        "悠悠音乐等你回来",
    ]
    private let recallBodies = [
        "忙碌一整天，给自己放一首喜欢的歌",
        "把喜欢的歌完整地听下去",
        "换首新歌，换种心情",
        "已为你准备好推荐，点开就听",
        "安静听一会儿歌，休息一下",
    ]

    /// 内置召回：超过 6 小时没打开 App 就弹一条（不需要后台配置），22:00-07:00 不打扰
    private func scheduleBuiltinRecall() {
        let now = Date()
        let lastOpen = UserDefaults.standard.double(forKey: lastOpenKey)
        var fire = now.addingTimeInterval(60)
        if lastOpen > 0 {
            let idleFire = Date(timeIntervalSince1970: lastOpen + 6 * 3600)
            fire = idleFire > now ? idleFire : now.addingTimeInterval(60)
        }
        fire = adjustForQuietHours(fire, start: 22, end: 7)
        guard fire > now else { return }
        let content = UNMutableNotificationContent()
        content.title = recallTitles.randomElement() ?? "来听首歌吧"
        content.body = recallBodies.randomElement() ?? "把喜欢的歌完整地听下去"
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
        let request = UNNotificationRequest(identifier: recallIdentifier, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [recallIdentifier])
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    private func scheduleIfNeeded() {
        guard let cfg = cached ?? loadConfig(), !cfg.title.isEmpty else {
            // 后台没配推送时，用内置召回兜底
            scheduleBuiltinRecall()
            return
        }
        if UserDefaults.standard.string(forKey: shownKey) == cfg.id { return }

        let now = Date()
        let lastOpen = UserDefaults.standard.double(forKey: lastOpenKey)
        var fire = now.addingTimeInterval(8)
        if cfg.mode == "immediate" {
            fire = now.addingTimeInterval(8)
        } else if cfg.showAt > 0 {
            let scheduled = Date(timeIntervalSince1970: cfg.showAt / 1000)
            fire = max(scheduled, now.addingTimeInterval(8))
        } else if lastOpen > 0 {
            let idleFire = Date(timeIntervalSince1970: lastOpen + Double(cfg.delayHours) * 3600)
            if idleFire > now { fire = idleFire }
        }
        guard fire > now.addingTimeInterval(5) else { return }
        // 夜间静默：落在静默时段就顺延到静默结束
        fire = adjustForQuietHours(fire, start: cfg.quietStart, end: cfg.quietEnd)

        let content = UNMutableNotificationContent()
        content.title = "悠悠音乐"
        content.body = cfg.body.isEmpty ? (recallBodies.randomElement() ?? "来听首歌吧") : cfg.body
        content.sound = .default
        content.userInfo = ["link": cfg.link]
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request) { _ in }
        UserDefaults.standard.set(cfg.id, forKey: shownKey)
    }

    private func adjustForQuietHours(_ date: Date, start: Int, end: Int) -> Date {
        guard start != end else { return date }
        let cal = Calendar.current
        let hour = cal.component(.hour, from: date)
        let inQuiet: Bool
        if start < end { inQuiet = hour >= start && hour < end }
        else { inQuiet = hour >= start || hour < end }
        guard inQuiet else { return date }
        var comps = cal.dateComponents([.year, .month, .day], from: date)
        if hour >= start && start > end {
            // 跨天静默：顺延到明天 end 点
            comps.day = (comps.day ?? 1) + 1
        }
        comps.hour = end
        comps.minute = 0
        comps.second = 0
        return cal.date(from: comps) ?? date
    }

    // MARK: - 点击通知

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let link = response.notification.request.content.userInfo["link"] as? String ?? ""
        if !link.isEmpty {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Notification.Name("yy.openLink"), object: link)
            }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
