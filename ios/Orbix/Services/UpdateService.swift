import Foundation

actor UpdateService {
    static let shared = UpdateService()
    private init() {}

    private let session = URLSession(configuration: .ephemeral)
    private let repo = "zwthys-cyber/box"

    /// - Parameter force: 用户手动触发时传 true，跳过 30 分钟缓存直接请求
    func check(force: Bool = false) async -> UpdateCheck {
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"

        if !force,
           let lastCheck = PersistenceService.shared.lastUpdateCheckTime,
           Date().timeIntervalSince(lastCheck) < UpdateConstants.checkCacheInterval,
           let data = UserDefaults.standard.data(forKey: "cached_release_zwthys_box"),
           let release = try? JSONDecoder().decode(AppRelease.self, from: data) {
            let newer = release.version.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                .compare(currentVersion, options: .numeric) == .orderedDescending
            return newer ? .available(currentVersion, release: release) : .upToDate(currentVersion)
        }

        do {
            guard let release = try await fetchLatest() else {
                UserDefaults.standard.removeObject(forKey: "cached_release_zwthys_box")
                PersistenceService.shared.lastUpdateCheckTime = Date()
                return .upToDate(currentVersion)
            }

            PersistenceService.shared.lastUpdateCheckTime = Date()
            PersistenceService.shared.cachedUpdateTag = release.tag

            let tagVersion = release.version.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let hasNew = tagVersion.compare(currentVersion, options: .numeric) == .orderedDescending
            return hasNew
                ? .available(currentVersion, release: release)
                : .upToDate(currentVersion)
        } catch {
            return .failed(currentVersion, error: error.localizedDescription)
        }
    }

    private func fetchLatest() async throws -> AppRelease? {
        let urlStr = "https://api.github.com/repos/\(repo)/releases/latest"
        guard let url = URL(string: urlStr) else { return nil }

        var req = URLRequest(url: url)
        req.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: req)

        guard let httpResp = response as? HTTPURLResponse else { return nil }
        if httpResp.statusCode == 404 { return nil }
        guard httpResp.statusCode == 200 else {
            throw UpdateError.fetchFailed("HTTP \(httpResp.statusCode)")
        }

        let release = try JSONDecoder().decode(AppRelease.self, from: data)
        UserDefaults.standard.set(data, forKey: "cached_release_zwthys_box")
        return release
    }

    func downloadIpa(_ release: AppRelease, progressHandler: ((Double) -> Void)? = nil) async throws -> URL {
        guard let ipaUrlStr = release.ipaUrl, let ipaUrl = URL(string: ipaUrlStr) else {
            throw UpdateError.noIpaUrl
        }

        let tempDir = FileManager.default.temporaryDirectory
        let destUrl = tempDir.appendingPathComponent("Orbix-\(release.version).ipa")

        progressHandler?(0)
        // URLSession writes to a temporary file; no per-byte main-thread tasks or whole-IPA buffer.
        let delegate = UpdateDownloadProgress(onProgress: progressHandler)
        let (temporaryURL, response) = try await session.download(for: URLRequest(url: ipaUrl), delegate: delegate)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw UpdateError.downloadFailed
        }
        let size = (try FileManager.default.attributesOfItem(atPath: temporaryURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        if let expected = release.ipaSize, expected > 0, size != expected { throw UpdateError.downloadFailed }
        if FileManager.default.fileExists(atPath: destUrl.path) { try FileManager.default.removeItem(at: destUrl) }
        try FileManager.default.moveItem(at: temporaryURL, to: destUrl)
        progressHandler?(1)
        return destUrl
    }
}

enum UpdateError: LocalizedError {
    case noIpaUrl
    case downloadFailed
    case fetchFailed(String)

    var errorDescription: String? {
        switch self {
        case .noIpaUrl: return "No .ipa URL found in release"
        case .downloadFailed: return "Download failed"
        case .fetchFailed(let msg): return msg
        }
    }
}
