import Foundation
import UserNotifications

enum Notify {
    static func remindLater() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            center.removePendingNotificationRequests(withIdentifiers: ["yy.comeback"])
            let content = UNMutableNotificationContent()
            content.title = "好久没听歌了"
            content.body = "悠悠音乐给你留了几首新歌，回来听听？"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3 * 86400, repeats: false)
            center.add(UNNotificationRequest(identifier: "yy.comeback", content: content, trigger: trigger))
        }
    }
}
