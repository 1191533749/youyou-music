import Foundation
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class PlayerEngine: NSObject, ObservableObject {
    @Published var queue: [Track] = []
    @Published var index: Int = -1
    @Published var isPlaying = false
    @Published var progress: Double = 0
    @Published var duration: Double = 0
    @Published var error: String?
    @Published var downloadMessage: String?
    @Published var history: [Track] = []
    @Published var soundEffect: SoundEffect = .original
    @Published var requestedLevel: QualityLevel = .exhigh
    @Published var servedLevel: String?
    @Published var externalSource: String?
    @Published var volume: Double = 1.0
    @Published var isLoading = false
    @Published var playMode: PlayMode = .list
    /// 服务端随音源一起返回的歌词（QQ 会员线路的歌词），优先于网易云歌词接口
    @Published var lyricFromServer: [[String: Any]] = []
    @Published var roaming = false
    @Published var sleepRemaining: Int?
    private var sleepTimer: Timer?
    @Published var localLyrics: String?
    private var prefetchID: Int?
    private var prefetchURL: String?
    private var autoSkips = 0

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 10)
    private var file: AVAudioFile?
    private var offset: Double = 0
    private var generation = 0
    private var ticker: Timer?
    private let av = AVPlayer()
    private var streaming = false
    private var urlCache: [Int: String] = [:]
    private var urlCacheAt: [Int: Date] = [:]
    private var streamBlocked: Set<Int> = []
    private var lastStreamFailID: Int?
    private let audioEQ = AudioEQTap()
    private var currentTap: MTAudioProcessingTap?

    var current: Track? { index >= 0 && index < queue.count ? queue[index] : nil }

    override init() {
        super.init()
        setup()
    }

    private func setup() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)

        engine.attach(node)
        engine.attach(eq)
        engine.connect(node, to: eq, format: nil)
        engine.connect(eq, to: engine.mainMixerNode, format: nil)

        configureBands()
        applyEffect(soundEffect)
        applyEffect(soundEffect)
        try? engine.start()

        ticker = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }

        av.actionAtItemEnd = .pause
        av.automaticallyWaitsToMinimizeStalling = false
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.streaming, let t = self.current else { return }
                let expected = Double(t.durationMs) / 1000
                if expected > 30, self.progress < expected * 0.8 {
                    // 半截音频：换整曲下载，不跳下一首
                    self.streaming = false
                    self.streamBlocked.insert(t.id)
                    self.av.pause()
                    await self.loadCurrent()
                } else {
                    self.advanceAfterEnd()
                }
            }
        }

        if let q = UserDefaults.standard.string(forKey: "youyou.quality"), let lvl = QualityLevel(rawValue: q) {
            requestedLevel = lvl
        }
        if let e = UserDefaults.standard.string(forKey: "youyou.effect"), let fx = SoundEffect(rawValue: e) {
            soundEffect = fx
        }
        if let d = UserDefaults.standard.data(forKey: "youyou.history"),
           let h = try? JSONDecoder().decode([Track].self, from: d) {
            history = h
        }
        // 系统音量同步：按手机音量键时 App 内音量条实时跟随
        let sys = AVAudioSession.sharedInstance()
        volume = Double(sys.outputVolume)
        volumeObservation = sys.observe(\.outputVolume, options: [.new]) { [weak self] session, change in
            let v = Double(change.newValue ?? session.outputVolume)
            DispatchQueue.main.async { Task { @MainActor in self?.volume = v } }
        }
        // 被其他 App/来电打断时暂停；切回本 App 自动恢复播放
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            Task { @MainActor in self?.handleInterruption(note) }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.resumeIfNeeded() }
        }
        if let m = UserDefaults.standard.string(forKey: "youyou.playmode"), let mode = PlayMode(rawValue: m) {
            playMode = mode
        }
        setupRemoteCommands()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.ensureVolumeView()
        }
    }

    // MARK: - 锁屏 / 控制中心媒体控制

    private var artworkCache: [Int: UIImage] = [:]
    private var cacheTasks: [Int: URLSessionDownloadTask] = [:]
    private var prewarmedSource: [Int: String] = [:]
    private var prewarmTask: Task<Void, Never>?
    private var fastBlocked: Set<Int> = []
    private var lastNowPlayingProgress: Double = -1

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.isPlaying else { return }
                self.toggle()
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying else { return }
                self.toggle()
            }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrevious() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let pos = e.positionTime
            Task { @MainActor in self?.seek(pos) }
            return .success
        }
    }

    /// 刷新锁屏/控制中心信息（封面、歌名、歌手、专辑、进度、播放状态）
    private func updateNowPlaying() {
        guard let t = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.name,
            MPMediaItemPropertyArtist: t.artistText,
            MPMediaItemPropertyAlbumTitle: t.album.isEmpty ? "悠悠音乐" : t.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: progress,
            MPMediaItemPropertyPlaybackDuration: max(duration, 0),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let img = artworkCache[t.id] {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    private func loadArtworkIfNeeded(_ t: Track) {
        if artworkCache[t.id] != nil { return }
        guard let s = t.coverURL, let u = URL(string: s) else { return }
        Task {
            var img: UIImage?
            if u.isFileURL {
                img = UIImage(contentsOfFile: u.path)
            } else if let (data, _) = try? await URLSession.shared.data(from: u) {
                img = UIImage(data: data)
            }
            await MainActor.run {
                if let img {
                    if self.artworkCache.count > 30 { self.artworkCache.removeAll() }
                    self.artworkCache[t.id] = img
                    self.updateNowPlaying()
                }
            }
        }
    }

    /// 切换播放模式：单曲循环 → 列表循环 → 随机播放
    func setPlayMode(_ m: PlayMode) {
        playMode = m
        UserDefaults.standard.set(m.rawValue, forKey: "youyou.playmode")
    }

    func cyclePlayMode() {
        setPlayMode(playMode.next)
    }

    private var wasPlayingBeforeInterrupt = false

    private func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            wasPlayingBeforeInterrupt = isPlaying
            if isPlaying {
                av.pause()
                node.pause()
                isPlaying = false
            }
        } else if type == .ended {
            if wasPlayingBeforeInterrupt {
                resumePlayback()
            }
            wasPlayingBeforeInterrupt = false
        }
    }

    private func resumeIfNeeded() {
        guard wasPlayingBeforeInterrupt, !isPlaying else { return }
        resumePlayback()
        wasPlayingBeforeInterrupt = false
    }

    private func resumePlayback() {
        try? AVAudioSession.sharedInstance().setActive(true)
        if streaming {
            av.play()
            isPlaying = true
        } else if file != nil {
            if !engine.isRunning { try? engine.start() }
            node.play()
            isPlaying = true
        }
    }

    /// 用 MPVolumeView 控制系统音量（App 内滑动 = 改系统音量，和音量键一致）
    private var systemVolumeView: MPVolumeView?
    private var volumeObservation: NSKeyValueObservation?
    private func ensureVolumeView() {
        if systemVolumeView == nil {
            let v = MPVolumeView()
            v.frame = CGRect(x: -3000, y: -3000, width: 60, height: 40)
            systemVolumeView = v
        }
        guard let v = systemVolumeView else { return }
        if v.superview == nil {
            let window = UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow }
                .first
            window?.addSubview(v)
        }
    }

    private func configureBands() {
        let freqs: [Float] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
        for (i, band) in eq.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = i < freqs.count ? freqs[i] : 1000
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
    }

    private func applyEffect(_ e: SoundEffect) {
        let gains: [Float]
        switch e {
        case .original: gains = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .pop: gains = [-1, 0, 2, 3, 2, 0, 1, 2, 2, 1]
        case .rock: gains = [4, 3, 1, -1, -2, 0, 1, 2, 3, 4]
        case .electronic: gains = [5, 4, 1, 0, -1, 1, 2, 3, 4, 5]
        case .classical: gains = [0, 0, 0, 0, 0, 0, 0, 1, 2, 3]
        case .jazz: gains = [2, 1, 0, 1, 1, 1, 2, 2, 3, 2]
        case .bass: gains = [9, 7, 5, 2, 0, 0, 0, 0, 0, 0]
        case .vocal: gains = [-2, 0, 1, 3, 4, 4, 3, 1, 0, -1]
        }
        for (i, band) in eq.bands.enumerated() {
            band.gain = i < gains.count ? gains[i] : 0
        }
        // 在线播放的 EQ 管线同步更新（实时生效、不打断）
        audioEQ.setGains(gains)
    }

    func play(_ tracks: [Track], startAt: Int, roaming: Bool = false) {
        self.roaming = roaming
        queue = tracks
        index = min(max(0, startAt), max(0, tracks.count - 1))
        Task { await loadCurrent() }
    }

    func playNext() {
        guard queue.count > 1 else { return }
        let n = queue.count
        switch playMode {
        case .list:
            index = (index + 1) % n
        case .single:
            // 单曲循环模式下手动点下一首，正常切到下一首
            index = (index + 1) % n
        case .shuffle:
            let others = (0..<n).filter { $0 != index }
            index = others.randomElement() ?? 0
        }
        Task { await loadCurrent() }
    }

    func playPrevious() {
        if progress > 3 { seek(0); return }
        guard queue.count > 1 else { return }
        let n = queue.count
        switch playMode {
        case .shuffle:
            let others = (0..<n).filter { $0 != index }
            index = others.randomElement() ?? 0
        default:
            index = (index - 1 + n) % n
        }
        Task { await loadCurrent() }
    }

    func playRemote(_ t: Track, position: Double, playing: Bool) {
        if current?.id == t.id {
            if abs(progress - position) > 3 { seek(position) }
            if playing != isPlaying { toggle() }
            return
        }
        queue = [t]
        index = 0
        Task {
            await loadCurrent()
            seek(position)
            if !playing && isPlaying { toggle() }
        }
    }

    private func loadCurrent() async {
        guard let track = current else { return }
        isLoading = true
        lyricFromServer = []
        error = nil
        localLyrics = nil
        node.stop()
        av.pause()
        av.replaceCurrentItem(with: nil)
        streaming = false
        isPlaying = false
        progress = 0
        duration = 0
        updateNowPlaying()
        loadArtworkIfNeeded(track)

        // 先尝试流式播放：点歌立即出声，不等整首下载
        if await tryStream(track) {
            lastStreamFailID = nil
            return
        }

        // 流播拿不到时兜底：整首下载后用本地引擎播
        if await loadFullDownload(track) {
            lastStreamFailID = nil
            return
        }

        isLoading = false
        self.error = "这首暂时播放不了，换一首试试"
        if queue.count > 1 && autoSkips < 3 {
            autoSkips += 1
            playNext()
        }
    }

    private func loadFullDownload(_ track: Track) async -> Bool {
        var candidates: [(url: String, source: String?)] = []
        if prefetchID == track.id, let ready = prefetchURL, !ready.isEmpty {
            candidates.append((ready, "预取"))
            prefetchURL = nil
            prefetchID = nil
        }
        var served: String?
        var lvl: QualityLevel? = requestedLevel
        while let l = lvl {
            if let r = try? await NetEaseAPI.songURL(track.id, level: l.rawValue), let u = r.url, !u.isEmpty {
                candidates.append((u, nil))
                served = r.servedLevel ?? l.rawValue
                break
            }
            lvl = l.downgrade
        }
        for ext in await ExternalSources.resolveAll(track) {
            candidates.append((ext.url, ext.source))
            if served == nil { served = ext.bitrate.map { "\($0)k" } }
        }
        servedLevel = served

        for cand in candidates {
            guard let url = URL(string: cand.url) else { continue }
            do {
                if !(await Self.probe(url)) { continue }
                var req = URLRequest(url: url)
                req.timeoutInterval = 30
                req.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
                req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")
                let (tmp, resp) = try await URLSession.shared.download(for: req)
                if let http = resp as? HTTPURLResponse, http.statusCode >= 400 { continue }
                let rawExt = (cand.url as NSString).pathExtension.lowercased()
                let exts = ["mp3", "flac", "m4a", "aac", "wav", "ogg"]
                let fileExt = exts.contains(rawExt) ? rawExt : "mp3"
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("yy-\(track.id).\(fileExt)")
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: tmp, to: dest)
                let f = try AVAudioFile(forReading: dest)
                let seconds = Double(f.length) / f.processingFormat.sampleRate
                let expected = Double(track.durationMs) / 1000
                if expected > 30, seconds < expected * 0.6 {
                    try? FileManager.default.removeItem(at: dest)
                    continue
                }
                file = f
                externalSource = cand.source
                record(track)
                schedule(from: 0)
                prefetchNext()
                return true
            } catch {
                continue
            }
        }
        return false
    }

    private func tryStream(_ track: Track) async -> Bool {
        if streamBlocked.contains(track.id) { return false }
        // 本地缓存优先：完整播放过的歌直接从本地播，不再走网络
        if track.id > 0, let f = cachedFile(track.id) {
            if playLocalFile(f, track) { return true }
        }
        // 搜索阶段已预解析好的地址：直接播放，点击即出声
        if let cached = urlCache[track.id], let at = urlCacheAt[track.id],
           Date().timeIntervalSince(at) < 600 {
            return playStream(track, url: cached, source: prewarmedSource[track.id] ?? "已校验音源")
        }
        // 汽水歌曲：先试服务端 track_v2 原声（需要后台配置汽水 Cookie），拿不到再按歌名匹配
        if track.source == "qishui", !track.sourceId.isEmpty {
            let qs = track.sourceId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? track.sourceId
            let qsTask: Task<String?, Never> = Task {
                guard let tok = YouyouAPI.authToken else { return nil }
                if let d = try? await YouyouAPI.request("/auth/qishui/stream?id=" + qs, token: tok, timeout: 10),
                   let url = d["stream"] as? String, url.hasPrefix("http") {
                    return url
                }
                return nil
            }
            if let url = await Self.awaitWithTimeout(qsTask, 2.0), !url.isEmpty {
                return playStream(track, url: url, source: "汽水原声")
            }
        }

        // 所有歌曲（含 QQ 曲库）：所有音源真·并行抢跑，官方线路也在其中，2 秒内谁先可用用谁
        if let (source, url) = await resolveOne(track) {
            return playStream(track, url: url, source: source)
        }
        if let cu = urlCache[track.id] {
            return playStream(track, url: cu, source: "缓存")
        }
        return false
    }

    /// 并行抢跑所有可用音源，2.2 秒硬截止，返回 (音源名, 直链)
    private func resolveOne(_ track: Track) async -> (String, String)? {
        if let c = urlCache[track.id], let at = urlCacheAt[track.id],
           Date().timeIntervalSince(at) < 300, !c.isEmpty {
            return (prewarmedSource[track.id] ?? "已校验音源", c)
        }
        let level = self.requestedLevel
        let allowFast = track.source != "qq" && track.id > 0 && !fastBlocked.contains(track.id)
        return await withTaskGroup(of: (String, String)?.self) { group -> (String, String)? in
            group.addTask { await Self.raceStreams(track, level: level, allowFast: allowFast) }
            group.addTask {
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                return nil
            }
            for await r in group {
                if let r { group.cancelAll(); return r }
            }
            return nil
        }
    }

    /// 子任务：四个源同时跑，第一个成功即返回
    nonisolated private static func raceStreams(_ track: Track, level: QualityLevel, allowFast: Bool) async -> (String, String)? {
        return await withTaskGroup(of: (String, String)?.self) { group in
            group.addTask { await Self.srcFast(track, allowFast: allowFast) }
            group.addTask { await Self.srcNetease(track, level: level) }
            group.addTask { await Self.srcExternal(track) }
            group.addTask { await Self.srcOfficial(track) }
            for await r in group {
                if let r { group.cancelAll(); return r }
            }
            return nil
        }
    }

    nonisolated private static func srcFast(_ track: Track, allowFast: Bool) async -> (String, String)? {
        guard allowFast else { return nil }
        if let u = await fetchStreamURL(track, fast: true) { return ("快速音源", u) }
        return nil
    }

    nonisolated private static func srcNetease(_ track: Track, level: QualityLevel) async -> (String, String)? {
        var lvl: QualityLevel? = level
        while let l = lvl {
            if let r = try? await NetEaseAPI.songURL(track.id, level: l.rawValue), let u = r.url, !u.isEmpty {
                return ("网易云音源", u)
            }
            lvl = l.downgrade
        }
        return nil
    }

    nonisolated private static func srcExternal(_ track: Track) async -> (String, String)? {
        if let e = await ExternalSources.resolveFirst(track) {
            return (e.source, e.url)
        }
        return nil
    }

    nonisolated private static func srcOfficial(_ track: Track) async -> (String, String)? {
        if let u = await fetchStreamURL(track, fast: false) { return ("官方线路", u) }
        return nil
    }

    /// 不带歌词的服务端取流（静态、可并行、6 秒超时，绝不卡住）
    nonisolated private static func fetchStreamURL(_ track: Track, fast: Bool) async -> String? {
        guard let tok = YouyouAPI.authToken else { return nil }
        let idParam = track.source == "qishui" ? "" : String(track.id)
        let q = track.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? track.name
        let a = track.artistText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? track.artistText
        var path = "/auth/stream-token?id=\(idParam)&name=" + q + "&artist=" + a
        if track.source == "qq", !track.sourceId.isEmpty {
            let m = track.sourceId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? track.sourceId
            path += "&mid=" + m
        } else if fast, track.id > 0 {
            path += "&fast=1"
        }
        if let d = try? await YouyouAPI.request(path, token: tok, timeout: 6) {
            if let u = d["stream"] as? String, u.hasPrefix("http") { return u }
            if let t = d["t"] as? String {
                return "https://yy.ytw.asia/player-api/audio?id=\(track.id)&t=" + t + "&k=" + YouyouAPI.appKey
            }
        }
        return nil
    }

    private func officialURL(_ track: Track, captureLyric: Bool = true, fast: Bool = false) async -> String? {
        guard let tok = YouyouAPI.authToken else { return nil }
        // 汽水歌曲没有对应官方 id，只按歌名+歌手匹配音源
        let idParam = track.source == "qishui" ? "" : String(track.id)
        var path = "/auth/stream-token?id=\(idParam)"
        let q = track.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? track.name
        let a = track.artistText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? track.artistText
        path += "&name=" + q + "&artist=" + a
        // QQ 曲库的歌直接带 songmid，服务端按精确曲目取会员直链，不再按歌名重搜（避免放错版本/半截）
        if track.source == "qq", !track.sourceId.isEmpty {
            let m = track.sourceId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? track.sourceId
            path += "&mid=" + m
        } else if fast, track.id > 0 {
            // 快速通道：按 ID 直取 320k 直链（对标 kumone 的 pyncmd），不搜索不匹配
            path += "&fast=1"
        }
        if let d = try? await YouyouAPI.request(path, token: tok, timeout: 8) {
            if captureLyric, let ly = d["lyric"] as? [[String: Any]] {
                lyricFromServer = ly
            }
            // 服务端配置了 QQ 会员音源时返回直链，直接用
            if let s = d["stream"] as? String, s.hasPrefix("http") { return s }
            if let t = d["t"] as? String {
                return "https://yy.ytw.asia/player-api/audio?id=\(track.id)&t=" + t + "&k=" + YouyouAPI.appKey
            }
        }
        return nil
    }

    private func playStream(_ track: Track, url: String, source: String) -> Bool {
        guard let u = URL(string: url) else { return false }
        streaming = true
        urlCache[track.id] = url
        urlCacheAt[track.id] = Date()
        externalSource = source
        // 在线播放也挂十段均衡器（系统音频处理管线），切换音效实时生效且不打断
        let item = makeItemWithEQ(u)
        av.replaceCurrentItem(with: item)
        av.play()
        isPlaying = true
        isLoading = false
        record(track)
        prefetchNext()
        prewarm(Array(queue.dropFirst(index + 1)), count: 3)
        updateNowPlaying()
        // 边播边缓存到本地：下次再听直接从本地起播
        cacheAudioBehind(url, track: track)
        return true
    }

    /// 构造播放项并挂上 EQ 处理管线（取音轨失败时降级为无音效直接播放）。
    /// 无论当前是哪种音效都挂管线：切换音效只更新增益系数，永不重建播放项、不打断播放。
    private func makeItemWithEQ(_ u: URL) -> AVPlayerItem {
        let asset = AVURLAsset(url: u, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        let item = AVPlayerItem(asset: asset)
        // 异步取音轨，最多等 0.4 秒，避免网络差时卡住播放
        var foundTrack: AVAssetTrack?
        let sem = DispatchSemaphore(value: 0)
        asset.loadValuesAsynchronously(forKeys: ["tracks"]) {
            foundTrack = asset.tracks(withMediaType: .audio).first
            sem.signal()
        }
        if sem.wait(timeout: .now() + 0.4) == .success, let track = foundTrack {
            installEQ(on: item, track: track)
        } else {
            // 首播时音轨还没加载好：异步补挂，避免整首都没有音效
            asset.loadValuesAsynchronously(forKeys: ["tracks"]) { [weak self] in
                DispatchQueue.main.async {
                    guard let self, let t = asset.tracks(withMediaType: .audio).first else { return }
                    self.installEQ(on: item, track: t)
                }
            }
        }
        return item
    }

    /// 给播放项挂十段均衡器（切换音效只改增益，不重建播放项）
    private func installEQ(on item: AVPlayerItem, track: AVAssetTrack) {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passUnretained(audioEQ).toOpaque(),
            `init`: tapInit,
            finalize: tapFinalize,
            prepare: tapPrepare,
            unprepare: tapUnprepare,
            process: tapProcess
        )
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                                kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr, let created = tap else { return }
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = created
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        item.audioMix = mix
        currentTap = created
    }

    // ---- 本地音频缓存 ----
    private var cacheDir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("yyaudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func cachedFile(_ id: Int) -> URL? {
        let f = cacheDir.appendingPathComponent("\(id).mp3")
        return FileManager.default.fileExists(atPath: f.path) ? f : nil
    }

    private func cacheAudioBehind(_ url: String, track: Track) {
        guard track.id > 0, cachedFile(track.id) == nil, let u = URL(string: url) else { return }
        let dest = cacheDir.appendingPathComponent("\(track.id).mp3")
        var req = URLRequest(url: u)
        req.timeoutInterval = 90
        let task = URLSession.shared.downloadTask(with: req) { tmp, resp, _ in
            guard let tmp,
                  let code = (resp as? HTTPURLResponse)?.statusCode,
                  code == 200 || code == 206 else { return }
            // 只缓存完整音轨：酷我语音占位/试听片段绝不落盘，避免下次直接从缓存放出提示音
            let expected = Double(track.durationMs) / 1000
            if expected > 30 {
                guard let f = try? AVAudioFile(forReading: tmp) else { return }
                let secs = Double(f.length) / f.processingFormat.sampleRate
                if secs < expected * 0.6 { return }
            }
            try? FileManager.default.moveItem(at: tmp, to: dest)
        }
        cacheTasks[track.id] = task
        task.resume()
    }

    private func playLocalFile(_ url: URL, _ track: Track) -> Bool {
        do {
            let f = try AVAudioFile(forReading: url)
            let secs = Double(f.length) / f.processingFormat.sampleRate
            let expected = Double(track.durationMs) / 1000
            if expected > 30, secs < expected * 0.6 {
                // 旧版本可能把酷我提示音/试听片段缓存成了本地文件：删掉，改走网络重新解析
                try? FileManager.default.removeItem(at: url)
                return false
            }
            av.pause()
            av.replaceCurrentItem(with: nil)
            streaming = false
            node.stop()
            file = f
            externalSource = "本地缓存"
            servedLevel = "本地"
            progress = 0
            duration = Double(f.length) / f.processingFormat.sampleRate
            schedule(from: 0)
            record(track)
            prefetchNext()
            isLoading = false
            return true
        } catch {
            try? FileManager.default.removeItem(at: url)
            return false
        }
    }

    /// 本地缓存是否为完整音轨：旧版本可能把酷我语音提示/试听片段缓存成 <id>.mp3，
    /// 发现是短音频就删掉，让后续逻辑重新从网络解析。
    private func cachedLooksComplete(_ url: URL, track: Track) -> Bool {
        let expected = Double(track.durationMs) / 1000
        guard expected > 30 else { return true }
        guard let f = try? AVAudioFile(forReading: url) else { return true }
        let secs = Double(f.length) / f.processingFormat.sampleRate
        if secs < expected * 0.6 {
            try? FileManager.default.removeItem(at: url)
            return false
        }
        return true
    }

    /// 单首校验（供搜索结果逐条验证用）
    func verifyOne(_ t: Track) async -> (Int, Bool) {
        await checkOne(t)
    }

    /// 搜索后预校验（官网铁律）：并行验证前 limit 首，返回「确认能完整播放」的歌曲 id 集合。
    /// 拿不到完整音频的歌会被过滤掉，搜索结果里绝不出现。
    func verifyPlayable(_ tracks: [Track], limit: Int = 24) async -> Set<Int> {
        let target = Array(tracks.prefix(limit))
        var ok = Set<Int>()
        await withTaskGroup(of: (Int, Bool).self) { group in
            var it = target.makeIterator()
            for _ in 0..<8 { if let t = it.next() { group.addTask { await self.checkOne(t) } } }
            for await (id, good) in group {
                if good { ok.insert(id) }
                if let t = it.next() { group.addTask { await self.checkOne(t) } }
            }
        }
        return ok
    }

    private func checkOne(_ t: Track) async -> (Int, Bool) {
        if let _ = urlCache[t.id], let at = urlCacheAt[t.id], Date().timeIntervalSince(at) < 600 {
            return (t.id, true)
        }
        if let ext = await ExternalSources.resolveFirst(t),
           let u = URL(string: ext.url), await Self.probe(u) {
            urlCache[t.id] = ext.url
            urlCacheAt[t.id] = Date()
            return (t.id, true)
        }
        let officialTask: Task<String?, Never> = Task { await self.officialURL(t) }
        if let raw = await Self.awaitWithTimeout(officialTask, 3.0), let u = URL(string: raw), await Self.probe(u) {
            urlCache[t.id] = raw
            urlCacheAt[t.id] = Date()
            return (t.id, true)
        }
        return (t.id, false)
    }

    /// 可选结果的任务超时：Task<T?, Never> 超时就返回 nil，不会把 Optional 套两层
    private static func awaitWithTimeout<T>(_ task: Task<T?, Never>, _ seconds: Double) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await task.value }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            let first = await group.next()
            group.cancelAll()
            return first ?? nil
        }
    }

    private func schedule(from seconds: Double) {
        streaming = false
        guard let f = file else { return }
        let rate = f.processingFormat.sampleRate
        let total = AVAudioFramePosition(f.length)
        let start = AVAudioFramePosition(max(0, min(Double(total), seconds * rate)))
        let remaining = AVAudioFrameCount(max(0, total - start))
        guard remaining > 0 else { return }

        generation += 1
        let gen = generation
        node.stop()
        node.scheduleSegment(f, startingFrame: start, frameCount: remaining, at: nil) { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == gen, self.isPlaying else { return }
                self.advanceAfterEnd()
            }
        }
        offset = seconds
        duration = Double(total) / rate
        progress = seconds
        if !engine.isRunning { try? engine.start() }
        node.play()
        isPlaying = true
        isLoading = false
        updateNowPlaying()
    }

    private func tick() {
        if streaming {
            let t = av.currentTime().seconds
            if t.isFinite { progress = max(0, t) }
            if let d = av.currentItem?.duration.seconds, d.isFinite, d > 0 { duration = d }
            if Int(progress) != Int(lastNowPlayingProgress) {
                lastNowPlayingProgress = progress
                updateNowPlaying()
            }
            // 铁律：试听片段/半截音频自动换源，绝不放半截
            if let cur = current {
                let expected = Double(cur.durationMs) / 1000
                if expected > 30, duration > 0, duration < expected * 0.5, av.currentItem?.status == .readyToPlay {
                    streaming = false
                    av.pause()
                    urlCache.removeValue(forKey: cur.id)
                    urlCacheAt.removeValue(forKey: cur.id)
                    if lastStreamFailID != cur.id {
                        lastStreamFailID = cur.id
                        fastBlocked.insert(cur.id)
                        Task { await loadCurrent() }
                    } else {
                        error = "这首暂时播放不了，换一首试试"
                        if queue.count > 1 && autoSkips < 3 { autoSkips += 1; playNext() }
                    }
                    return
                }
            }
            if av.currentItem?.status == .failed {
                streaming = false
                av.pause()
                // 直链可能刚过期：让服务端重新解析一次再试（只重试一次，避免死循环）
                if let id = current?.id, lastStreamFailID != id {
                    lastStreamFailID = id
                    urlCache.removeValue(forKey: id)
                    streamBlocked.remove(id)
                    fastBlocked.insert(id)
                    Task { await loadCurrent() }
                } else {
                    error = "这首暂时播放不了，换一首试试"
                    if queue.count > 1 && autoSkips < 3 {
                        autoSkips += 1
                        playNext()
                    }
                }
            }
            return
        }
        guard let f = file, isPlaying else { return }
        if let nodeTime = node.lastRenderTime, let playerTime = node.playerTime(forNodeTime: nodeTime) {
            let played = Double(playerTime.sampleTime) / f.processingFormat.sampleRate + offset
            progress = min(max(0, played), max(duration, 0.01))
        }
        // 每秒刷新一次锁屏进度（不需要每帧）
        if Int(progress) != Int(lastNowPlayingProgress) {
            lastNowPlayingProgress = progress
            updateNowPlaying()
        }
    }

    private func advanceAfterEnd() {
        let n = max(1, queue.count)
        switch playMode {
        case .single:
            // 单曲循环：从头再放一遍
            progress = 0
            if streaming {
                av.seek(to: .zero)
                av.play()
                isPlaying = true
            } else if file != nil {
                schedule(from: 0)
            }
            updateNowPlaying()
        case .list:
            index = (index + 1) % n
            Task { await loadCurrent() }
        case .shuffle:
            let others = (0..<n).filter { $0 != index }
            index = others.randomElement() ?? 0
            Task { await loadCurrent() }
        }
    }

    func toggle() {
        if streaming {
            if isPlaying { av.pause() } else { av.play() }
            isPlaying.toggle()
            updateNowPlaying()
            return
        }
        if isPlaying {
            node.pause()
            isPlaying = false
        } else {
            if !node.isPlaying { node.play() }
            isPlaying = true
        }
        updateNowPlaying()
    }

    func seek(_ t: Double) {
        if streaming {
            let target = max(0, t)
            av.seek(to: CMTime(seconds: target, preferredTimescale: 600))
            progress = target
            updateNowPlaying()
            return
        }
        guard file != nil else { return }
        let wasPlaying = isPlaying
        schedule(from: max(0, t))
        if !wasPlaying { node.pause(); isPlaying = false }
        updateNowPlaying()
    }

    func setVolume(_ v: Double) {
        volume = min(max(v, 0), 1)
        // 统一走系统音量：和手机音量键完全一致，App 内音量条也实时联动
        ensureVolumeView()
        if let slider = systemVolumeView?.subviews.compactMap({ $0 as? UISlider }).first {
            let target = Float(volume)
            DispatchQueue.main.async { slider.value = target }
        }
        engine.mainMixerNode.outputVolume = 1.0
        av.volume = 1.0
    }

    func setEffect(_ e: SoundEffect) {
        soundEffect = e
        UserDefaults.standard.set(e.rawValue, forKey: "youyou.effect")
        // 只调整均衡器参数，不重新加载当前歌曲，播放不中断
        applyEffect(e)
    }

    func setSleepTimer(minutes: Int) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepRemaining = nil
        guard minutes > 0 else { return }
        sleepRemaining = minutes * 60
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let r = self.sleepRemaining, r > 1 {
                    self.sleepRemaining = r - 1
                } else {
                    self.sleepTimer?.invalidate()
                    self.sleepTimer = nil
                    self.sleepRemaining = nil
                    if self.isPlaying { self.toggle() }
                }
            }
        }
    }

    func setQuality(_ q: QualityLevel) {
        requestedLevel = q
        UserDefaults.standard.set(q.rawValue, forKey: "youyou.quality")
        Task { await loadCurrent() }
    }

    private func record(_ t: Track) {
        history.removeAll { $0.id == t.id }
        history.insert(t, at: 0)
        if history.count > 100 { history = Array(history.prefix(100)) }
        if let d = try? JSONEncoder().encode(history) { UserDefaults.standard.set(d, forKey: "youyou.history") }
    }

    func playLocal(url: URL) {
        do {
            let f = try AVAudioFile(forReading: url)
            av.pause()
            av.replaceCurrentItem(with: nil)
            streaming = false
            node.stop()
            let fileName = url.deletingPathExtension().lastPathComponent
            let parts = fileName.components(separatedBy: " - ")
            let title = parts.first ?? fileName
            let artist = parts.count > 1 ? parts[1] : "本地文件"
            let base = url.deletingPathExtension()
            let coverPath = base.appendingPathExtension("jpg")
            let hasCover = FileManager.default.fileExists(atPath: coverPath.path)
            let local = Track(id: -abs(url.hashValue), name: title, artists: [artist], album: "已下载",
                              coverURL: hasCover ? "file://" + coverPath.path : nil,
                              durationMs: 0, source: "local", sourceId: url.lastPathComponent)
            let lrcPath = base.appendingPathExtension("lrc")
            localLyrics = (try? String(contentsOf: lrcPath, encoding: .utf8))
            queue = [local]
            index = 0
            file = f
            servedLevel = "本地"
            externalSource = nil
            progress = 0
            duration = Double(f.length) / f.processingFormat.sampleRate
            schedule(from: 0)
        } catch {
            self.error = "本地文件读取失败"
        }
    }

    func downloadCurrent(level: QualityLevel? = nil) async {
        guard let track = current else { return }
        let wanted = level ?? requestedLevel
        downloadMessage = "正在下载…"
        var urlStr: String?
        // 0) 正在播放/刚播放过：直接复用已经解析好的直链，省一次网络往返（下载更快）
        if let cached = urlCache[track.id], let at = urlCacheAt[track.id], Date().timeIntervalSince(at) < 600 {
            urlStr = cached
        }
        // 1) 否则用服务端解析的直链（QQ 会员线路：在线能播的歌都能下载）
        if urlStr == nil, let official = await officialURL(track) {
            urlStr = official
        }
        // 2) 网易云官方音源接口
        if urlStr == nil {
            var lvl: QualityLevel? = wanted
            while let l = lvl {
                if let r = try? await NetEaseAPI.songURL(track.id, level: l.rawValue), let u = r.url, !u.isEmpty {
                    urlStr = u
                    break
                }
                lvl = l.downgrade
            }
        }
        // 3) 第三方音源
        if urlStr == nil, let ext = await ExternalSources.resolve(track) { urlStr = ext.url }
        guard let urlStr, let url = URL(string: urlStr) else {
            flashDownload("拿不到下载地址")
            return
        }
        let ext = (urlStr as NSString).pathExtension
        let fileExt = ext.isEmpty ? "mp3" : ext
        let name = safeName(track.name) + " - " + safeName(track.artistText) + "." + fileExt
        let fm = FileManager.default
        let dir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Downloads", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(name)
        // 0) 播放时已经缓存到本地：直接复制，秒下（不再走网络）
        if let cached = cachedFile(track.id), cachedLooksComplete(cached, track: track) {
            if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
            if (try? fm.copyItem(at: cached, to: dest)) != nil {
                await saveDownloadExtras(base: dest.deletingPathExtension(), track: track)
                DownloadStore.add(DownloadedTrack(fileName: name, title: track.name, artist: track.artistText,
                                                  cover: track.coverURL, at: Date().timeIntervalSince1970))
                flashDownload("下载完成")
                return
            }
        }
        // 0.5) 后台缓存正在下载同一首：等它下完再复制，避免重复下载抢带宽
        if let running = cacheTasks[track.id], running.state == .running {
            for _ in 0..<240 {
                if let cached = cachedFile(track.id), cachedLooksComplete(cached, track: track) {
                    if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
                    if (try? fm.copyItem(at: cached, to: dest)) != nil {
                        await saveDownloadExtras(base: dest.deletingPathExtension(), track: track)
                        DownloadStore.add(DownloadedTrack(fileName: name, title: track.name, artist: track.artistText,
                                                          cover: track.coverURL, at: Date().timeIntervalSince1970))
                        flashDownload("下载完成")
                        return
                    }
                }
                if running.state != .running { break }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 90
            req.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")
            let (tmp, resp) = try await URLSession.shared.download(for: req)
            // 校验是不是真的音频文件：拒绝 HTML/JSON 假文件
            var head = Data()
            if let fh = try? FileHandle(forReadingFrom: tmp) {
                head = fh.readData(ofLength: 64)
                try? fh.close()
            }
            let text = String(data: head.prefix(16), encoding: .utf8) ?? ""
            guard !text.hasPrefix("<") && !text.hasPrefix("{") else {
                throw NSError(domain: "yy", code: 1, userInfo: [NSLocalizedDescriptionKey: "not audio"])
            }
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 || status == 206 else { throw NSError(domain: "yy", code: 2, userInfo: [NSLocalizedDescriptionKey: "http " + String(status)]) }
            // 下载也要拦住 4 秒语音占位/试听片段，别让用户把提示音存成歌曲
            let expected = Double(track.durationMs) / 1000
            if expected > 30, let f = try? AVAudioFile(forReading: tmp) {
                let secs = Double(f.length) / f.processingFormat.sampleRate
                if secs < expected * 0.6 { throw NSError(domain: "yy", code: 3, userInfo: [NSLocalizedDescriptionKey: "short audio"]) }
            }
            if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
            try fm.moveItem(at: tmp, to: dest)
            await saveDownloadExtras(base: dest.deletingPathExtension(), track: track)
            DownloadStore.add(DownloadedTrack(fileName: name, title: track.name, artist: track.artistText,
                                              cover: track.coverURL, at: Date().timeIntervalSince1970))
            flashDownload("下载完成")
        } catch {
            flashDownload("下载失败")
        }
    }

    /// 下载附带：封面 + 歌词（失败不影响音频）
    private func saveDownloadExtras(base: URL, track: Track) async {
        let fm = FileManager.default
        if let cover = track.coverURL, let cu = URL(string: cover) {
            if let (ctmp, _) = try? await URLSession.shared.download(from: cu) {
                let cdest = base.appendingPathExtension("jpg")
                try? fm.removeItem(at: cdest)
                try? fm.moveItem(at: ctmp, to: cdest)
            }
        }
        var lrcText = ""
        if !lyricFromServer.isEmpty {
            lrcText = lyricFromServer.compactMap { d -> String? in
                guard let t = d["text"] as? String else { return nil }
                let sec = (d["t"] as? NSNumber)?.doubleValue ?? 0
                let m = Int(sec) / 60
                let s = sec - Double(m * 60)
                return String(format: "[%02d:%05.2f]%@", m, s, t)
            }.joined(separator: "\n")
        }
        if lrcText.isEmpty, let (lrc, tlyric) = try? await NetEaseAPI.lyric(track.id) {
            lrcText = lrc ?? ""
            if let t = tlyric, !t.isEmpty { lrcText += "\n" + t }
        }
        if !lrcText.isEmpty {
            try? lrcText.write(to: base.appendingPathExtension("lrc"), atomically: true, encoding: .utf8)
        }
    }

    /// 用 Range 请求快速判断链接是否真的可下载（避免整首下完才发现是死链）
    private static func probe(_ url: URL) async -> Bool {
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("bytes=0-1024", forHTTPHeaderField: "Range")
        req.setValue("https://music.163.com", forHTTPHeaderField: "Referer")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse else { return false }
        return http.statusCode == 200 || http.statusCode == 206
    }

    /// 预热一批歌曲（默认 15 首，双并发）：把直链提前解析好并记住音源，点开就秒播
    func prewarmMany(_ tracks: [Track], count: Int = 15) {
        prewarmTask?.cancel()
        prewarmTask = Task { [weak self] in
            guard let self else { return }
            var idx = 0
            while idx < min(count, tracks.count), !Task.isCancelled {
                let slice = Array(tracks.dropFirst(idx).prefix(3))
                await withTaskGroup(of: Void.self) { group in
                    for t in slice {
                        group.addTask { @MainActor [weak self] in
                            guard let self else { return }
                            if let c = self.urlCache[t.id], let at = self.urlCacheAt[t.id],
                               Date().timeIntervalSince(at) < 300, !c.isEmpty { return }
                            if self.streamBlocked.contains(t.id) { return }
                            if let (src, u) = await self.resolveOne(t) {
                                self.urlCache[t.id] = u
                                self.urlCacheAt[t.id] = Date()
                                self.prewarmedSource[t.id] = src
                            }
                        }
                    }
                }
                idx += 3
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
        }
    }

    /// 预热：把接下来几首的播放直链提前解析好，点开就是秒播（漫游/推荐列表加载后调用）
    func prewarm(_ tracks: [Track], count: Int = 4) {
        prewarmMany(tracks, count: count)
    }

    private func prefetchNext() {
        guard queue.count > 1 else { return }
        let nextIndex = index + 1
        guard nextIndex < queue.count else { return }
        let nextTrack = queue[nextIndex]
        Task {
            // 预取也走官方线路：服务端解析+验证，下一首点击即播
            if let tok = YouyouAPI.authToken {
                var path = "/auth/stream-token?id=\(nextTrack.id)"
                let q = nextTrack.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? nextTrack.name
                let a = nextTrack.artistText.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? nextTrack.artistText
                path += "&name=" + q + "&artist=" + a
                if let d = try? await YouyouAPI.request(path, token: tok),
                   let t = d["t"] as? String {
                    self.prefetchURL = "https://yy.ytw.asia/player-api/audio?id=\(nextTrack.id)&t=" + t + "&k=" + YouyouAPI.appKey
                    self.prefetchID = nextTrack.id
                    return
                }
            }
            var lvl: QualityLevel? = requestedLevel
            while let l = lvl {
                if let r = try? await NetEaseAPI.songURL(nextTrack.id, level: l.rawValue), let u = r.url, !u.isEmpty {
                    self.prefetchURL = u
                    self.prefetchID = nextTrack.id
                    return
                }
                lvl = l.downgrade
            }
        }
    }

    private func flashDownload(_ msg: String) {
        downloadMessage = msg
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if downloadMessage == msg { downloadMessage = nil }
        }
    }

    private func safeName(_ s: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
        return s.components(separatedBy: invalid).joined(separator: "_")
    }
}
