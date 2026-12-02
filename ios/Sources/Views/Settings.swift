import SwiftUI
import UIKit

struct FavoriteRow: View {
    let ref: FavoriteRef
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CoverView(url: ref.cover, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(ref.name).font(.body).lineLimit(1)
                Text(ref.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

struct YouyouPlaylistDetailView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: PlayerEngine
    let playlistId: Int
    let name: String
    @State private var refs: [FavoriteRef] = []
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        List {
            if failed {
                VStack(spacing: 10) {
                    Text("加载失败，请重试").foregroundColor(.secondary)
                    Button("重新加载") { Task { await reload() } }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
            if refs.isEmpty && !loading && !failed { Text("这个歌单还是空的。").foregroundColor(.secondary) }
            ForEach(refs) { ref in
                FavoriteRow(ref: ref) {
                    if let t = track(from: ref) { player.play([t], startAt: 0) }
                }
            }
            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
    }

    private func cacheKey() -> String { "youyou.playlistDetail.\(playlistId)" }

    private func loadCache() {
        guard let d = UserDefaults.standard.data(forKey: cacheKey()),
              let list = try? JSONDecoder().decode([FavoriteRef].self, from: d) else { return }
        if refs.isEmpty { refs = list }
    }

    private func saveCache() {
        if let d = try? JSONEncoder().encode(refs) { UserDefaults.standard.set(d, forKey: cacheKey()) }
    }

    private func reload() async {
        guard let token = session.token else {
            loading = false
            failed = true
            return
        }
        loadCache()
        loading = true
        failed = false
        var lastError: Error?
        for attempt in 0..<3 {
            do {
                refs = try await YouyouAPI.playlistDetail(token: token, id: playlistId)
                saveCache()
                loading = false
                return
            } catch {
                lastError = error
                if attempt < 2 { try? await Task.sleep(nanoseconds: UInt64(700_000_000) * UInt64(attempt + 1)) }
            }
        }
        _ = lastError
        // 三次都失败：有本地缓存就继续显示缓存，没有才提示失败
        failed = refs.isEmpty
        loading = false
    }
}

struct UpdateSheet: View {
    let info: UpdateInfo
    @Environment(\.dismiss) private var dismiss
    @State private var downloading = false
    @State private var progress: Double = 0
    @State private var localFile: URL?
    @State private var errorText = ""
    @State private var share = false

    var body: some View {
        VStack(spacing: 16) {
            Text("发现新版本 \(info.version)").font(.title3.bold())
            ScrollView {
                Text(info.notes).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 190)

            if downloading {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("正在 App 内下载…").font(.caption).foregroundColor(.secondary)
                }
            }

            if localFile != nil {
                Text("下载完成，可保存到「文件」或分享给全能签等签名工具")
                    .font(.footnote).foregroundColor(.secondary).multilineTextAlignment(.center)
                Button {
                    share = true
                } label: {
                    Text("分享 / 保存到文件")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.green)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                }
            } else {
                Button {
                    Task { await startDownload() }
                } label: {
                    Text(downloading ? "下载中…" : "App 内下载")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.red)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                }
                .disabled(downloading)
            }

            if !errorText.isEmpty { Text(errorText).font(.footnote).foregroundColor(.red) }
            Button("稍后") { dismiss() }
        }
        .padding()
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $share) {
            if let f = localFile { ShareSheet(items: [f]) }
        }
    }

    private func startDownload() async {
        guard let url = URL(string: info.url) else { errorText = "下载地址无效"; return }
        downloading = true
        progress = 0
        errorText = ""
        let fm = FileManager.default
        let dir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Updates", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent("Youyou-update-\(info.version).ipa")
        do {
            let (tmp, _) = try await URLSession.shared.download(from: url)
            if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
            try fm.moveItem(at: tmp, to: dest)
            await MainActor.run {
                localFile = dest
                downloading = false
            }
        } catch {
            await MainActor.run {
                errorText = "下载失败：" + error.localizedDescription
                downloading = false
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: PlayerEngine
    @Environment(\.dismiss) private var dismiss

    @AppStorage("fx.theme") private var theme = "浅色"
    @Environment(\.colorScheme) private var scheme
    @AppStorage("fx.bgColor") private var bgColor = "#FFFFFF"
    @AppStorage("fx.showTranslation") private var showTranslation = true
    @AppStorage("fx.autoUpdate") private var autoUpdate = true
    @AppStorage("fx.sleepMinutes") private var sleepMinutes = 0
    @AppStorage("fx.autoplay") private var autoplayOn = true
    @AppStorage("fx.playerStyle") private var playerStyle = "默认"

    @State private var cacheText = "计算中…"
    @State private var update: UpdateInfo?
    @State private var checking = false
    @State private var alert = ""
    @State private var showDelete = false
    @State private var showEmail = false
    @State private var diagnosing = false
    @State private var showDiag = false
    @State private var diagProgress = ""
    @State private var diagReport = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("播放") {
                    Picker("音质", selection: Binding(get: { player.requestedLevel }, set: { player.setQuality($0) })) {
                        ForEach(QualityLevel.allCases) { q in
                            Text(q.label).tag(q)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Picker("音效", selection: Binding(get: { player.soundEffect }, set: { player.setEffect($0) })) {
                        ForEach(SoundEffect.allCases) { e in Text(e.rawValue).tag(e) }
                    }
                    .pickerStyle(.navigationLink)
                    Picker("定时", selection: Binding(
                        get: { (player.sleepRemaining ?? 0) / 60 },
                        set: { player.setSleepTimer(minutes: $0) }
                    )) {
                        Text("关闭").tag(0)
                        Text("15 分钟").tag(15)
                        Text("30 分钟").tag(30)
                        Text("60 分钟").tag(60)
                        Text("90 分钟").tag(90)
                    }
                    .pickerStyle(.navigationLink)
                }

                Section("外观") {
                    Picker("主题", selection: $theme) {
                        Text("浅色").tag("浅色")
                        Text("深色").tag("深色")
                    }
                    .pickerStyle(.navigationLink)
                    if scheme == .dark {
                        LabeledContent("背景", value: "深色模式不适用")
                            .foregroundColor(.secondary)
                    } else {
                        Picker("背景", selection: $bgColor) {
                            ForEach(ThemeBackground.presets, id: \.1) { name, hex in
                                Text(name).tag(hex)
                            }
                        }
                    .pickerStyle(.navigationLink)
                    }
                    Picker("播放样式", selection: $playerStyle) {
                        ForEach(["默认", "黑胶", "沉浸"], id: \.self) { Text($0) }
                    }
                    .pickerStyle(.navigationLink)
                    Toggle("歌词翻译", isOn: $showTranslation)
                    Toggle("自动播放", isOn: $autoplayOn)
                }

                Section("存储") {
                    Button {
                        clearCache()
                    } label: {
                        HStack {
                            Text("清理资源")
                            Spacer()
                            Text(cacheText).foregroundColor(.secondary)
                        }
                    }
                }

                Section("账号") {
                    if let p = session.profile {
                        LabeledContent("当前账号", value: p.nickname)
                        LabeledContent("绑定邮箱", value: p.email)
                    }
                    Button("更换邮箱") {
                        showEmail = true
                    }
                    Button("退出登录", role: .destructive) {
                        Task { await session.logout(); dismiss() }
                    }
                    Button("注销账号", role: .destructive) {
                        showDelete = true
                    }
                }

                Section("更新") {
                    Button(checking ? "检查中…" : "检查更新") {
                        Task {
                            checking = true
                            let found = await UpdateChecker.check()
                            checking = false
                            if let found {
                                update = found
                            } else {
                                alert = "已是最新版本（v\(UpdateChecker.currentVersion)）"
                            }
                        }
                    }
                    .disabled(checking)
                    Toggle("自动检查", isOn: $autoUpdate)
                    LabeledContent("当前版本", value: UpdateChecker.currentVersion)
                }

                Section("诊断") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(NetDiag.text())
                        Text(NetDiag.pathText())
                    }
                    .font(.footnote)
                    .foregroundColor(.secondary)

                    Button(diagnosing ? "诊断中…" : "开始诊断") {
                        Task {
                            diagnosing = true
                            diagProgress = "正在检测…"
                            diagReport = await DiagRunner.run(token: session.token) { diagProgress = $0 }
                            diagnosing = false
                            showDiag = true
                        }
                    }
                    .disabled(diagnosing)
                    if diagnosing {
                        Text(diagProgress).font(.caption).foregroundColor(.secondary)
                    }

                    Button("重置统计") { NetDiag.reset() }
                        .foregroundColor(.red)
                }

                Section("官网") {
                    Button {
                        if let u = URL(string: "https://yy.ytw.asia/") { UIApplication.shared.open(u) }
                    } label: {
                        HStack {
                            Text("悠悠官网")
                            Spacer()
                            Text("yy.ytw.asia").font(.footnote).foregroundColor(.secondary)
                            Image(systemName: "arrow.up.right.square").font(.footnote).foregroundColor(.secondary)
                        }
                    }
                }

                Section("开发者") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Image("dev_avatar")
                                .resizable()
                                .scaledToFill()
                                .frame(width: 58, height: 58)
                                .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text("瓜瓜（小鱼）").font(.headline)
                                Text("软件开发工程师").font(.caption).foregroundColor(.secondary)
                            }
                        }
                        Text("全栈工程师，独立完成悠悠音乐从客户端到服务端的全部设计与开发。")
                            .font(.footnote).foregroundColor(.secondary)
                        Text("主要项目")
                            .font(.caption.bold()).foregroundColor(.secondary).padding(.top, 2)
                        devLine("悠悠音乐 Windows 客户端", "Electron + React + TypeScript，封装 mpv 音频内核，自研多音源聚合与严格匹配（时长、标题、版本、艺人四重校验）")
                        devLine("账号体系与官网", "Node.js 服务：邮箱验证码登录、令牌鉴权、收藏与歌单同步、评论与图床上传")
                        devLine("一起听实时同步", "WebSocket 房间服务：同步播放、聊天、礼物与余额结算")
                        devLine("悠悠音乐 iOS 客户端", "SwiftUI + AVAudioEngine：十段均衡器、逐行歌词、离线下载、漫游预存、桌面小组件交互控制")
                        devLine("多音源聚合引擎", "QQ 会员 / 网易云 / 酷我 / 酷狗 / 汽水 / gdstudio 全音源并行抢跑，2 秒内必出声音")
                        devLine("音源协议研究", "网易云 weapi / eapi 加解密；汽水音乐（抖音 Luna）H5 解链与整曲校验；QQ 会员直链解析")
                        devLine("运营后台与统计", "PHP 管理后台（推送/评论/音源账号）+ 设备统计看板（安装/DAU/版本/机型分布）")
                        Text("技术栈")
                            .font(.caption.bold()).foregroundColor(.secondary).padding(.top, 2)
                        Text("C / C++ · C# · TypeScript / JavaScript · Swift · Python · SQL · Shell；熟悉 Linux 运维、Nginx、MySQL、抓包与协议分析。")
                            .font(.footnote).foregroundColor(.secondary)
                        HStack(spacing: 6) {
                            Image(systemName: "link").font(.caption).foregroundColor(.secondary)
                            Text("github.com/1191533749").font(.caption).foregroundColor(.secondary)
                        }
                        HStack(spacing: 6) {
                            Image(systemName: "bubble.left.fill").font(.caption).foregroundColor(.secondary)
                            Text("QQ：1191533749").font(.caption).foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .scrollContentBackground(.hidden)
            .listRowBackground(rowBox)
            .background(scheme == .dark ? Color.clear : Color(hex: bgColor))
            .alert(alert, isPresented: Binding(get: { !alert.isEmpty }, set: { if !$0 { alert = "" } })) {
                Button("好") { alert = "" }
            }
            .scrollContentBackground(.hidden)
            .id(theme + bgColor)
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                cacheText = formatted(documentsSize())
                if let r = player.sleepRemaining { sleepMinutes = max(1, r / 60) } else { sleepMinutes = 0 }
            }
            .sheet(item: $update) { UpdateSheet(info: $0) }
            .sheet(isPresented: $showDiag) {
                DiagReportSheet(text: diagReport)
            }
            .sheet(isPresented: $showDelete) {
                DeleteAccountView()
                    .environmentObject(session)
            }
            .sheet(isPresented: $showEmail) {
                EmailChangeSheet()
                    .environmentObject(session)
            }
        }
    }

    private func devLine(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote.bold())
            Text(detail).font(.caption2).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rowBox: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(scheme == .dark ? Color(uiColor: .secondarySystemGroupedBackground) : Color(hex: bgColor))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(scheme == .dark ? 0.14 : 0.12), lineWidth: 1)
            )
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
    }

    private var themeScheme: ColorScheme? {
        switch theme {
        case "浅色": return .light
        case "深色": return .dark
        default: return nil
        }
    }

    private func documentsSize() -> Int64 {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var total: Int64 = 0
        if let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let f as URL in en {
                if let s = try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize { total += Int64(s) }
            }
        }
        return total
    }

    private func formatted(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_048_576
        if mb >= 1 { return String(format: "%.1f MB", mb) }
        return String(format: "%.0f KB", Double(bytes) / 1024)
    }

    private func clearCache() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Downloads")
        try? FileManager.default.removeItem(at: dir)
        cacheText = "0 KB"
    }
}

/// 更换邮箱：新邮箱收验证码 → 确认更换
struct EmailChangeSheet: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var emailText = ""
    @State private var emailCode = ""
    @State private var message = ""
    @State private var sending = false

    var body: some View {
        NavigationStack {
            Form {
                Section("新邮箱") {
                    TextField("输入新邮箱", text: $emailText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("6 位验证码", text: $emailCode)
                        .keyboardType(.numberPad)
                }
                Section {
                    Button(sending ? "发送中…" : "发送验证码") {
                        Task { await sendCode() }
                    }
                    .disabled(sending)
                    Button("确认更换") {
                        Task { await doChange() }
                    }
                }
                if !message.isEmpty {
                    Section {
                        Text(message).font(.footnote).foregroundColor(.secondary)
                    }
                }
                Section {
                    Text("验证码会发送到新邮箱，3 分钟内有效（没收到可能在垃圾邮件里）。更换频率：7 天 1 次 / 30 天 3 次 / 半年 5 次 / 一年 7 次。")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            .navigationTitle("更换邮箱")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sendCode() async {
        guard emailText.contains("@"), emailText.contains(".") else {
            message = "邮箱格式不对"
            return
        }
        sending = true
        do {
            _ = try await YouyouAPI.sendCode(emailText)
            message = "验证码已发送到新邮箱，3 分钟内有效"
        } catch {
            message = error.localizedDescription
        }
        sending = false
    }

    private func doChange() async {
        guard let token = session.token else { return }
        if emailCode.trimmingCharacters(in: .whitespaces).isEmpty {
            message = "请先填写验证码"
            return
        }
        if let err = await SocialAPI.changeEmail(token: token, email: emailText, code: emailCode) {
            message = err
        } else {
            session.profile?.email = emailText
            message = "邮箱已更新"
            await session.refresh()
            dismiss()
        }
    }
}
