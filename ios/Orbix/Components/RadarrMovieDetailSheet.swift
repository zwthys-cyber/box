import SwiftUI

struct RadarrMovieDetailSheet: View {
    let movie: RadarrMovie
    @Environment(\.dismiss) private var dismiss

    @State private var isSearchingReleases = false
    @State private var releases: [RadarrRelease]?
    @State private var releaseError: String?
    @State private var addingGuid: String?
    @State private var addedGuids: Set<String> = []
    @State private var showAddedToast = false
    @State private var errorMessage: String?
    @State private var showErrorToast = false
    @State private var pendingRelease: RadarrRelease?
    @State private var showRejectionConfirmation = false
    @State private var qualityProfiles: [RadarrQualityProfile] = []
    @State private var rootFolders: [RadarrRootFolder] = []
    @State private var selectedQuality = 0
    @State private var selectedFolder = ""
    @State private var monitorMovie = true
    @State private var registeredMovieID: Int?
    @State private var releaseSearchTask: Task<Void, Never>?
    @State private var searchPhase: MovieReleaseSearch.Phase = .registering
    @State private var isLoadingDefaults = true
    @State private var showDeleteMovie = false
    @State private var isDeletingMovie = false
    @State private var releaseSearchToken: UUID?
    @State private var releaseSearchTimer: Task<Void, Never>?
    @State private var elapsedSearchSeconds = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    coverSection
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                headerSection

                if !movie.isInLibrary {
                    Section(registeredMovieID == nil ? "添加电影设置" : "电影配置（已登记）") {
                        Picker("质量配置", selection: $selectedQuality) {
                            Text("请选择").tag(0)
                            ForEach(qualityProfiles) { Text($0.name).tag($0.id) }
                        }
                        .disabled(isSearchingReleases || registeredMovieID != nil)
                        Picker("电影目录", selection: $selectedFolder) {
                            Text("请选择").tag("")
                            ForEach(rootFolders) { Text($0.path).tag($0.path) }
                        }
                        .disabled(isSearchingReleases || registeredMovieID != nil)
                        Toggle("监控后续画质升级", isOn: $monitorMovie)
                            .disabled(isSearchingReleases || registeredMovieID != nil)
                        Text("已在 Radarr 中的电影保留原有质量配置和目录。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                releasesSection

                if let overview = movie.overview, !overview.isEmpty {
                    Section(String(localized: "简介", comment: "Overview")) {
                        Text(overview)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                infoSection
                if removableMovieID != nil {
                    Section {
                        Button(role: .destructive) { showDeleteMovie = true } label: {
                            Label(isDeletingMovie ? "正在移除电影…" : "从 Radarr 移除电影", systemImage: "trash")
                        }
                        .disabled(isDeletingMovie || isSearchingReleases)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(movie.title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showDeleteMovie) {
            RadarrDeleteMovieSheet(title: movie.title) { deleteFiles, exclude in
                removeMovie(deleteFiles: deleteFiles, addImportExclusion: exclude)
            }
        }
        .task { await loadDefaults() }
        .onDisappear { stopWaiting() }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    let horizontal = value.translation.width
                    let vertical = value.translation.height
                    if !isDeletingMovie, horizontal > 80, abs(horizontal) > abs(vertical) * 1.5 {
                        dismiss()
                    }
                }
        )
        .accessibilityAction(named: Text("返回电影列表")) { dismiss() }
        .alert("该资源被 Radarr 拒绝", isPresented: $showRejectionConfirmation) {
            Button("取消", role: .cancel) { pendingRelease = nil }
            Button("确认尝试下载") {
                if let release = pendingRelease { addToQueue(release) }
                pendingRelease = nil
            }
        } message: {
            Text(pendingRelease?.rejectionReason ?? "请先确认片名、年份、画质和做种数。")
        }
        .toast(isPresented: $showAddedToast, type: .success, message: String(localized: "已添加到下载队列", comment: "Added to download queue"))
        .toast(isPresented: $showErrorToast, type: .error, message: errorMessage ?? String(localized: "操作失败", comment: "Operation failed"))
    }

    // MARK: - Cover

    @ViewBuilder
    private var coverSection: some View {
        if let poster = movie.posterURL, let url = URL(string: poster) {
            AsyncImage(url: url) { phase in
                if case .success(let img) = phase {
                    img.resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                } else {
                    placeholderCover
                }
            }
        } else {
            placeholderCover
        }
    }

    private var placeholderCover: some View {
        ZStack {
            Color(.secondarySystemGroupedBackground)
            Image(systemName: "film")
                .font(.largeTitle)
                .foregroundStyle(.tertiary)
        }
        .frame(height: 200)
    }

    // MARK: - Header

    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(movie.title)
                    .font(.title3.bold())

                if let original = movie.originalTitle, original != movie.title {
                    Text(original)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 16) {
                    Label(String(movie.year), systemImage: "calendar")
                    if let rating = movie.ratingValue, rating > 0 {
                        Label(String(format: "%.1f", rating), systemImage: "star.fill")
                    }
                    if let runtime = movie.runtime, runtime > 0 {
                        Label("\(runtime) 分钟", systemImage: "clock")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.tertiary)

                if let genres = movie.genres, !genres.isEmpty {
                    Text(genres.map(MovieGenre.localizedName).joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Releases

    private var releasesSection: some View {
        Section {
            if let releases {
                if releases.isEmpty {
                    ContentUnavailableView {
                        Label(String(localized: "未找到可下载资源", comment: "No releases found"), systemImage: "magnifyingglass")
                    } description: {
                        Text(String(localized: "本次搜索未返回可用资源，可稍后重新搜索。", comment: "No releases description"))
                    }
                } else {
                    ForEach(releases) { release in
                        releaseRow(release)
                    }
                }
                Button("重新搜索资源") {
                    self.releases = nil
                    searchReleases()
                }
                .disabled(isSearchingReleases || isDeletingMovie)
            } else {
                Button {
                    searchReleases()
                } label: {
                    HStack {
                        Label(resourceSearchButtonTitle, systemImage: "magnifyingglass")
                            .fontWeight(.semibold)
                        Spacer()
                        if isSearchingReleases || isLoadingDefaults {
                            ProgressView()
                        }
                    }
                }
                .disabled(isSearchingReleases || isLoadingDefaults || isDeletingMovie || isBackgroundSearching)

                if isSearchingReleases {
                    HStack {
                        Text("已等待 \(elapsedSearchSeconds) 秒 · 最多等待 90 秒")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("取消等待", role: .cancel) {
                            stopWaiting(message: "已停止转圈并转入后台等待，结果返回后会自动显示；您可以继续浏览或返回。", keepResultUpdates: true)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                if let releaseError {
                    Label(releaseError, systemImage: isBackgroundSearching ? "clock" : "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(isBackgroundSearching ? Color.secondary : Color.red)
                }
            }
        } header: {
            if let releases, !releases.isEmpty {
                Text(String(format: OrbixStrings.miscCountResults, releases.count))
            }
        } footer: {
            if releases == nil {
                Text(isSearchingReleases
                     ? "正在等待索引器返回；同一电影的进行中查询会复用，不会反复发起搜索。"
                     : String(localized: "通过 Radarr 搜索并下载，完成后由 Radarr 自动导入电影目录", comment: "Release search footer"))
            }
        }
    }

    private func releaseRow(_ release: RadarrRelease) -> some View {
        Button {
            if release.rejected == true {
                pendingRelease = release
                showRejectionConfirmation = true
            } else { addToQueue(release) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    if let reason = release.rejectionReason {
                        Label(reason, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                    Text(release.title)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    HStack(spacing: 10) {
                        if let quality = release.qualityName, !quality.isEmpty {
                            Text(quality)
                                .fontWeight(.semibold)
                                .foregroundStyle(.blue)
                        }
                        if let size = release.size, size > 0 {
                            Text(formatBytes(size))
                        }
                        if let seeders = release.seeders {
                            HStack(spacing: 2) {
                                Image(systemName: "arrow.up")
                                Text("\(seeders)")
                            }
                            .foregroundStyle(seeders > 0 ? Color.green : Color.secondary)
                        }
                        if let indexer = release.indexer, !indexer.isEmpty {
                            Text(indexer)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                if addingGuid == release.guid {
                    ProgressView()
                        .controlSize(.small)
                } else if addedGuids.contains(release.guid) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Image(systemName: "icloud.and.arrow.down")
                        .foregroundStyle(.blue)
                }
            }
        }
        .disabled(addingGuid != nil || addedGuids.contains(release.guid))
    }

    // MARK: - Info

    private var infoSection: some View {
        Section {
            LabeledContent("TMDB ID") {
                Text(String(movie.tmdbId)).monospacedDigit()
            }
            if let studio = movie.studio, !studio.isEmpty {
                LabeledContent(String(localized: "制片", comment: "Studio"), value: studio)
            }
        }
    }

    private func loadDefaults() async {
        isLoadingDefaults = true
        defer { isLoadingDefaults = false }
        do {
            async let libraryID = RadarrApi.shared.existingMovieID(tmdbId: movie.tmdbId)
            async let profiles = RadarrApi.shared.qualityProfiles()
            async let folders = RadarrApi.shared.rootFolders()
            let (p, f) = try await (profiles, folders)
            registeredMovieID = (try? await libraryID) ?? movie.libraryId
            qualityProfiles = p
            rootFolders = f
            let defaults = UserDefaults.standard
            let savedID = defaults.integer(forKey: "radarr_quality_profile")
            let savedFolder = defaults.string(forKey: "radarr_root_folder") ?? ""
            selectedQuality = p.contains { $0.id == savedID } ? savedID : (p.count == 1 ? p[0].id : 0)
            selectedFolder = f.contains { $0.path == savedFolder } ? savedFolder : (f.count == 1 ? f[0].path : "")
        } catch { releaseError = error.localizedDescription }
    }

    private var isBackgroundSearching: Bool { releaseSearchToken != nil && !isSearchingReleases }

    private var resourceSearchButtonTitle: String {
        if isLoadingDefaults { return "正在读取电影配置…" }
        if isSearchingReleases { return searchPhase.title }
        if isBackgroundSearching { return "后台检索中，结果将自动显示…" }
        return "搜索下载资源"
    }

    // MARK: - Search Releases

    private func searchReleases() {
        guard !isSearchingReleases, !isLoadingDefaults, !isDeletingMovie, !isBackgroundSearching else { return }
        isSearchingReleases = true
        searchPhase = registeredMovieID == nil ? .registering : .searching
        releaseError = nil
        elapsedSearchSeconds = 0
        let waitStartedAt = Date()
        let token = UUID()
        releaseSearchToken = token
        AppHaptics.light()
        let knownID = registeredMovieID
        let selectedMovie = movie
        let quality = selectedQuality
        let folder = selectedFolder
        let monitored = monitorMovie
        releaseSearchTask = Task {
            do {
                let result = try await MovieReleaseSearch.run(
                    register: {
                        if let knownID { return knownID }
                        return try await RadarrApi.shared.ensureInLibrary(selectedMovie, qualityProfileId: quality,
                                                                          rootFolderPath: folder, monitored: monitored)
                    },
                    fetch: { try await RadarrApi.shared.releases(movieId: $0) },
                    onMovieReady: { id in
                        await MainActor.run {
                            guard releaseSearchToken == token else { return }
                            registeredMovieID = id
                            if knownID == nil {
                                NotificationCenter.default.post(
                                    name: Notification.Name("orbix.radarrLibraryChanged"), object: nil,
                                    userInfo: ["tmdbId": selectedMovie.tmdbId, "movieId": id, "isExisting": true]
                                )
                            }
                        }
                    },
                    onPhase: { phase in
                        await MainActor.run {
                            guard releaseSearchToken == token else { return }
                            searchPhase = phase
                        }
                    }
                )
                try Task.checkCancellation()
                await MainActor.run {
                    guard releaseSearchToken == token else { return }
                    releaseError = nil
                    releases = result.releases
                        .filter { $0.isTorrent && $0.indexerId != nil }
                        .sorted { ($0.seeders ?? 0) > ($1.seeders ?? 0) }
                    finishWaiting(token: token)
                }
            } catch is CancellationError {
                await MainActor.run {
                    if releaseSearchToken == token { finishWaiting(token: token) }
                }
            } catch {
                await MainActor.run {
                    guard releaseSearchToken == token else { return }
                    finishWaiting(token: token)
                    releaseError = error.localizedDescription
                    AppHaptics.error()
                }
            }
        }
        releaseSearchTimer?.cancel()
        releaseSearchTimer = Task {
            for _ in 1...90 {
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                guard releaseSearchToken == token, isSearchingReleases else { return }
                let elapsed = Int(Date().timeIntervalSince(waitStartedAt))
                elapsedSearchSeconds = min(elapsed, 90)
                if elapsed >= 90 { break }
            }
            guard releaseSearchToken == token else { return }
            stopWaiting(message: "等待已超过 90 秒，已停止转圈。Radarr 仍可能在后台检索，结果返回后会自动显示，无需再次点击搜索。", keepResultUpdates: true)
        }
    }

    private func finishWaiting(token: UUID) {
        guard releaseSearchToken == token else { return }
        releaseSearchTimer?.cancel()
        releaseSearchTimer = nil
        releaseSearchToken = nil
        isSearchingReleases = false
    }

    private func stopWaiting(message: String? = nil, keepResultUpdates: Bool = false) {
        if !keepResultUpdates {
            releaseSearchToken = nil
            releaseSearchTask?.cancel()
            releaseSearchTask = nil
        }
        releaseSearchTimer?.cancel()
        releaseSearchTimer = nil
        isSearchingReleases = false
        if let message { releaseError = message }
    }

    private var removableMovieID: Int? {
        if let registeredMovieID { return registeredMovieID }
        guard let id = movie.libraryId, id > 0 else { return nil }
        return id
    }

    private func removeMovie(deleteFiles: Bool, addImportExclusion: Bool) {
        guard let id = removableMovieID, !isDeletingMovie else { return }
        isDeletingMovie = true
        Task {
            do {
                try await RadarrApi.shared.deleteMovie(id: id, deleteFiles: deleteFiles, addImportExclusion: addImportExclusion)
                await MainActor.run {
                    isDeletingMovie = false
                    AppHaptics.success()
                    NotificationCenter.default.post(
                        name: Notification.Name("orbix.radarrLibraryChanged"), object: nil,
                        userInfo: ["tmdbId": movie.tmdbId, "isExisting": false]
                    )
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isDeletingMovie = false
                    errorMessage = error.localizedDescription
                    showErrorToast = true
                    AppHaptics.error()
                }
            }
        }
    }

    // MARK: - Add to Queue

    private enum AddError: LocalizedError {
        case qbitRejected
        case noUsableLink

        var errorDescription: String? {
            switch self {
            case .qbitRejected: return String(localized: "qBittorrent 拒绝了该资源", comment: "qBittorrent rejected")
            case .noUsableLink: return String(localized: "该资源没有可用的下载链接", comment: "No usable link")
            }
        }
    }

    private func addToQueue(_ release: RadarrRelease) {
        addingGuid = release.guid
        AppHaptics.medium()
        Task {
            do {
                try await performAdd(release)
                await MainActor.run {
                    addingGuid = nil
                    addedGuids.insert(release.guid)
                    AppHaptics.success()
                    showAddedToast = true
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await MainActor.run { showAddedToast = false }
            } catch {
                await MainActor.run {
                    addingGuid = nil
                    errorMessage = error.localizedDescription
                    AppHaptics.error()
                    showErrorToast = true
                }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                await MainActor.run { showErrorToast = false }
            }
        }
    }

    private func performAdd(_ release: RadarrRelease) async throws {
        guard let indexerId = release.indexerId else { throw AddError.noUsableLink }
        try await RadarrApi.shared.grabRelease(guid: release.guid, indexerId: indexerId)
    }
}
