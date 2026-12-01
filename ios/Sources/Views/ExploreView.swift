import SwiftUI

struct ExploreView: View {
    @AppStorage("fx.cats") private var catsRaw = "全部,推荐歌单,精品歌单,排行榜,官方,华语,流行,摇滚,电子,民谣,说唱,爵士,古典,轻音乐"
    @State private var cat = "全部"
    @State private var playlists: [PlaylistSummary] = []
    @State private var loading = false
    @State private var pending = ""
    @State private var showReorder = false
    @State private var openPlaylist: PlaylistSummary?
    @State private var showSearchPrompt = false
    @State private var searchQuery = ""
    @State private var goResults = false

    private var cats: [String] { catsRaw.split(separator: ",").map(String.init) }

    private var rows: [[PlaylistSummary]] {
        var out: [[PlaylistSummary]] = []
        var i = 0
        var hero = true
        while i < playlists.count {
            if hero {
                out.append([playlists[i]])
                i += 1
                hero = false
            } else {
                let end = min(i + 3, playlists.count)
                out.append(Array(playlists[i..<end]))
                i = end
                hero = true
            }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center) {
                        Text("精选").font(.system(size: 34, weight: .bold))
                        Spacer()
                        EmptyView()
                    }
                    .padding(.horizontal)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(cats, id: \.self) { c in
                                Button {
                                    cat = c
                                    Task { await load() }
                                } label: {
                                    Text(c)
                                        .font(.subheadline)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                        .background(cat == c ? Color.red : Color.secondary.opacity(0.12))
                                        .foregroundColor(cat == c ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            Button {
                                showReorder = true
                            } label: {
                                Image(systemName: "arrow.up.arrow.down")
                                    .font(.subheadline)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Color.secondary.opacity(0.12))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal)
                    }
                    .frame(height: 44)
                    .zIndex(2)

                    VStack(spacing: 14) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                            if row.count == 1 {
                                heroCard(row[0])
                            } else {
                                HStack(spacing: 10) {
                                    ForEach(row) { p in
                                        smallCard(p)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }

                    if loading { HStack { Spacer(); ProgressView(); Spacer() }.padding() }
                }
                .padding(.top, 8)
                .padding(.bottom, 110)
            }
            .navigationBarTitleDisplayMode(.inline)
            .pageBackground()
            .sheet(item: $openPlaylist) { p in
                NavigationStack {
                    PlaylistDetailView(playlistId: p.id, title: p.name)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { openPlaylist = nil }
                            }
                        }
                }
            }
            .sheet(isPresented: $showReorder) {
                CategoryOrderSheet(cats: cats) { list in
                    catsRaw = list.joined(separator: ",")
                }
            }
            .task { await load() }
        }
    }

    private func heroCard(_ p: PlaylistSummary) -> some View {
        Button { openPlaylist = p } label: {

            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: URL(string: p.coverURL ?? "")) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(height: 190)
                .frame(maxWidth: .infinity)
                .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(.headline).foregroundColor(.white).lineLimit(2)
                    if !p.playCountText.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill").font(.system(size: 9))
                            Text(p.playCountText).font(.caption2)
                        }
                        .foregroundColor(.white.opacity(0.85))
                    }
                }
                .padding(14)
            }
            .frame(height: 190)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal)
        }
        .buttonStyle(.plain)
    }

    private func smallCard(_ p: PlaylistSummary) -> some View {
        Button { openPlaylist = p } label: {
            VStack(alignment: .leading, spacing: 5) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(
                        AsyncImage(url: URL(string: p.coverURL ?? "")) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFill()
                            } else {
                                Color.secondary.opacity(0.15)
                            }
                        }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .topTrailing) {
                        if !p.playCountText.isEmpty {
                            Text(p.playCountText)
                                .font(.system(size: 9))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(.black.opacity(0.4))
                                .cornerRadius(6).padding(5)
                        }
                    }
                Text(p.name).font(.caption2).lineLimit(2).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func submitSearch() {
        let q = searchQuery.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        showSearchPrompt = false
        goResults = true
    }

    private func move(_ c: String, _ delta: Int) {
        var list = cats
        guard let i = list.firstIndex(of: c) else { return }
        let j = i + delta
        guard j >= 0, j < list.count else { return }
        list.swapAt(i, j)
        catsRaw = list.joined(separator: ",")
    }

    private func load() async {
        loading = true
        switch cat {
        case "全部", "推荐歌单":
            playlists = (try? await NetEaseAPI.personalizedPlaylists(limit: 30)) ?? []
        case "精品歌单":
            playlists = (try? await NetEaseAPI.highQuality(limit: 30)) ?? []
        case "排行榜":
            playlists = (try? await NetEaseAPI.toplist()) ?? []
        default:
            playlists = (try? await NetEaseAPI.playlistsByCategory(cat)) ?? []
        }
        loading = false
    }
}

struct CategoryOrderSheet: View {
    @State var cats: [String]
    let onSave: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var editMode: EditMode = .active

    var body: some View {
        NavigationStack {
            List {
                ForEach(cats, id: \.self) { c in
                    Text(c)
                }
                .onMove { from, to in
                    cats.move(fromOffsets: from, toOffset: to)
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle("调整分类顺序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(cats)
                        dismiss()
                    }
                }
            }
        }
    }
}
