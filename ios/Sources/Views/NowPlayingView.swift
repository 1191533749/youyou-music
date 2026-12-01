import SwiftUI
import UIKit

struct NowPlayingView: View {
    @EnvironmentObject var player: PlayerEngine
    @EnvironmentObject var session: Session
    let onClose: () -> Void
    @State private var lines: [LyricLine] = []
    @State private var translations: [Int: String] = [:]
    @State private var showLyrics = true
    @State private var showQueue = false
    @State private var showComments = false
    @State private var showVolume = false
    @State private var showSleep = false
    @State private var showEffect = false
    @State private var showPlaylistPicker = false
    @State private var shareURL: URL?
    @State private var comments: [NetEaseAPI.CommentItem] = []
    @State private var serverComments: [RemoteComment] = []
    @State private var draft = ""
    @State private var commentError = ""
    @State private var replyTo: String?
    @State private var toast = ""
    @AppStorage("fx.showTranslation") private var showTranslation = true
    @AppStorage("fx.playerStyle") private var playerStyle = "默认"
    @State private var discAngle: Double = 0

    private var currentLineIndex: Int {
        var last = 0
        for (i, l) in lines.enumerated() {
            if l.time <= player.progress { last = i } else { break }
        }
        return last
    }

    var body: some View {
        VStack(spacing: 8) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { favoriteCurrent() }
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) { showLyrics.toggle() }
                    // 之前歌词没拉到时，点一下重新尝试获取
                    if showLyrics && lines.isEmpty {
                        Task { await loadLyrics() }
                    }
                }
            if let err = player.error {
                Text(err).font(.caption).foregroundColor(.red).padding(.top, 2)
            }
            progressBar
            controls
            iconRow
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                RemoteImage(url: player.current?.coverURL, fallback: AnyView(Color.black))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .blur(radius: 45)
                    .opacity(0.65)
                Color.black.opacity(0.5)
            }
            .ignoresSafeArea()
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 40)
                .onEnded { v in
                    // 左右滑动：关闭播放页
                    if v.translation.width > 90 && abs(v.translation.height) < 120 { onClose() }
                }
        )
        .task(id: player.current?.id) {
            await loadLyrics()
            await CommentAPI.flushPending(token: session.token)
        }
        .sheet(isPresented: $showQueue) { queueSheet }
        .sheet(isPresented: $showComments) { commentSheet }
        .sheet(isPresented: $showVolume) { volumeSheet }
        .sheet(isPresented: $showSleep) { sleepSheet }
        .sheet(isPresented: $showEffect) { effectSheet }
        .sheet(isPresented: $showPlaylistPicker) { playlistPicker }
        .overlay(alignment: .bottom) {
            if let msg = player.downloadMessage, !toast.isEmpty == false {
                Text(msg)
                    .font(.footnote)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.ultraThinMaterial).cornerRadius(14).padding(.bottom, 150)
            }
            if !toast.isEmpty {
                Text(toast).font(.footnote)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.ultraThinMaterial).cornerRadius(14).padding(.bottom, 170)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { onClose() } label: {
                Image(systemName: "chevron.down")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.2))
                    .clipShape(Circle())
            }
            CoverView(url: player.current?.coverURL, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(player.current?.name ?? "正在播放")
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(player.current?.artistText ?? "")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.65))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { favoriteCurrent() } label: {
                Image(systemName: isCurrentFavorite ? "heart.fill" : "heart")
                    .font(.title3).foregroundColor(isCurrentFavorite ? .red : .white)
            }
            Button { Task { await player.downloadCurrent(level: player.requestedLevel) } } label: {
                Image(systemName: "arrow.down.circle").font(.title3).foregroundColor(.white)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private var content: some View {
        Group {
            if showLyrics { lyricsView } else { coverPane }
        }
    }

    /// 封面区：按设置切换 默认 / 黑胶 / 沉浸式；上下滑动切歌统一挂在这里
    private var coverPane: some View {
        Group {
            switch playerStyle {
            case "黑胶": vinylCover
            case "沉浸", "沉浸式": immersiveCover
            default: defaultCover
            }
        }
        .id(player.current?.id ?? 0)
        .transition(.asymmetric(
            insertion: .scale(scale: 0.82).combined(with: .opacity),
            removal: .move(edge: .top).combined(with: .opacity)
        ))
        .animation(.spring(response: 0.45, dampingFraction: 0.62), value: player.current?.id)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 28)
                .onEnded { g in
                    guard abs(g.translation.height) > 55, abs(g.translation.width) < 90 else { return }
                    if g.translation.height < 0 {
                        player.playNext()
                    } else {
                        player.playPrevious()
                    }
                }
        )
    }

    private var defaultCover: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            CoverView(url: player.current?.coverURL, size: 240)
                .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
            Text("双击收藏 · 上下滑动切歌 · 点一下看歌词").font(.caption2).foregroundColor(.white.opacity(0.45))
            Spacer(minLength: 0)
        }
    }

    /// 黑胶：转动的唱片
    private var vinylCover: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.16), Color.black], center: .center, startRadius: 24, endRadius: 140))
                    .frame(width: 282, height: 282)
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .stroke(Color.white.opacity(0.06), lineWidth: 1)
                        .frame(width: CGFloat(250 - i * 26), height: CGFloat(250 - i * 26))
                }
                CoverView(url: player.current?.coverURL, size: 214)
                    .clipShape(Circle())
                Circle()
                    .fill(Color(white: 0.9))
                    .frame(width: 12, height: 12)
            }
            .rotationEffect(.degrees(discAngle))
            .onAppear {
                discAngle = 0
                withAnimation(.linear(duration: 20).repeatForever(autoreverses: false)) { discAngle = 360 }
            }
            Text("双击收藏 · 上下滑动切歌 · 点一下看歌词").font(.caption2).foregroundColor(.white.opacity(0.45))
            Spacer(minLength: 0)
        }
    }

    /// 沉浸式：大封面、少文字
    private var immersiveCover: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            CoverView(url: player.current?.coverURL, size: 320)
                .shadow(color: .black.opacity(0.55), radius: 30, y: 16)
            Spacer(minLength: 0)
        }
    }

    private var lyricsView: some View {
        Group {
            if lines.isEmpty {
                coverPane
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 14) {
                            Color.clear.frame(height: 60)
                            ForEach(lines) { line in
                                VStack(spacing: 2) {
                                    Text(line.text)
                                        .font(line.id == currentLineIndex ? .title3.bold() : .body)
                                        .foregroundColor(line.id == currentLineIndex ? .white : .white.opacity(0.42))
                                        .multilineTextAlignment(.center)
                                    if showTranslation, let tr = translations[line.id], !tr.isEmpty {
                                        Text(tr).font(.caption).foregroundColor(.white.opacity(0.32))
                                    }
                                }
                                .id(line.id)
                                .frame(maxWidth: .infinity)
                            }
                            Color.clear.frame(height: 90)
                        }
                    }
                    .onChange(of: currentLineIndex) { i in
                        withAnimation { proxy.scrollTo(i, anchor: .center) }
                    }
                }
            }
        }
    }

    private var progressBar: some View {
        VStack(spacing: 3) {
            ZStack {
                LiquidProgress(value: player.progress, total: max(player.duration, 0.001)) { t in
                    if player.duration > 0 { player.seek(t) }
                }
                if player.isLoading {
                    // 换源/加载中的"冲击感"：进度条中央转圈，开始播放立即消失
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                        .scaleEffect(0.75)
                }
            }
            .frame(height: 14)
            .padding(.horizontal, 20)
            HStack {
                Text(formatTime(player.progress))
                Spacer()
                Text(formatTime(player.duration))
            }
            .font(.caption2)
            .foregroundColor(.white.opacity(0.55))
            .padding(.horizontal, 24)
        }
    }

    private var controls: some View {
        HStack(spacing: 50) {
            Button { player.playPrevious() } label: {
                Image(systemName: "backward.fill").font(.title).foregroundColor(.white)
            }
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 58)).foregroundColor(.white)
            }
            Button {
                if player.index >= player.queue.count - 1 {
                    toast = "已经是最后一首"
                    clearToast()
                } else {
                    player.playNext()
                }
            } label: {
                Image(systemName: "forward.fill").font(.title).foregroundColor(.white)
            }
        }
        .padding(.vertical, 2)
    }

    private var iconRow: some View {
        HStack(spacing: 26) {
            Button {
                showComments = true
                Task {
                    serverComments = await CommentAPI.fetch(trackId: player.current?.id ?? 0, token: session.token)
                    comments = (try? await NetEaseAPI.comments(player.current?.id ?? 0)) ?? []
                }
            } label: { Image(systemName: "text.bubble.fill") }
            Button { showPlaylistPicker = true } label: {
                Image(systemName: "text.badge.plus")
            }
            Button {
                player.cyclePlayMode()
                toast = player.playMode.rawValue
                clearToast()
            } label: {
                Image(systemName: player.playMode.icon)
            }
            Button { showEffect = true } label: { Image(systemName: "waveform") }
            Button { showSleep = true } label: {
                HStack(spacing: 3) {
                    Image(systemName: player.sleepRemaining == nil ? "moon.zzz" : "moon.zzz.fill")
                    if let r = player.sleepRemaining {
                        Text("\(max(1, r / 60))m").font(.caption2)
                    }
                }
            }
            Button { showVolume = true } label: {
                Image(systemName: player.volume <= 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
            }
            Button { showQueue = true } label: { Image(systemName: "list.bullet") }
        }
        .font(.system(size: 20))
        .foregroundColor(.white.opacity(0.85))
        .padding(.bottom, 18)
    }

    private var queueSheet: some View {
        NavigationStack {
            List {
                ForEach(Array(player.queue.enumerated()), id: \.offset) { i, t in
                    HStack(spacing: 10) {
                        CoverView(url: t.coverURL, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name).font(.subheadline).lineLimit(1)
                                .foregroundColor(i == player.index ? .red : .primary)
                            Text(t.artistText).font(.caption).foregroundColor(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(t.durationText).font(.caption2).foregroundColor(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        player.play(player.queue, startAt: i)
                        showQueue = false
                    }
                }
            }
            .navigationTitle("播放队列（\(player.queue.count)）")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { showQueue = false } } }
        }
    }

    private var commentSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                List {
                    if serverComments.isEmpty && comments.isEmpty {
                        Text("还没有评论，来说第一句").foregroundColor(.secondary)
                    }
                    ForEach(serverComments) { c in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(c.name).font(.caption).foregroundColor(.secondary)
                                if c.uid == (session.profile?.id ?? -1) {
                                    Text("我").font(.caption2).foregroundColor(.red)
                                }
                                Spacer()
                                Text(Self.timeText(c.at)).font(.caption2).foregroundColor(.secondary)
                            }
                            Text(c.text).font(.subheadline)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { replyTo = c.name }
                    }
                    ForEach(comments) { c in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(c.nickname).font(.caption).foregroundColor(.secondary)
                                Spacer()
                                Text("\(c.liked)").font(.caption2).foregroundColor(.secondary)
                            }
                            Text(c.text).font(.subheadline)
                        }
                    }
                }
                .scrollContentBackground(.hidden)

                VStack(spacing: 6) {
                    if !commentError.isEmpty {
                        Text(commentError).font(.caption2).foregroundColor(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let r = replyTo {
                        HStack(spacing: 6) {
                            Text("回复 @\(r)").font(.caption2).foregroundColor(.orange)
                            Button { replyTo = nil } label: {
                                Image(systemName: "xmark.circle.fill").font(.caption2).foregroundColor(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(["😀", "😂", "🥹", "😭", "🥰", "😎", "🤔", "😴", "🎵", "🎧", "❤️", "🐟"], id: \.self) { e in
                                Button { draft += e } label: { Text(e).font(.title3) }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    HStack(spacing: 8) {
                        TextField("发表我的想法...", text: $draft)
                            .textFieldStyle(.roundedBorder)
                        Button("发送") { postComment() }
                            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding(10)
                .background(.ultraThinMaterial)
            }
            .navigationTitle("评论")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { showComments = false } } }
        }
    }

    private func postComment() {
        if let err = CommentStore.validate(draft) {
            commentError = err
            return
        }
        guard let token = session.token else { commentError = "请先登录"; return }
        let tid = player.current?.id ?? 0
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // 乐观显示：发出去立刻出现在列表里，后台持续重试直到成功
        let temp = RemoteComment(id: "local-" + UUID().uuidString, uid: session.profile?.id ?? 0,
                                 name: "我", text: text, at: Date().timeIntervalSince1970)
        serverComments.insert(temp, at: 0)
        draft = ""
        commentError = ""
        replyTo = nil
        Task {
            var lastError: Error?
            // 快速重试 6 次
            for attempt in 0..<6 {
                do {
                    let c = try await CommentAPI.post(trackId: tid, text: text, token: token)
                    await MainActor.run {
                        if let i = serverComments.firstIndex(where: { $0.id == temp.id }) { serverComments[i] = c }
                        commentError = ""
                    }
                    return
                } catch {
                    lastError = error
                    if attempt < 5 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
                }
            }
            // 还没成功：评论保留不消失，后台慢速重试
            await MainActor.run { commentError = "网络不稳，正在自动重试…" }
            for _ in 0..<4 {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if let c = try? await CommentAPI.post(trackId: tid, text: text, token: token) {
                    await MainActor.run {
                        if let i = serverComments.firstIndex(where: { $0.id == temp.id }) { serverComments[i] = c }
                        commentError = ""
                    }
                    return
                }
            }
            // 网络最终失败：评论落盘排队，回到前台/网络恢复后自动补发
            PendingCommentStore.add(trackId: tid, text: text)
            await MainActor.run {
                commentError = "网络不稳，评论已排队，网络恢复后会自动发出"
            }
        }
    }

    private var volumeSheet: some View {
        VStack(spacing: 10) {
            Text("音量").font(.subheadline)
            HStack(spacing: 12) {
                Image(systemName: "speaker.fill")
                Slider(value: Binding(get: { player.volume }, set: { player.setVolume($0) }), in: 0...1)
                Image(systemName: "speaker.wave.3.fill")
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 10)
        .presentationDetents([.height(105)])
    }

    private var effectSheet: some View {
        VStack(spacing: 14) {
            Text("音效").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SoundEffect.allCases) { e in
                        let on = (e == player.soundEffect)
                        Button {
                            player.setEffect(e)
                            showEffect = false
                            toast = "音效：" + e.rawValue
                            clearToast()
                        } label: {
                            Text(e.rawValue)
                                .font(.footnote)
                                .lineLimit(1)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(on ? Color.red : Color.secondary.opacity(0.12))
                                .foregroundColor(on ? .white : .primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 12)
        .presentationDetents([.height(140)])
    }

    private var sleepSheet: some View {
        VStack(spacing: 14) {
            Text("定时关闭").font(.headline)
            HStack(spacing: 6) {
                ForEach([("关闭", 0), ("15分", 15), ("30分", 30), ("60分", 60), ("90分", 90)], id: \.1) { item in
                    let selected = (player.sleepRemaining ?? 0) / 60 == item.1
                    Button {
                        setSleep(item.1)
                        showSleep = false
                    } label: {
                        Text(item.0)
                            .font(.caption)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .padding(.horizontal, 4)
                            .background(selected ? Color.red : Color.secondary.opacity(0.12))
                            .foregroundColor(selected ? .white : .primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let r = player.sleepRemaining {
                Text("\(max(1, r / 60)) 分钟后自动暂停")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .presentationDetents([.height(160)])
    }

    private var playlistPicker: some View {
        NavigationStack {
            List {
                if session.playlists.isEmpty {
                    Text("还没有歌单，去「我的 → 我的歌单」新建一个").font(.footnote).foregroundColor(.secondary)
                }
                ForEach(session.playlists) { p in
                    Button {
                        addCurrentTo(p)
                    } label: {
                        HStack {
                            Image(systemName: "music.note.list").foregroundColor(.red)
                            Text(p.name).foregroundColor(.primary)
                            Spacer()
                            Text("\(p.count) 首").font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("添加到歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { showPlaylistPicker = false } } }
        }
    }

    private func addCurrentTo(_ p: YouyouPlaylist) {
        guard let t = player.current, let token = session.token else { return }
        // 立即响应：先关面板提示成功，后台同步
        showPlaylistPicker = false
        toast = "已添加到「\(p.name)」"
        clearToast()
        Task {
            do {
                try await YouyouAPI.addToPlaylist(token: token, playlistId: p.id, track: t)
                await session.refresh()
            } catch {
                toast = "添加失败：\(error.localizedDescription)"
                clearToast()
            }
        }
    }

    private var isCurrentFavorite: Bool {
        guard let t = player.current else { return false }
        return session.isFavorite(t)
    }

    private func favoriteCurrent() {
        guard let t = player.current else { return }
        let was = session.isFavorite(t)
        Task {
            await session.toggleFavorite(t)
            toast = was ? "已取消喜欢" : "已加入我的喜欢"
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            toast = ""
        }
    }

    private func mark(_ minutes: Int) -> Color {
        (player.sleepRemaining ?? 0) / 60 == minutes ? .red : .primary
    }

    private func setSleep(_ minutes: Int) {
        player.setSleepTimer(minutes: minutes)
        toast = minutes == 0 ? "已关闭定时" : "定时 \(minutes) 分钟后暂停"
        clearToast()
    }

    private func clearToast() {
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            toast = ""
        }
    }

    private static func timeText(_ ts: TimeInterval) -> String {
        let d = Date(timeIntervalSince1970: ts)
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "MM-dd HH:mm"
        return f.string(from: d)
    }

    private func formatTime(_ t: Double) -> String {
        let s = Int(max(0, t))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func loadLyrics() async {
        lines = []
        translations = [:]

        guard let track = player.current else { return }

        if track.source == "local" {
            if let local = player.localLyrics, !local.isEmpty {
                lines = LyricParser.parse(local)
            }
            return
        }

        // 1) 服务端随音源返回的歌词（QQ 会员线路也带歌词）
        if !player.lyricFromServer.isEmpty {
            var i = 0
            lines = player.lyricFromServer.compactMap { dict -> LyricLine? in
                guard let text = dict["text"] as? String else { return nil }
                let t = (dict["t"] as? NSNumber)?.doubleValue ?? 0
                defer { i += 1 }
                return LyricLine(id: i, time: t, text: text)
            }
            if !lines.isEmpty { return }
        }

        // 2) 网易云歌词接口（网易云曲目）
        if track.source == "netease" {
            let id = track.id
            if let (lrc, tlyric) = try? await NetEaseAPI.lyric(id), let lrc {
                lines = LyricParser.parse(lrc)
                if let tlyric {
                    let tlines = LyricParser.parse(tlyric)
                    translations = Dictionary(uniqueKeysWithValues: tlines.enumerated().map { ($0.offset, $0.element.text) })
                }
            }
        }

        if !lines.isEmpty { return }

        // 3) 兜底：服务端按歌名搜歌词（DJ版、翻唱、冷门曲目也能出歌词）
        let n = track.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? track.name
        let a = track.artistText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? track.artistText
        if let d = try? await YouyouAPI.request("/auth/lyric?name=" + n + "&artist=" + a),
           let lrc = d["lyric"] as? String, !lrc.isEmpty {
            lines = LyricParser.parse(lrc)
            if let tl = d["tlyric"] as? String, !tl.isEmpty {
                let tlines = LyricParser.parse(tl)
                translations = Dictionary(uniqueKeysWithValues: tlines.enumerated().map { ($0.offset, $0.element.text) })
            }
        }
    }
}

struct LiquidProgress: View {
    let value: Double
    let total: Double
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let ratio = total > 0 ? min(max(value / total, 0), 1) : 0
            let width = max(10, geo.size.width * ratio)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18)).frame(height: 6)
                Capsule()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.95), Color.white.opacity(0.5)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: width, height: 6)
                    .shadow(color: .white.opacity(0.4), radius: 5)
                Circle().fill(.white).frame(width: 10, height: 10)
                    .shadow(color: .white.opacity(0.7), radius: 6)
                    .offset(x: width - 5)
            }
            .frame(height: 12)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let p = min(max(g.location.x / geo.size.width, 0), 1)
                onSeek(p * total)
            })
        }
        .frame(height: 12)
    }
}