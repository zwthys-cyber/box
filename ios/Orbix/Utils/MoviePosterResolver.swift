import Foundation

enum MoviePosterResolver {
    static func posterURL(hash: String, name: String, catalog: MoviePosterCatalog) -> URL? {
        if let id = catalog.movieIDsByHash[hash.lowercased()],
           let movie = catalog.movies.first(where: { $0.libraryId == id }) {
            return safeURL(movie.posterURL)
        }
        let release = " " + normalized(name) + " "
        let matches = catalog.movies.filter { movie in
            guard movie.year > 0 else { return false }
            let titles = [movie.title, movie.originalTitle].compactMap { $0 }
                + (movie.alternateTitles ?? []).map(\.title)
            return titles.contains { title in
                let title = normalized(title)
                guard title.count >= 2 else { return false }
                return release.contains(" " + title + " " + String(movie.year) + " ")
            }
        }
        // Ambiguous title/year matches never borrow a potentially wrong poster.
        guard matches.count == 1 else { return nil }
        return safeURL(matches[0].posterURL)
    }

    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func safeURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }
}
