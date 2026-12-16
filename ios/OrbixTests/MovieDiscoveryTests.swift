import XCTest
@testable import Orbix

final class MovieDiscoveryTests: XCTestCase {
    private func movies() throws -> [RadarrMovie] {
        let json = #"""
        [
          {"title":"Trend","year":2026,"tmdbId":1,"isTrending":true,"remotePoster":"https://example.test/one.jpg","ratings":{"tmdb":{"value":7.5}}},
          {"title":"Popular","year":2026,"tmdbId":2,"isPopular":true},
          {"title":"Both","year":2025,"tmdbId":3,"isTrending":true,"isPopular":true,"isExisting":true},
          {"title":"Excluded","year":2026,"tmdbId":4,"isTrending":true,"isPopular":true,"isExcluded":true},
          {"title":"Unrelated list movie","year":2026,"tmdbId":5},
          {"title":"Duplicate trend","year":2026,"tmdbId":1,"isTrending":true}
        ]
        """#
        return try JSONDecoder().decode([RadarrMovie].self, from: Data(json.utf8))
    }

    func testTrendingFiltersUnrelatedListsAndExclusionsAndDuplicates() throws {
        XCTAssertEqual(MovieDiscoveryFilter.select(try movies(), category: .trending).map(\.tmdbId), [1, 3])
    }

    func testPopularKeepsProviderOrder() throws {
        XCTAssertEqual(MovieDiscoveryFilter.select(try movies(), category: .popular).map(\.tmdbId), [2, 3])
    }

    func testDiscoveryPreservesPostersAndRatingsAndExistingState() throws {
        let movies = try movies()
        XCTAssertEqual(movies[0].posterURL, "https://example.test/one.jpg")
        XCTAssertEqual(movies[0].ratingValue, 7.5)
        XCTAssertTrue(movies[2].isInLibrary)
    }

    func testMovieEqualityIncludesLibraryStateForBadgeUpdates() throws {
        let original = try movies()[0]
        var changed = original
        changed.isExisting = true
        changed.libraryId = 42
        XCTAssertNotEqual(original, changed)
    }
    func testCombinedFeedCanDisplayMoreThanTwentyUniqueMovies() throws {
        let trending: [[String: Any]] = (1...20).map {
            ["title": "Trend \($0)", "year": 2026, "tmdbId": $0, "isTrending": true]
        }
        let popular: [[String: Any]] = (11...40).map {
            ["title": "Popular \($0)", "year": 2026, "tmdbId": $0, "isPopular": true]
        }
        let recommended: [[String: Any]] = (41...65).map {
            ["title": "Recommended \($0)", "year": 2025, "tmdbId": $0, "isRecommendation": true]
        }
        let data = try JSONSerialization.data(withJSONObject: trending + popular + recommended)
        let decoded = try JSONDecoder().decode([RadarrMovie].self, from: data)
        let all = MovieDiscoveryFilter.select(decoded, category: .all)
        XCTAssertEqual(all.count, 65)
        XCTAssertEqual(Array(all.prefix(20)).map(\.tmdbId), Array(1...20))
    }

    func testRecommendationsExcludeUnrelatedListItems() throws {
        let json = #"[{"title":"Recommended","year":2026,"tmdbId":1,"isRecommendation":true},{"title":"List","year":2026,"tmdbId":2}]"#
        let decoded = try JSONDecoder().decode([RadarrMovie].self, from: Data(json.utf8))
        XCTAssertEqual(MovieDiscoveryFilter.select(decoded, category: .recommended).map(\.tmdbId), [1])
    }

}
