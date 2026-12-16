import Foundation

enum MovieDiscoveryCategory: String, CaseIterable, Identifiable, Hashable {
    case all, trending, popular, recommended
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "综合推荐"
        case .trending: return "近期热门"
        case .popular: return "热门榜"
        case .recommended: return "猜你喜欢"
        }
    }
}

enum MovieDiscoveryFilter {
    static func select(_ movies: [RadarrMovie], category: MovieDiscoveryCategory) -> [RadarrMovie] {
        var seen: Set<Int> = []
        let selected = movies.filter { movie in
            guard movie.tmdbId > 0, movie.isExcluded != true else { return false }
            let belongs: Bool
            switch category {
            case .all: belongs = movie.isTrending == true || movie.isPopular == true || movie.isRecommendation == true
            case .trending: belongs = movie.isTrending == true
            case .popular: belongs = movie.isPopular == true
            case .recommended: belongs = movie.isRecommendation == true
            }
            return belongs && seen.insert(movie.tmdbId).inserted
        }
        guard category == .all else { return selected }
        // Keep each feed's ranking while placing recent trends before broader recommendations.
        return selected.filter { $0.isTrending == true }
            + selected.filter { $0.isTrending != true && $0.isPopular == true }
            + selected.filter { $0.isTrending != true && $0.isPopular != true }
    }
}
