import XCTest
@testable import Orbix

final class MoviePosterResolverTests: XCTestCase {
    private func movie(id: Int, title: String, year: Int = 2026,
                       original: String? = nil, aliases: [String] = []) throws -> RadarrMovie {
        var json: [String: Any] = ["id": id, "tmdbId": id, "title": title, "year": year,
                                   "remotePoster": "https://example.test/poster/\(id).jpg",
                                   "alternateTitles": aliases.map { ["title": $0] }]
        if let original { json["originalTitle"] = original }
        return try JSONDecoder().decode(RadarrMovie.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testDownloadHashTakesPriorityOverReleaseTitle() throws {
        let first = try movie(id: 1, title: "Resident Evil")
        let second = try movie(id: 2, title: "Other")
        let catalog = MoviePosterCatalog(movies: [first, second], movieIDsByHash: ["abc": 1])
        let url = MoviePosterResolver.posterURL(hash: "ABC", name: "Other.2026", catalog: catalog)
        XCTAssertEqual(url?.lastPathComponent, "1.jpg")
    }

    func testReleasePunctuationAndYearMatch() throws {
        let movie = try movie(id: 1, title: "Resident Evil")
        let catalog = MoviePosterCatalog(movies: [movie], movieIDsByHash: [:])
        XCTAssertNotNil(MoviePosterResolver.posterURL(hash: "a", name: "Resident.Evil.2026.2160p.WEB-DL", catalog: catalog))
    }

    func testOriginalAndAlternateTitlesMatchExistingTasks() throws {
        let movie = try movie(id: 2, title: "Proxies", original: "En nombre de otro", aliases: ["Another Name"])
        let catalog = MoviePosterCatalog(movies: [movie], movieIDsByHash: [:])
        XCTAssertNotNil(MoviePosterResolver.posterURL(hash: "a", name: "En nombre de otro (2026) [Bluray 1080p]", catalog: catalog))
        XCTAssertNotNil(MoviePosterResolver.posterURL(hash: "b", name: "Another.Name.2026.1080p", catalog: catalog))
    }

    func testWrongYearIsNotMatched() throws {
        let catalog = MoviePosterCatalog(movies: [try movie(id: 1, title: "Resident Evil")], movieIDsByHash: [:])
        XCTAssertNil(MoviePosterResolver.posterURL(hash: "a", name: "Resident.Evil.2002.1080p", catalog: catalog))
    }

    func testAmbiguousMatchesHaveNoPoster() throws {
        let movies = [try movie(id: 1, title: "Film"), try movie(id: 2, title: "Film")]
        let catalog = MoviePosterCatalog(movies: movies, movieIDsByHash: [:])
        XCTAssertNil(MoviePosterResolver.posterURL(hash: "a", name: "Film.2026.1080p", catalog: catalog))
    }

    func testNonMovieTaskDoesNotGetAnUnrelatedPoster() throws {
        let catalog = MoviePosterCatalog(movies: [try movie(id: 1, title: "Film")], movieIDsByHash: [:])
        XCTAssertNil(MoviePosterResolver.posterURL(hash: "a", name: "Ubuntu.2026.iso", catalog: catalog))
    }
}
