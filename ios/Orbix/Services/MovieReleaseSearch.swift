import Foundation

/// A single action registers the movie and starts one indexer search.
/// Retrying slow searches automatically can amplify indexer failures and rate limits.
@MainActor
enum MovieReleaseSearch {
    enum Phase: Equatable {
        case registering, searching
        var title: String {
            switch self {
            case .registering: return "正在登记电影到 Radarr…"
            case .searching: return "正在搜索下载资源…"
            }
        }
    }

    struct Result {
        let movieID: Int
        let releases: [RadarrRelease]
    }

    static func run(
        register: @MainActor () async throws -> Int,
        fetch: @MainActor (Int) async throws -> [RadarrRelease],
        onMovieReady: @MainActor (Int) async -> Void = { _ in },
        onPhase: @MainActor (Phase) async -> Void = { _ in }
    ) async throws -> Result {
        await onPhase(.registering)
        let movieID = try await register()
        try Task.checkCancellation()
        await onMovieReady(movieID)
        await onPhase(.searching)
        let releases = try await fetch(movieID)
        try Task.checkCancellation()
        return Result(movieID: movieID, releases: releases)
    }
}
