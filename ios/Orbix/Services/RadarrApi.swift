import Foundation

actor RadarrApi {
    static let shared = RadarrApi()
    private let session: URLSession
    private let configuredOverride: RadarrConfig?
    private var releaseConfig: RadarrConfig?
    private var releaseCache: [Int: (Date, [RadarrRelease])] = [:]
    private var releaseTasks: [Int: (UUID, Task<[RadarrRelease], Error>)] = [:]
    private var discoveryConfig: RadarrConfig?
    private var discoveryCache: [MovieDiscoveryCategory: (Date, [RadarrMovie])] = [:]

    init(session: URLSession? = nil, config: RadarrConfig? = nil) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 180
        self.session = session ?? URLSession(configuration: cfg)
        self.configuredOverride = config
    }

    enum RadarrError: LocalizedError {
        case notConfigured
        case unauthorized
        case noDefaults
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .notConfigured: return String(localized: "未配置 Radarr 服务器", comment: "Radarr not configured")
            case .unauthorized: return String(localized: "API Key 无效", comment: "Invalid API key")
            case .noDefaults: return String(localized: "请先选择有效的质量配置和电影目录", comment: "Missing quality profile or root folder")
            case .http(let code): return "HTTP \(code)"
            }
        }
    }

    private func request(
        _ path: String,
        query: [URLQueryItem] = [],
        method: String = "GET",
        body: Data? = nil,
        timeout: TimeInterval = 15,
        config overrideConfig: RadarrConfig? = nil
    ) async throws -> Data {
        let config = overrideConfig ?? configuredOverride ?? RadarrConfig.load()
        guard config.isConfigured else { throw RadarrError.notConfigured }

        var comps = URLComponents(string: "\(config.baseURL)/api/v3/\(path)")
        if !query.isEmpty { comps?.queryItems = query }
        guard let url = comps?.url else { throw URLError(.badURL) }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue(config.apiKey, forHTTPHeaderField: "X-Api-Key")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200...299: return data
        case 401, 403: throw RadarrError.unauthorized
        default: throw RadarrError.http(http.statusCode)
        }
    }

    // MARK: - API

    /// 连接测试，成功返回 Radarr 版本号。传入 config 时用给定配置测试（不要求已保存）
    func systemStatus(config: RadarrConfig? = nil) async throws -> String {
        let data = try await request("system/status", config: config)
        let status = try JSONDecoder().decode(RadarrSystemStatus.self, from: data)
        return status.version ?? "?"
    }

    /// 按片名搜索电影（TMDB 元数据 + 是否已在片库）
    func lookup(_ term: String) async throws -> [RadarrMovie] {
        let data = try await request("movie/lookup", query: [URLQueryItem(name: "term", value: term)], timeout: 60)
        return try JSONDecoder().decode([RadarrMovie].self, from: data)
    }

    /// Radarr supplies TMDB-backed discovery; this GET never registers or downloads movies.
    func discover(_ category: MovieDiscoveryCategory, force: Bool = false) async throws -> [RadarrMovie] {
        let config = configuredOverride ?? RadarrConfig.load()
        guard config.isConfigured else { throw RadarrError.notConfigured }
        if discoveryConfig != config {
            discoveryCache.removeAll()
            discoveryConfig = config
        }
        if !force, let (date, movies) = discoveryCache[category], Date().timeIntervalSince(date) < 900 {
            return movies
        }
        let data = try await request("importlist/movie", query: [
            URLQueryItem(name: "includeRecommendations", value: (category == .all || category == .recommended) ? "true" : "false"),
            URLQueryItem(name: "includeTrending", value: (category == .all || category == .trending) ? "true" : "false"),
            URLQueryItem(name: "includePopular", value: (category == .all || category == .popular) ? "true" : "false")
        ], timeout: 90, config: config)
        let decoded = try JSONDecoder().decode([RadarrMovie].self, from: data)
        try Task.checkCancellation()
        let movies = MovieDiscoveryFilter.select(decoded, category: category)
        if discoveryConfig == config { discoveryCache[category] = (Date(), movies) }
        return movies
    }

    func invalidateDiscovery() { discoveryCache.removeAll() }

    func posterCatalog() async throws -> MoviePosterCatalog {
        async let libraryData = request("movie", timeout: 60)
        async let queueData = try? request("queue", query: [
            URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "pageSize", value: "1000")
        ], timeout: 30)
        async let historyData = try? request("history", query: [
            URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "pageSize", value: "100"),
            URLQueryItem(name: "sortKey", value: "date"), URLQueryItem(name: "sortDirection", value: "descending")
        ], timeout: 30)
        let data = try await libraryData
        let movies = try JSONDecoder().decode([RadarrMovie].self, from: data)
        var ids: [String: Int] = [:]
        // Prefer current queue associations over old history records.
        for data in [await historyData, await queueData] {
            guard let data, let page = try? JSONDecoder().decode(RadarrDownloadPage.self, from: data) else { continue }
            for record in page.records.reversed() {
                if let hash = record.downloadId, let movieID = record.movieId {
                    ids[hash.lowercased()] = movieID
                }
            }
        }
        return MoviePosterCatalog(movies: movies, movieIDsByHash: ids)
    }

    func qualityProfiles() async throws -> [RadarrQualityProfile] {
        let data = try await request("qualityprofile")
        return try JSONDecoder().decode([RadarrQualityProfile].self, from: data)
    }

    func rootFolders() async throws -> [RadarrRootFolder] {
        let data = try await request("rootfolder")
        return try JSONDecoder().decode([RadarrRootFolder].self, from: data)
    }

    /// 确保电影在片库中；新增时使用用户选择的目录、质量和监控设置。
    /// 登记是调用资源搜索接口的前提，不会触发 Radarr 自己下载。
    func ensureInLibrary(_ movie: RadarrMovie, qualityProfileId: Int, rootFolderPath: String, monitored: Bool) async throws -> Int {
        if let id = movie.libraryId, id > 0 { return id }

        // 可能之前已登记过，先按 tmdbId 查
        if let id = try await existingMovieID(tmdbId: movie.tmdbId) { return id }

        async let profiles = qualityProfiles()
        async let folders = rootFolders()
        guard let profile = try await profiles.first(where: { $0.id == qualityProfileId }),
              let folder = try await folders.first(where: { $0.path == rootFolderPath }) else {
            throw RadarrError.noDefaults
        }
        UserDefaults.standard.set(profile.id, forKey: "radarr_quality_profile")
        UserDefaults.standard.set(folder.path, forKey: "radarr_root_folder")
        let payload: [String: Any] = [
            "title": movie.title,
            "tmdbId": movie.tmdbId,
            "year": movie.year,
            "qualityProfileId": profile.id,
            "rootFolderPath": folder.path,
            "monitored": monitored,
            "addOptions": ["searchForMovie": false]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        do {
            let data = try await request("movie", method: "POST", body: body, timeout: 90)
            struct Added: Codable { let id: Int }
            return try JSONDecoder().decode(Added.self, from: data).id
        } catch let error as URLError where [.timedOut, .networkConnectionLost].contains(error.code) {
            // A timed-out POST may already have registered the movie. Recover its ID;
            // never repeat a non-idempotent add or require a second user tap.
            for _ in 0..<3 {
                try Task.checkCancellation()
                try await Task.sleep(nanoseconds: 1_000_000_000)
                if let id = try? await existingMovieID(tmdbId: movie.tmdbId) { return id }
            }
            throw error
        }
    }

    func existingMovieID(tmdbId: Int) async throws -> Int? {
        let data = try await request("movie", query: [URLQueryItem(name: "tmdbId", value: String(tmdbId))], timeout: 60)
        let existing = try JSONDecoder().decode([RadarrMovie].self, from: data)
        guard let id = existing.first?.libraryId, id > 0 else { return nil }
        return id
    }

    /// The default removes only the record. File deletion is always an explicit opt-in.
    func deleteMovie(id: Int, deleteFiles: Bool = false, addImportExclusion: Bool = false) async throws {
        guard id > 0 else { throw URLError(.badURL) }
        _ = try await request("movie/\(id)", query: [
            URLQueryItem(name: "deleteFiles", value: deleteFiles ? "true" : "false"),
            URLQueryItem(name: "addImportExclusion", value: addImportExclusion ? "true" : "false")
        ], method: "DELETE", timeout: 60)
        await MainActor.run { StorageRefreshCoordinator.shared.schedule(deleteFiles: deleteFiles) }
    }

    /// 通过 Radarr 的索引器交互式搜索电影的下载资源（可能需要几十秒）
    func releases(movieId: Int) async throws -> [RadarrRelease] {
        try Task.checkCancellation()
        let config = configuredOverride ?? RadarrConfig.load()
        if releaseConfig != config {
            for (_, task) in releaseTasks.values { task.cancel() }
            releaseTasks.removeAll()
            releaseCache.removeAll()
            releaseConfig = config
        }
        if let (date, releases) = releaseCache[movieId], Date().timeIntervalSince(date) < 30 {
            return releases
        }
        if let (_, task) = releaseTasks[movieId] {
            return try await task.value
        }
        let token = UUID()
        // This shared task outlives an individual view's wait. Reopening the same
        // movie joins it instead of starting another expensive indexer search.
        let task = Task { [self] in
            let data = try await request(
                "release", query: [URLQueryItem(name: "movieId", value: String(movieId))],
                timeout: 180, config: config
            )
            return try JSONDecoder().decode([RadarrRelease].self, from: data)
        }
        releaseTasks[movieId] = (token, task)
        do {
            let found = try await task.value
            if releaseTasks[movieId]?.0 == token {
                releaseCache[movieId] = (Date(), found)
                releaseTasks.removeValue(forKey: movieId)
            }
            return found
        } catch {
            if releaseTasks[movieId]?.0 == token { releaseTasks.removeValue(forKey: movieId) }
            throw error
        }
    }

    /// 由 Radarr 抓取资源，保留下载分类、历史记录和下载完成后的自动导入。
    func grabRelease(guid: String, indexerId: Int) async throws {
        let payload: [String: Any] = ["guid": guid, "indexerId": indexerId]
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await request("release", method: "POST", body: body, timeout: 60)
    }
}
