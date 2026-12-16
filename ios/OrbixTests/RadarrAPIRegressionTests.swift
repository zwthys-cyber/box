import XCTest
@testable import Orbix

private final class RadarrStubProtocol: URLProtocol {
    static var reply: (URLRequest) throws -> (Int, String) = { _ in (500, "") }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (code, body) = try Self.reply(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

final class RadarrAPIRegressionTests: XCTestCase {
    private func api() -> RadarrApi {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RadarrStubProtocol.self]
        return RadarrApi(session: URLSession(configuration: config),
                         config: RadarrConfig(host: "example.test", port: 7878, https: false, apiKey: "test-key"))
    }

    func testRemovingMovieKeepsFilesByDefault() async throws {
        var captured: URLRequest?
        RadarrStubProtocol.reply = { request in captured = request; return (204, "") }
        try await api().deleteMovie(id: 42)
        let request = try XCTUnwrap(captured)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.url?.path, "/api/v3/movie/42")
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(query.first { $0.name == "deleteFiles" }?.value, "false")
        XCTAssertEqual(query.first { $0.name == "addImportExclusion" }?.value, "false")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Api-Key"), "test-key")
    }

    func testFileDeletionAndExclusionRequireExplicitFlags() async throws {
        var captured: URLRequest?
        RadarrStubProtocol.reply = { request in captured = request; return (200, "") }
        try await api().deleteMovie(id: 42, deleteFiles: true, addImportExclusion: true)
        let request = try XCTUnwrap(captured)
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(query.first { $0.name == "deleteFiles" }?.value, "true")
        XCTAssertEqual(query.first { $0.name == "addImportExclusion" }?.value, "true")
    }

    func testFailedDeleteIsReported() async {
        RadarrStubProtocol.reply = { _ in (500, "") }
        do {
            try await api().deleteMovie(id: 42)
            XCTFail("Deletion falsely succeeded")
        } catch {}
    }

    func testRegistrationTimeoutRecoversExistingIDWithoutPostingTwice() async throws {
        var postCount = 0
        RadarrStubProtocol.reply = { request in
            switch request.url!.lastPathComponent {
            case "qualityprofile": return (200, #"[{"id":1,"name":"HD"}]"#)
            case "rootfolder": return (200, #"[{"id":1,"path":"/movies"}]"#)
            case "movie":
                if request.httpMethod == "POST" {
                    postCount += 1
                    throw URLError(.timedOut)
                }
                if postCount > 0 {
                    return (200, #"[{"id":42,"title":"Film","year":2023,"tmdbId":7}]"#)
                }
                return (200, "[]")
            default: return (404, "")
            }
        }
        let movie = try JSONDecoder().decode(RadarrMovie.self, from: Data(#"{"title":"Film","year":2023,"tmdbId":7}"#.utf8))
        let id = try await api().ensureInLibrary(movie, qualityProfileId: 1, rootFolderPath: "/movies", monitored: true)
        XCTAssertEqual(id, 42)
        XCTAssertEqual(postCount, 1)
    }
    func testTrendingUsesDiscoveryGETWithoutRegisteringMovies() async throws {
        var captured: URLRequest?
        RadarrStubProtocol.reply = { request in
            captured = request
            return (200, #"[{"title":"Trending","year":2026,"tmdbId":1,"isTrending":true,"isPopular":false}]"#)
        }
        let result = try await api().discover(.trending)
        XCTAssertEqual(result.map(\.tmdbId), [1])
        let request = try XCTUnwrap(captured)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/api/v3/importlist/movie")
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(query.first { $0.name == "includeTrending" }?.value, "true")
        XCTAssertEqual(query.first { $0.name == "includePopular" }?.value, "false")
    }

    func testDiscoveryCacheAndExplicitRefresh() async throws {
        var requests = 0
        RadarrStubProtocol.reply = { _ in
            requests += 1
            return (200, #"[{"title":"Trending","year":2026,"tmdbId":1,"isTrending":true}]"#)
        }
        let service = api()
        _ = try await service.discover(.trending)
        _ = try await service.discover(.trending)
        XCTAssertEqual(requests, 1)
        _ = try await service.discover(.trending, force: true)
        XCTAssertEqual(requests, 2)
        await service.invalidateDiscovery()
        _ = try await service.discover(.trending)
        XCTAssertEqual(requests, 3)
    }

    func testPopularExcludesUnrelatedImportListEntries() async throws {
        RadarrStubProtocol.reply = { _ in
            (200, #"[{"title":"Popular","year":2026,"tmdbId":1,"isPopular":true},{"title":"Import List","year":2026,"tmdbId":2}]"#)
        }
        let result = try await api().discover(.popular)
        XCTAssertEqual(result.map(\.tmdbId), [1])
    }

    func testCombinedFeedRequestsAllThreeSourcesWithoutRegistration() async throws {
        var captured: URLRequest?
        RadarrStubProtocol.reply = { request in
            captured = request
            return (200, #"[{"title":"Recommended","year":2026,"tmdbId":1,"isRecommendation":true}]"#)
        }
        let result = try await api().discover(.all)
        XCTAssertEqual(result.count, 1)
        let request = try XCTUnwrap(captured)
        XCTAssertEqual(request.httpMethod, "GET")
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
        for name in ["includeRecommendations", "includeTrending", "includePopular"] {
            XCTAssertEqual(query.first { $0.name == name }?.value, "true")
        }
    }

    func testConcurrentReleaseSearchesShareOneServerRequest() async throws {
        var requests = 0
        RadarrStubProtocol.reply = { request in
            requests += 1
            XCTAssertEqual(request.timeoutInterval, 180)
            return (200, #"[{"guid":"release","title":"Film","indexerId":1}]"#)
        }
        let service = api()
        async let first = service.releases(movieId: 42)
        async let second = service.releases(movieId: 42)
        let results = try await (first, second)
        XCTAssertEqual(results.0.count, 1)
        XCTAssertEqual(results.1.count, 1)
        XCTAssertEqual(requests, 1)
    }

    func testRecentlyCompletedReleaseSearchIsReused() async throws {
        var requests = 0
        RadarrStubProtocol.reply = { _ in
            requests += 1
            return (200, #"[{"guid":"release","title":"Film","indexerId":1}]"#)
        }
        let service = api()
        _ = try await service.releases(movieId: 42)
        _ = try await service.releases(movieId: 42)
        XCTAssertEqual(requests, 1)
        _ = try await service.releases(movieId: 43)
        XCTAssertEqual(requests, 2)
    }

}
