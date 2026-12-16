import SwiftUI

struct MovieDiscoveryView: View {
    @State private var category: MovieDiscoveryCategory = .all
    @State private var movies: [RadarrMovie] = []
    @State private var isLoading = false
    @State private var isConfigured = RadarrConfig.load().isConfigured
    @State private var errorMessage: String?
    @State private var selectedMovie: RadarrMovie?
    @State private var requestID = UUID()
    @State private var loadedCategory: MovieDiscoveryCategory?

    var body: some View {
        NavigationStack {
            Group {
                if !isConfigured {
                    ContentUnavailableView {
                        Label("先连接 Radarr", systemImage: "film.stack")
                    } description: {
                        Text("填写现有 Radarr 地址和 API Key，即可浏览热门电影，无需额外申请电影数据 Key。")
                    } actions: {
                        NavigationLink("配置 Radarr") { RadarrSettingsView() }
                            .buttonStyle(.borderedProminent)
                    }
                } else if isLoading && movies.isEmpty {
                    ProgressView("正在加载热门电影…")
                } else if let errorMessage, movies.isEmpty {
                    ContentUnavailableView {
                        Label("暂时无法加载榜单", systemImage: "wifi.exclamationmark")
                    } description: { Text(errorMessage) } actions: {
                        Button("重试") { Task { await load(force: true) } }
                            .buttonStyle(.borderedProminent)
                    }
                } else if movies.isEmpty {
                    ContentUnavailableView {
                        Label("暂无榜单内容", systemImage: "film")
                    } description: {
                        Text("当前榜单没有返回电影，可稍后刷新或切换另一榜单。")
                    } actions: {
                        Button("刷新") { Task { await load(force: true) } }
                    }
                } else {
                    movieGrid
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: category) { await load() }
            .navigationTitle("热门电影")
            .safeAreaInset(edge: .top, spacing: 0) {
                if isConfigured {
                    Picker("电影榜单", selection: $category) {
                        ForEach(MovieDiscoveryCategory.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                    .background(.bar)
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await load(force: true) }
                    } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("刷新热门电影")
                    .disabled(isLoading || !isConfigured)
                }
            }
            .fullScreenCover(item: $selectedMovie) { RadarrMovieDetailSheet(movie: $0) }
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("orbix.radarrLibraryChanged"))) { note in
            if let id = note.userInfo?["tmdbId"] as? Int,
               let existing = note.userInfo?["isExisting"] as? Bool {
                movies = movies.map { movie in
                    guard movie.tmdbId == id else { return movie }
                    var updated = movie
                    updated.libraryId = existing ? (note.userInfo?["movieId"] as? Int) : nil
                    updated.isExisting = existing
                    return updated
                }
            }
            Task { await RadarrApi.shared.invalidateDiscovery() }
        }
    }

    private var movieGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(category.title).font(.title3.bold())
                    Spacer()
                    if isLoading { ProgressView().controlSize(.small) }
                    Text("\(movies.count) 部").font(.caption).foregroundStyle(.secondary)
                }
                if let errorMessage {
                    Text("刷新失败，保留当前榜单：" + errorMessage)
                        .font(.footnote).foregroundStyle(.orange)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3),
                          alignment: .center, spacing: 22) {
                    ForEach(movies) { movie in
                        Button {
                            AppHaptics.light()
                            selectedMovie = movie
                        } label: {
                            DiscoveryMovieCard(movie: movie)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(movie.title)
                        .accessibilityHint("查看电影详情和下载资源")
                    }
                }
                Text("榜单由 Radarr 提供，来源为 TMDB。浏览不会自动添加或下载电影。")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            }
            .padding()
        }
        .refreshable { await load(force: true) }
    }

    private func load(force: Bool = false) async {
        isConfigured = RadarrConfig.load().isConfigured
        guard isConfigured else {
            movies = []
            errorMessage = nil
            isLoading = false
            return
        }
        let id = UUID()
        requestID = id
        let requestedCategory = category
        if loadedCategory != requestedCategory { movies = [] }
        isLoading = true
        errorMessage = nil
        do {
            let found = try await RadarrApi.shared.discover(requestedCategory, force: force)
            try Task.checkCancellation()
            guard requestID == id, category == requestedCategory else { return }
            movies = found
            loadedCategory = requestedCategory
            isLoading = false
        } catch is CancellationError {
            if requestID == id { isLoading = false }
        } catch {
            guard requestID == id, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }
}

private struct DiscoveryMovieCard: View {
    let movie: RadarrMovie

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                MoviePosterThumbnail(url: movie.posterURL.flatMap({ URL(string: $0) }),
                                     width: geometry.size.width, height: geometry.size.height)
            }
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                if movie.isInLibrary {
                    Text(movie.hasFile == true ? "已入库" : "已在 Radarr")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                        .padding(7)
                }
            }
            Text(movie.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
            HStack(spacing: 8) {
                Text(movie.year > 0 ? String(movie.year) : "年份待定")
                Spacer(minLength: 0)
                if let rating = movie.ratingValue, rating > 0 {
                    Text(String(format: "%.1f 分", rating)).foregroundStyle(.orange)
                } else {
                    Text("暂无评分")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}
