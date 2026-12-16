import Foundation

enum MovieDiscoveryCategory: String, CaseIterable, Identifiable, Hashable {
    case trending, popular
    var id: String { rawValue }
    var title: String { self == .trending ? "近期热门" : "热门榜单" }
}

enum MovieDiscoveryFilter {
    static func select(_ movies: [RadarrMovie], category: MovieDiscoveryCategory) -> [RadarrMovie] {
        var seen: Set<Int> = []
        return movies.filter { movie in
            guard movie.tmdbId > 0, movie.isExcluded != true else { return false }
            let belongs = category == .trending ? movie.isTrending == true : movie.isPopular == true
            return belongs && seen.insert(movie.tmdbId).inserted
        }
    }
}
