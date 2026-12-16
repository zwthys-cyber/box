import Foundation

enum MovieGenre: String, CaseIterable, Identifiable, Hashable {
    case all, action, adventure, animation, comedy, crime, documentary, drama
    case family, fantasy, history, horror, music, mystery, romance, scienceFiction
    case tvMovie, thriller, war, western
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部类型"
        case .action: return "动作"
        case .adventure: return "冒险"
        case .animation: return "动画"
        case .comedy: return "喜剧"
        case .crime: return "犯罪"
        case .documentary: return "纪录片"
        case .drama: return "剧情"
        case .family: return "家庭"
        case .fantasy: return "奇幻"
        case .history: return "历史"
        case .horror: return "恐怖"
        case .music: return "音乐"
        case .mystery: return "悬疑"
        case .romance: return "爱情"
        case .scienceFiction: return "科幻"
        case .tvMovie: return "电视电影"
        case .thriller: return "惊悚"
        case .war: return "战争"
        case .western: return "西部"
        }
    }

    private var aliases: [String] {
        switch self {
        case .all: return []
        case .action: return ["Action", "动作", "动作片"]
        case .adventure: return ["Adventure", "冒险", "冒险片"]
        case .animation: return ["Animation", "动画", "动画片", "动漫"]
        case .comedy: return ["Comedy", "喜剧", "喜剧片"]
        case .crime: return ["Crime", "犯罪", "犯罪片"]
        case .documentary: return ["Documentary", "纪录", "纪录片", "记录片"]
        case .drama: return ["Drama", "剧情", "剧情片"]
        case .family: return ["Family", "家庭", "家庭片"]
        case .fantasy: return ["Fantasy", "奇幻", "奇幻片"]
        case .history: return ["History", "历史", "历史片"]
        case .horror: return ["Horror", "恐怖", "恐怖片"]
        case .music: return ["Music", "音乐", "音乐片"]
        case .mystery: return ["Mystery", "悬疑", "悬疑片"]
        case .romance: return ["Romance", "爱情", "爱情片"]
        case .scienceFiction: return ["Science Fiction", "Sci-Fi", "Science-Fiction", "科幻", "科幻片"]
        case .tvMovie: return ["TV Movie", "电视电影"]
        case .thriller: return ["Thriller", "惊悚", "惊悚片"]
        case .war: return ["War", "战争", "战争片"]
        case .western: return ["Western", "西部", "西部片"]
        }
    }

    func matches(_ movie: RadarrMovie) -> Bool {
        guard self != .all else { return true }
        let accepted = Set(aliases.map(Self.normalized))
        return (movie.genres ?? []).contains { accepted.contains(Self.normalized($0)) }
    }

    static func localizedName(_ source: String) -> String {
        let key = Self.normalized(source)
        return allCases.first { genre in
            genre != .all && genre.aliases.contains { Self.normalized($0) == key }
        }?.title ?? source
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }
}
