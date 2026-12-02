import Foundation
import UIKit
import SwiftUI

/// 一键网络诊断：逐个打关键接口并测耗时，生成可直接发给开发者的报告
enum DiagRunner {
    static func run(token: String?, progress: ((String) -> Void)? = nil) async -> String {
        var lines: [String] = []
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        lines.append("悠悠音乐 iOS 网络诊断报告")
        lines.append("版本 \(v) (build \(b)) · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion) · \(UIDevice.current.model)")
        lines.append("时间 \(df.string(from: Date()))")
        lines.append("")

        var done = 0
        let total = 8
        func probe(_ name: String, _ op: () async -> Bool) async {
            progress?("正在检测：\(name)（\(done + 1)/\(total)）")
            let t0 = Date()
            let ok = await op()
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            lines.append("\(ok ? "OK " : "FAIL") \(name) · \(ms)ms")
            done += 1
        }

        lines.append("— 接口连通性（单次请求，含重试）—")
        await probe("GET /search/qq") {
            (try? await YouyouAPI.request("/search/qq?q=%E6%99%B4%E5%A4%A9&limit=1")) != nil
        }
        if let token {
            await probe("GET /auth/me") { (try? await YouyouAPI.me(token: token)) != nil }
            await probe("GET /auth/favorites") { (try? await YouyouAPI.favorites(token: token)) != nil }
            await probe("GET /auth/playlists") { (try? await YouyouAPI.playlists(token: token)) != nil }
            await probe("GET /auth/saved") { (try? await YouyouAPI.request("/auth/saved", token: token)) != nil }
            await probe("GET /auth/stream-token（QQ 曲目）") {
                (try? await YouyouAPI.request("/auth/stream-token?id=-1&name=%E6%99%B4%E5%A4%A9&artist=%E5%91%A8%E6%9D%B0%E4%BC%A6&mid=0039MnYb0qxYhV", token: token)) != nil
            }
            await probe("GET /auth/stream-token（网易云曲目）") {
                (try? await YouyouAPI.request("/auth/stream-token?id=186016&fast=1&name=%E6%99%B4%E5%A4%A9&artist=%E5%91%A8%E6%9D%B0%E4%BC%A6", token: token, timeout: 8)) != nil
            }
            await probe("GET /auth/comments") {
                (try? await YouyouAPI.request("/auth/comments?trackId=186016")) != nil
            }
        } else {
            lines.append("（未登录，跳过账号相关接口）")
        }

        lines.append("")
        lines.append("— 累计计数 —")
        lines.append(NetDiag.text())
        lines.append("— 失败最多的接口 —")
        lines.append(NetDiag.pathText())
        lines.append("")
        lines.append("把这份报告发给开发者即可定位问题。")
        return lines.joined(separator: "\n")
    }
}

struct DiagReportSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("诊断报告")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
                ToolbarItem(placement: .bottomBar) {
                    HStack {
                        Button(copied ? "已复制" : "复制") {
                            UIPasteboard.general.string = text
                            copied = true
                        }
                        ShareLink(item: text) { Text("发送给开发者") }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
