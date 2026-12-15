import Foundation
import Combine

@MainActor
final class MoviePosterStore: ObservableObject {
    static let shared = MoviePosterStore()
    @Published private(set) var posterURLs: [String: URL] = [:]
    private var catalog = MoviePosterCatalog(movies: [], movieIDsByHash: [:])
    private var lastAttempt = Date.distantPast
    private var config: RadarrConfig?
    private var isRefreshing = false
    private var latestTorrents: [TorrentInfo] = []

    func invalidate() {
        lastAttempt = .distantPast
        catalog = MoviePosterCatalog(movies: [], movieIDsByHash: [:])
        posterURLs = [:]
    }

    func refresh(for torrents: [TorrentInfo]) async {
        latestTorrents = torrents
        let current = RadarrConfig.load()
        guard current.isConfigured else {
            config = nil
            invalidate()
            return
        }
        if config != current {
            config = current
            invalidate()
        }
        guard !isRefreshing else { return }
        if Date().timeIntervalSince(lastAttempt) < 60 {
            resolve()
            return
        }
        isRefreshing = true
        lastAttempt = Date()
        defer { isRefreshing = false }
        do {
            let updated = try await RadarrApi.shared.posterCatalog()
            guard config == current, RadarrConfig.load() == current else { return }
            catalog = updated
            resolve()
        } catch {
            // Poster failures never stop task refreshes or trigger per-row requests.
            if config == current { resolve() }
        }
    }

    private func resolve() {
        var result: [String: URL] = [:]
        for torrent in latestTorrents {
            if let url = MoviePosterResolver.posterURL(hash: torrent.hash, name: torrent.name, catalog: catalog) {
                result[torrent.hash] = url
            }
        }
        if result != posterURLs { posterURLs = result }
    }
}
