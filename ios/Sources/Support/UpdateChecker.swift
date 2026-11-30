import Foundation
import SwiftUI

struct UpdateInfo: Identifiable {
    let id = UUID()
    let version: String
    let notes: String
    let url: String
}

enum UpdateChecker {
    static let manifestURL = "https://yy.ytw.asia/update/ios.json?t=\(Int(Date().timeIntervalSince1970))"

    static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
    }

    static func check() async -> UpdateInfo? {
        guard let url = URL(string: manifestURL) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let version = j["version"] as? String ?? ""
        let notes = j["notes"] as? String ?? ""
        let download = j["url"] as? String ?? ""
        guard !version.isEmpty, !download.isEmpty else { return nil }
        guard compare(version, currentVersion) > 0 else { return nil }
        return UpdateInfo(version: version, notes: notes, url: download)
    }

    private static func compare(_ a: String, _ b: String) -> Int {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y ? 1 : -1 }
        }
        return 0
    }
}
