import SwiftUI
import UIKit

@main
struct YouyouApp: App {
    @StateObject private var session = Session()
    @StateObject private var player = PlayerEngine()
    @AppStorage("fx.theme") private var theme = "跟随系统"

    init() {
        UserDefaults.standard.register(defaults: [
            "fx.theme": "浅色",
            "fx.bgColor": "#F0F6FF",
            "fx.autoUpdate": true
        ])
        CrashReporter.shared.install()
        PushManager.shared.setup()
        TelemetryReporter.reportOnce()
        WidgetCommandObserver.shared.start()
        UITableView.appearance().backgroundColor = .clear
        UICollectionView.appearance().backgroundColor = .clear
        UIScrollView.appearance().backgroundColor = .clear
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(player)
                .tint(.red)
                .preferredColorScheme(scheme)
                .onAppear { applyWindowStyle(); ReminderScheduler.shared.bootstrap() }
                .onChange(of: theme) { _ in applyWindowStyle() }
        }
    }

    private func applyWindowStyle() {
        let style: UIUserInterfaceStyle
        switch theme {
        case "深色": style = .dark
        default: style = .light
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
    }

    private var scheme: ColorScheme? {
        theme == "深色" ? .dark : .light
    }
}
