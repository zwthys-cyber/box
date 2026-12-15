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
                    Section("添加电影设置") {
                        Picker("质量配置", selection: $selectedQuality) {
                            Text("请选择").tag(0)
                            ForEach(qualityProfiles) { Text($0.name).tag($0.id) }
                        }
                        Picker("电影目录", selection: $selectedFolder) {
                            Text("请选择").tag("")
                            ForEach(rootFolders) { Text($0.path).tag($0.path) }
                        }
                        Toggle("监控后续画质升级", isOn: $monitorMovie)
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
            }
            .listStyle(.insetGrouped)
            .navigationTitle(movie.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(OrbixStrings.btnClose) { dismiss() }
                }
            }
        }
        .task { await loadDefaults() }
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
                        Label("\(runtime) min", systemImage: "clock")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.tertiary)

                if let genres = movie.genres, !genres.isEmpty {
                    Text(genres.joined(separator: " · "))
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
                        Text(String(localized: "各索引器均无该电影的资源", comment: "No releases description"))
                    }
                } else {
                    ForEach(releases) { release in
                        releaseRow(release)
                    }
                }
            } else {
                Button {
                    searchReleases()
                } label: {
                    HStack {
                        Label(String(localized: "搜索下载资源", comment: "Search releases"), systemImage: "magnifyingglass")
                            .fontWeight(.semibold)
                        Spacer()
                        if isSearchingReleases {
                            ProgressView()
                        }
                    }
                }
                .disabled(isSearchingReleases)

                if let releaseError {
                    Label(releaseError, systemImage: "xmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        } header: {
            if let releases, !releases.isEmpty {
                Text(String(format: OrbixStrings.miscCountResults, releases.count))
            }
        } footer: {
            if releases == nil {
                Text(isSearchingReleases
                     ? String(localized: "正在通过 Radarr 的索引器搜索，可能需要几十秒…", comment: "Searching releases hint")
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
        do {
            async let profiles = RadarrApi.shared.qualityProfiles()
            async let folders = RadarrApi.shared.rootFolders()
            let (p, f) = try await (profiles, folders)
            qualityProfiles = p
            rootFolders = f
            let defaults = UserDefaults.standard
            let savedID = defaults.integer(forKey: "radarr_quality_profile")
            let savedFolder = defaults.string(forKey: "radarr_root_folder") ?? ""
            selectedQuality = p.contains { $0.id == savedID } ? savedID : (p.count == 1 ? p[0].id : 0)
            selectedFolder = f.contains { $0.path == savedFolder } ? savedFolder : (f.count == 1 ? f[0].path : "")
        } catch { releaseError = error.localizedDescription }
    }

    // MARK: - Search Releases

    private func searchReleases() {
        isSearchingReleases = true
        releaseError = nil
        AppHaptics.light()
        Task {
            do {
                let movieId = try await RadarrApi.shared.ensureInLibrary(movie, qualityProfileId: selectedQuality,
                                                                         rootFolderPath: selectedFolder, monitored: monitorMovie)
                let found = try await RadarrApi.shared.releases(movieId: movieId)
                await MainActor.run {
                    releases = found
                        .filter { $0.isTorrent && $0.indexerId != nil }
                        .sorted { ($0.seeders ?? 0) > ($1.seeders ?? 0) }
                    isSearchingReleases = false
                }
            } catch {
                await MainActor.run {
                    isSearchingReleases = false
                    releaseError = error.localizedDescription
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
