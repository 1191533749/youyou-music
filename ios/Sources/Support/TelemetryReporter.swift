import Foundation
import UIKit

/// 设备遥测：App 启动时上报「安装/心跳」，统计后台据此展示设备数、DAU、版本/系统/机型分布
enum TelemetryReporter {
    static func reportOnce() {
        Task {
            let d = UserDefaults.standard
            let deviceKey = "yy.deviceId", installKey = "yy.installId"
            var device = d.string(forKey: deviceKey) ?? ""
            if device.isEmpty {
                device = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                d.set(device, forKey: deviceKey)
            }
            var install = d.string(forKey: installKey) ?? ""
            if install.isEmpty {
                install = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                d.set(install, forKey: installKey)
            }
            let installed = d.bool(forKey: "yy.telemetryInstalled")
            let event = installed ? "heartbeat" : "install"
            let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "5.2.1"
            let os = "iOS " + UIDevice.current.systemVersion
            let arch = UIDevice.current.model
            let tz = TimeZone.current.identifier
            let lang = Locale.preferredLanguages.first ?? "zh-CN"
            let mem = Int(ProcessInfo.processInfo.physicalMemory / 1024 / 1024 / 1024)
            let body: [String: Any] = [
                "device": device, "install": install, "event": event,
                "v": v, "os": os, "arch": arch, "mem": mem, "tz": tz, "lang": lang,
            ]
            _ = try? await YouyouAPI.request("/telemetry", method: "POST", body: body, token: nil, timeout: 8)
            if !installed { d.set(true, forKey: "yy.telemetryInstalled") }
        }
    }
}
