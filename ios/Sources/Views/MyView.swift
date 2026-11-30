import SwiftUI
import UIKit

struct MyView: View {
    @EnvironmentObject var session: Session
    @State private var showSettings = false
    @State private var savedPlaylists: [SavedPlaylist] = PlaylistStore.all()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        avatarView
                        VStack(alignment: .leading, spacing: 4) {
                            Text(session.profile?.nickname ?? "未登录").font(.title3.bold())
                            Text(session.profile?.email ?? "").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    NavigationLink { DownloadsView() } label: {
                        row("arrow.down.circle.fill", "已下载", "")
                    }
                }

                Section("我的音乐") {
                    NavigationLink { FavoritesView() } label: {
                        row("heart.fill", "我的喜欢", "\(session.favorites.count) 首")
                    }
                    NavigationLink { DailyView() } label: {
                        row("calendar", "每日推荐", "")
                    }
                    NavigationLink { RecentView() } label: {
                        row("clock.fill", "最近播放", "")
                    }
                    NavigationLink { PlaylistsView() } label: {
                        row("star.fill", "我的歌单", "\(session.playlists.count) 个")
                    }
                }

                Section("收藏的歌单") {
                    let saved = savedPlaylists
                    if saved.isEmpty {
                        Text("在歌单页点右上角红心收藏").font(.footnote).foregroundColor(.secondary)
                    } else {
                        ForEach(saved) { p in
                            NavigationLink {
                                PlaylistDetailView(playlistId: p.id, title: p.name)
                            } label: {
                                HStack {
                                    CoverView(url: p.cover, size: 40)
                                    Text(p.name).lineLimit(1)
                                    Spacer()
                                    Text("\(p.count)").font(.footnote).foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .listRowBackground(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08)))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
            )
            .pageBackground()
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle("我的")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape.fill") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .task {
                await session.refresh()
                await PlaylistStore.syncFromServer()
                savedPlaylists = PlaylistStore.all()
            }
            .refreshable {
                await session.refresh()
                await PlaylistStore.syncFromServer()
                savedPlaylists = PlaylistStore.all()
            }
        }
    }

    private var avatarView: some View {
        RemoteImage(url: session.profile?.avatar, fallback: AnyView(avatarPlaceholder))
            .frame(width: 56, height: 56)
            .clipShape(Circle())
    }

    private var avatarPlaceholder: some View {
        ZStack {
            Color.red.opacity(0.15)
            Image(systemName: "person.fill").foregroundColor(.red)
        }
    }

    private func row(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack {
            Image(systemName: icon).foregroundColor(.red).frame(width: 24)
            Text(title)
            Spacer()
            if !value.isEmpty { Text(value).font(.footnote).foregroundColor(.secondary) }
        }
    }
}



struct DownloadsView: View {
    @EnvironmentObject var player: PlayerEngine
    @State private var files: [String] = []
    @State private var shareItem: ShareItem?
    @State private var editing = false
    @State private var selected = Set<String>()

    private let audioExts = ["mp3", "flac", "m4a", "aac", "wav", "ogg"]

    var body: some View {
        List {
            if files.isEmpty {
                Text("还没有下载的歌。播放页右上角可以下载。").font(.footnote).foregroundColor(.secondary)
            }
            ForEach(files, id: \.self) { f in
                HStack(spacing: 10) {
                    if editing {
                        Image(systemName: selected.contains(f) ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(selected.contains(f) ? .red : .secondary)
                    }
                    CoverView(url: coverURL(f), size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f).font(.subheadline).lineLimit(1)
                        if !editing {
                            Text("点击播放 · 左滑删除").font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    if !editing {
                        Button {
                            if let u = fileURL(f) { DocShare.shared.open(prepareShare(u)) }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if editing {
                        if selected.contains(f) { selected.remove(f) } else { selected.insert(f) }
                    } else if let url = fileURL(f) {
                        player.playLocal(url: url)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        delete(f)
                    } label: { Label("删除", systemImage: "trash") }
                }
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    Button {
                        if let u = fileURL(f) { DocShare.shared.open(prepareShare(u)) }
                    } label: { Label("其他应用", systemImage: "app.badge") }
                    .tint(.blue)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("已下载")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(editing ? "完成" : "选择") {
                    editing.toggle()
                    if !editing { selected.removeAll() }
                }
            }
            if editing {
                ToolbarItem(placement: .bottomBar) {
                    Button(role: .destructive) {
                        deleteSelected()
                    } label: {
                        Text(selected.isEmpty ? "删除所选" : "删除所选（\(selected.count)）")
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
        }
        .task { load() }
    }

    private func delete(_ name: String) {
        let dir = downloadsDir()
        let base = dir.appendingPathComponent(name).deletingPathExtension()
        let fm = FileManager.default
        try? fm.removeItem(at: dir.appendingPathComponent(name))
        try? fm.removeItem(at: base.appendingPathExtension("jpg"))
        try? fm.removeItem(at: base.appendingPathExtension("lrc"))
        selected.remove(name)
        load()
    }

    private func deleteSelected() {
        for f in selected { delete(f) }
        selected.removeAll()
        editing = false
        load()
    }

    private func downloadsDir() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Downloads")
    }

    private func prepareShare(_ url: URL) -> URL {
        let ext = url.pathExtension.lowercased()
        let ok = ["mp3", "m4a", "flac", "aac", "wav"].contains(ext) ? ext : "mp3"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Share", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = url.deletingPathExtension().lastPathComponent
        let dest = dir.appendingPathComponent("\(base).\(ok)")
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.copyItem(at: url, to: dest); return dest } catch { return url }
    }

    private func fileURL(_ name: String) -> URL? {
        let u = downloadsDir().appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    private func coverURL(_ name: String) -> String? {
        let base = downloadsDir().appendingPathComponent(name).deletingPathExtension()
        for ext in ["jpg", "jpeg", "png"] {
            let f = base.appendingPathExtension(ext)
            if FileManager.default.fileExists(atPath: f.path) { return "file://" + f.path }
        }
        return nil
    }

    private func load() {
        let all = (try? FileManager.default.contentsOfDirectory(atPath: downloadsDir().path)) ?? []
        files = all.filter { audioExts.contains(($0 as NSString).pathExtension.lowercased()) }.sorted()
    }
}

final class DocShare {
    static let shared = DocShare()
    private var controller: UIDocumentInteractionController?

    func open(_ url: URL) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return }
        let dic = UIDocumentInteractionController(url: url)
        dic.name = url.lastPathComponent
        controller = dic
        dic.presentOptionsMenu(from: root.view.bounds, in: root.view, animated: true)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct FavoritesView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var player: PlayerEngine

    var body: some View {
        List {
            if session.favorites.isEmpty {
                Text("在搜索或歌单里点红心，歌就会收到这里。").font(.footnote).foregroundColor(.secondary)
            }
            ForEach(session.favorites) { ref in
                FavoriteRow(ref: ref) {
                    if let t = track(from: ref) { player.play([t], startAt: 0) }
                }
                .swipeActions {
                    Button(role: .destructive) {
                        Task { await session.removeFavorite(ref) }
                    } label: { Label("取消收藏", systemImage: "heart.slash") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("我的喜欢")
    }
}

struct DailyView: View {
    @EnvironmentObject var player: PlayerEngine
    @State private var songs: [Track] = []
    @State private var loading = true

    var body: some View {
        List {
            if songs.isEmpty && !loading {
                Text("每日推荐需要先绑定网易云音源账号（登录页扫码）。").font(.footnote).foregroundColor(.secondary)
            }
            ForEach(songs) { t in
                TrackRow(track: t, isCurrent: player.current?.id == t.id, isFavorite: false,
                         onToggleFavorite: {}, onTap: { player.play(songs, startAt: songs.firstIndex(of: t) ?? 0) })
            }
            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("每日推荐")
        .task {
            songs = (try? await NetEaseAPI.dailyRecommendSongs()) ?? []
            loading = false
        }
    }
}

struct RecentView: View {
    @EnvironmentObject var player: PlayerEngine
    @State private var items: [Track] = []

    var body: some View {
        List {
            if items.isEmpty {
                Text("还没有播放记录").font(.footnote).foregroundColor(.secondary)
            }
            ForEach(items) { t in
                TrackRow(track: t, isCurrent: player.current?.id == t.id, isFavorite: false,
                         onToggleFavorite: {}, onTap: { player.play(items, startAt: items.firstIndex(of: t) ?? 0) })
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("最近播放")
        .onAppear { items = player.history }
    }
}

struct PlaylistsView: View {
    @EnvironmentObject var session: Session
    @State private var showCreate = false
    @State private var newName = ""

    var body: some View {
        List {
            if session.playlists.isEmpty {
                Text("还没有歌单，点右上角 + 新建。").font(.footnote).foregroundColor(.secondary)
            }
            ForEach(session.playlists) { p in
                NavigationLink {
                    YouyouPlaylistDetailView(playlistId: p.id, name: p.name)
                } label: {
                    HStack {
                        Image(systemName: "music.note.list").foregroundColor(.red)
                        Text(p.name)
                        Spacer()
                        Text("\(p.count)").foregroundColor(.secondary)
                    }
                }
                .swipeActions {
                    Button(role: .destructive) {
                        Task { await session.deletePlaylist(p.id) }
                    } label: { Label("删除", systemImage: "trash") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("我的歌单")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showCreate = true } label: { Image(systemName: "plus") }
            }
        }
        .alert("新建歌单", isPresented: $showCreate) {
            TextField("歌单名字", text: $newName)
            Button("创建") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { Task { await session.createPlaylist(n); newName = "" } }
            }
            Button("取消", role: .cancel) { newName = "" }
        }
    }
}
