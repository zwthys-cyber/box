import Foundation

/// One user action: register the movie, then search resources. Registration is never
/// repeated just because the first indexer response is empty or temporarily fails.
@MainActor
enum MovieReleaseSearch {
    enum Phase: Equatable {
        case registering, searching, retrying
        var title: String {
            switch self {
            case .registering: return "正在登记电影到 Radarr…"
            case .searching: return "正在搜索下载资源…"
            case .retrying: return "首次未取得资源，正在自动重试…"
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
        retryDelay: UInt64 = 1_500_000_000,
        onMovieReady: @MainActor (Int) async -> Void = { _ in },
        onPhase: @MainActor (Phase) async -> Void = { _ in }
    ) async throws -> Result {
        await onPhase(.registering)
        let movieID = try await register()
        try Task.checkCancellation()
        await onMovieReady(movieID)
        await onPhase(.searching)
        for attempt in 0..<2 {
            do {
                let releases = try await fetch(movieID)
                try Task.checkCancellation()
                if !releases.isEmpty || attempt == 1 {
                    return Result(movieID: movieID, releases: releases)
                }
            } catch {
                try Task.checkCancellation()
                guard attempt == 0, isTransient(error) else { throw error }
            }
            await onPhase(.retrying)
            try await Task.sleep(nanoseconds: retryDelay)
            try Task.checkCancellation()
        }
        return Result(movieID: movieID, releases: [])
    }

    static func isTransient(_ error: Error) -> Bool {
        if let error = error as? URLError {
            return [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(error.code)
        }
        if let error = error as? RadarrApi.RadarrError, case .http(let code) = error {
            return [500, 502, 503, 504].contains(code)
        }
        return false
    }
}
