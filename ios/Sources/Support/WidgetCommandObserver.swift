import Foundation

/// 接收小组件扩展进程发来的 Darwin 通知，把命令转成 App 内通知
final class WidgetCommandObserver {
    static let shared = WidgetCommandObserver()
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let note = "asia.ytw.youyou.widget.cmd" as CFString
        CFNotificationCenterAddObserver(
            center,
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                let self2 = Unmanaged<WidgetCommandObserver>.fromOpaque(observer).takeUnretainedValue()
                self2.route()
            },
            note,
            nil,
            .deliverImmediately
        )
    }

    private func route() {
        DispatchQueue.main.async {
            if let cmd = WidgetCommandCenter.takeCommand() {
                WidgetCommandCenter.clearCommand()
                NotificationCenter.default.post(name: Notification.Name("yy.widgetCommand"), object: cmd)
            }
        }
    }
}
