import Foundation
import UserNotifications

final class ReminderScheduler {
    static let shared = ReminderScheduler()
    private let key = "yy.reminder.toppedUpAt"
    private let messages = [
        ("该听歌了", "悠悠音乐给你留了一首歌，来听听？"),
        ("今天想听什么", "随机推一首，说不定正好合你口味"),
        ("耳朵该充电了", "来悠悠音乐听两首，放松一下"),
        ("夜深了", "睡前听一首慢歌吧"),
        ("新的一天", "用一首歌开机")
    ]

    func bootstrap() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            self.topUp()
        }
    }

    /// 补足未来 14 天的随机提醒；每次启动只补一次，避免重复排。
    func topUp() {
        let center = UNUserNotificationCenter.current()
        let last = UserDefaults.standard.double(forKey: key)
        if Date().timeIntervalSince1970 - last < 3600 { return }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key)

        center.removePendingNotificationRequests(withIdentifiers: (0..<14).map { "yy.remind.\($0)" })

        let cal = Calendar.current
        for i in 0..<14 {
            guard let day = cal.date(byAdding: .day, value: i + 1, to: Date()) else { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: day)
            comps.hour = Int.random(in: 9...22)
            comps.minute = Int.random(in: 0...59)

            let content = UNMutableNotificationContent()
            let m = messages.randomElement()!
            content.title = m.0
            content.body = m.1
            content.sound = .default

            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(identifier: "yy.remind.\(i)", content: content, trigger: trigger)
            center.add(req, withCompletionHandler: nil)
        }
    }
}
