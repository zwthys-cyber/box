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
            onPhase: { phase in events.append(phase == .registering ? "phase-register" : "phase-search") }
        )
        XCTAssertEqual(result.movieID, 42)
        XCTAssertEqual(result.releases.count, 1)
        XCTAssertEqual(events, ["phase-register", "register", "phase-search", "search-42"])
    }

    func testFirstEmptyResponseAutomaticallyRetriesWithoutRegisteringTwice() async throws {
        var registrations = 0
        var searches = 0
        let item = try release()
        let result = try await MovieReleaseSearch.run(
            register: { registrations += 1; return 42 },
            fetch: { _ in searches += 1; return searches == 1 ? [] : [item] },
            retryDelay: 0
        )
        XCTAssertEqual(registrations, 1)
        XCTAssertEqual(searches, 2)
        XCTAssertEqual(result.releases.count, 1)
    }

    func testGenuineEmptyResponseStopsAfterOneRetry() async throws {
        var searches = 0
        let result = try await MovieReleaseSearch.run(
            register: { 42 }, fetch: { _ in searches += 1; return [] }, retryDelay: 0
        )
        XCTAssertTrue(result.releases.isEmpty)
        XCTAssertEqual(searches, 2)
    }

    func testTransientFailureRecoversWithinSameAction() async throws {
        var searches = 0
        let item = try release()
        let result = try await MovieReleaseSearch.run(
            register: { 42 },
            fetch: { _ in
                searches += 1
                if searches == 1 { throw URLError(.timedOut) }
                return [item]
            }, retryDelay: 0
        )
        XCTAssertEqual(result.releases.count, 1)
        XCTAssertEqual(searches, 2)
    }

    func testAuthenticationFailureIsNotRetried() async {
        var searches = 0
        do {
            _ = try await MovieReleaseSearch.run(
                register: { 42 },
                fetch: { _ in searches += 1; throw RadarrApi.RadarrError.unauthorized },
                retryDelay: 0
            )
            XCTFail("Authentication error was hidden")
        } catch { XCTAssertEqual(searches, 1) }
    }

    func testRegistrationFailureDoesNotStartResourceSearch() async {
        var searches = 0
        do {
            _ = try await MovieReleaseSearch.run(
                register: { throw URLError(.timedOut) },
                fetch: { _ in searches += 1; return [] }, retryDelay: 0
            )
            XCTFail("Registration error was hidden")
        } catch { XCTAssertEqual(searches, 0) }
    }
}
