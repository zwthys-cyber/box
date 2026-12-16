import XCTest
@testable import Orbix

@MainActor
final class MovieReleaseSearchTests: XCTestCase {
    private func release() throws -> RadarrRelease {
        try JSONDecoder().decode(RadarrRelease.self, from: Data(#"{"guid":"one","title":"Film 2023 1080p","indexerId":1}"#.utf8))
    }

    func testFirstTapRegistersThenSearchesWithoutAnotherUserAction() async throws {
        var events: [String] = []
        let item = try release()
        let result = try await MovieReleaseSearch.run(
            register: { events.append("register"); return 42 },
            fetch: { id in events.append("search-\(id)"); return [item] },
            onPhase: { events.append($0 == .registering ? "phase-register" : "phase-search") }
        )
        XCTAssertEqual(result.releases.count, 1)
        XCTAssertEqual(events, ["phase-register", "register", "phase-search", "search-42"])
    }

    func testEmptyResultsDoNotAutomaticallyHammerIndexers() async throws {
        var registrations = 0
        var searches = 0
        let result = try await MovieReleaseSearch.run(
            register: { registrations += 1; return 42 },
            fetch: { _ in searches += 1; return [] }
        )
        XCTAssertEqual(registrations, 1)
        XCTAssertEqual(searches, 1)
        XCTAssertTrue(result.releases.isEmpty)
    }

    func testRegistrationIDIsReportedBeforeResourceSearch() async throws {
        var readyID: Int?
        let item = try release()
        _ = try await MovieReleaseSearch.run(
            register: { 42 },
            fetch: { id in XCTAssertEqual(readyID, id); return [item] },
            onMovieReady: { readyID = $0 }
        )
        XCTAssertEqual(readyID, 42)
    }

    func testTimeoutDoesNotAutomaticallyStartAnotherExpensiveSearch() async {
        var searches = 0
        do {
            _ = try await MovieReleaseSearch.run(register: { 42 }, fetch: { _ in
                searches += 1
                throw URLError(.timedOut)
            })
            XCTFail("Timeout was hidden")
        } catch { XCTAssertEqual(searches, 1) }
    }

    func testAuthenticationFailureIsNotRetried() async {
        var searches = 0
        do {
            _ = try await MovieReleaseSearch.run(register: { 42 }, fetch: { _ in
                searches += 1
                throw RadarrApi.RadarrError.unauthorized
            })
            XCTFail("Authentication error was hidden")
        } catch { XCTAssertEqual(searches, 1) }
    }

    func testRegistrationFailureDoesNotStartResourceSearch() async {
        var searches = 0
        do {
            _ = try await MovieReleaseSearch.run(register: { throw URLError(.timedOut) }, fetch: { _ in
                searches += 1
                return []
            })
            XCTFail("Registration error was hidden")
        } catch { XCTAssertEqual(searches, 0) }
    }
}
