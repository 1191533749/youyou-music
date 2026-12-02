import Foundation
import AppIntents

/// 小组件按钮意图：openAppWhenRun=true
/// - App 正在运行（后台播放/刚用过）→ 系统把意图直接交给 App 进程执行，不打开界面
/// - App 没运行 → 系统自动打开 App 并执行（汽水音乐同款逻辑）
enum WidgetIntentSupport {
    static func deliver(_ command: String) {
        // 先落盘：App 冷启动时可能还没挂上通知监听，onAppear 时补执行
        UserDefaults.standard.set(command, forKey: "yy.pendingWidgetCmd")
        NotificationCenter.default.post(name: Notification.Name("yy.widgetCommand"), object: command)
    }
}

struct PrevIntent: AppIntent {
    static var title: LocalizedStringResource = "上一首"
    static var openAppWhenRun: Bool = true
    func perform() async throws -> some IntentResult {
        WidgetIntentSupport.deliver("prev")
        return .result()
    }
}

struct NextIntent: AppIntent {
    static var title: LocalizedStringResource = "下一首"
    static var openAppWhenRun: Bool = true
    func perform() async throws -> some IntentResult {
        WidgetIntentSupport.deliver("next")
        return .result()
    }
}

struct PlayPauseIntent: AppIntent {
    static var title: LocalizedStringResource = "播放/暂停"
    static var openAppWhenRun: Bool = true
    func perform() async throws -> some IntentResult {
        WidgetIntentSupport.deliver("playpause")
        return .result()
    }
}

struct LikeIntent: AppIntent {
    static var title: LocalizedStringResource = "喜欢"
    static var openAppWhenRun: Bool = true
    func perform() async throws -> some IntentResult {
        WidgetIntentSupport.deliver("like")
        return .result()
    }
}
