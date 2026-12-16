import Foundation

// MARK: - Radarr 配置

struct RadarrConfig: Equatable {
    var host: String = ""
    var port: Int = 7878
    var https: Bool = false
    var apiKey: String = ""

    var isConfigured: Bool { !host.isEmpty && !apiKey.isEmpty }
    var baseURL: String { QBitApi.buildUrl(host: host, port: port, https: https) }

    static func load() -> RadarrConfig {
        RadarrConfig(
            host: PersistenceService.shared.radarrHost,
            port: PersistenceService.shared.radarrPort,
            https: PersistenceService.shared.radarrHttps,
            apiKey: KeychainService.loadString(forKey: "radarr_api_key") ?? ""
        )
    }

    func save() {
        PersistenceService.shared.radarrHost = host
        PersistenceService.shared.radarrPort = port
        PersistenceService.shared.radarrHttps = https
        KeychainService.saveString(apiKey, forKey: "radarr_api_key")
    }
}

// MARK: - 电影

struct RadarrMovie: Codable, Identifiable, Equatable {
    /// 在 Radarr 片库中的 id，未添加时为 nil 或 0
    var libraryId: Int?
    let title: String
    let year: Int
    let tmdbId: Int
    let overview: String?
    let remotePoster: String?
    let runtime: Int?
    let genres: [String]?
    let ratings: RadarrRatings?
    let hasFile: Bool?
    let images: [RadarrImage]?
    let originalTitle: String?
    let alternateTitles: [RadarrAlternateTitle]?
    var isExisting: Bool?
    let isTrending: Bool?
    let isPopular: Bool?
    let isExcluded: Bool?
    let isRecommendation: Bool?
    let studio: String?

    var id: Int { tmdbId }

    var isInLibrary: Bool { (libraryId ?? 0) > 0 || isExisting == true }

    var posterURL: String? {
        if let remotePoster, !remotePoster.isEmpty { return remotePoster }
        return images?.first(where: { $0.coverType == "poster" })?.remoteUrl
    }

    var ratingValue: Double? {
        ratings?.tmdb?.value ?? ratings?.imdb?.value
    }

    enum CodingKeys: String, CodingKey {
        case libraryId = "id"
        case title, year, tmdbId, overview, remotePoster, runtime, genres, ratings, hasFile, images, originalTitle, studio, alternateTitles, isExisting, isTrending, isPopular, isExcluded, isRecommendation
    }

    static func == (lhs: RadarrMovie, rhs: RadarrMovie) -> Bool {
        lhs.tmdbId == rhs.tmdbId && lhs.libraryId == rhs.libraryId &&
        lhs.title == rhs.title && lhs.year == rhs.year &&
        lhs.hasFile == rhs.hasFile && lhs.isExisting == rhs.isExisting &&
        lhs.posterURL == rhs.posterURL && lhs.ratingValue == rhs.ratingValue &&
        lhs.overview == rhs.overview && lhs.runtime == rhs.runtime &&
        lhs.genres == rhs.genres && lhs.originalTitle == rhs.originalTitle &&
        lhs.isTrending == rhs.isTrending && lhs.isPopular == rhs.isPopular &&
        lhs.isExcluded == rhs.isExcluded && lhs.isRecommendation == rhs.isRecommendation
    }
}

struct RadarrRatings: Codable {
    let tmdb: RadarrRatingValue?
    let imdb: RadarrRatingValue?
}

struct RadarrRatingValue: Codable {
    let value: Double?
}

struct RadarrImage: Codable {
    let coverType: String?
    let remoteUrl: String?
}

// MARK: - 添加电影所需

struct RadarrQualityProfile: Codable, Identifiable {
    let id: Int
    let name: String
}

struct RadarrRootFolder: Codable, Identifiable {
    let id: Int
    let path: String
}

struct RadarrSystemStatus: Codable {
    let version: String?
}

// MARK: - 下载资源（release）

struct RadarrRelease: Codable, Identifiable {
    let guid: String
    let title: String
    let size: Int64?
    let indexer: String?
    let indexerId: Int?
    let seeders: Int?
    let leechers: Int?
    let quality: RadarrReleaseQuality?
    let magnetUrl: String?
    let downloadUrl: String?
    let rejected: Bool?
    let rejections: [String]?
    /// "torrent" 或 "usenet"，qBittorrent 只能下载 torrent
    let protocolName: String?

    var id: String { guid }

    var isTorrent: Bool { (protocolName ?? "torrent") == "torrent" }

    /// 优先磁力链接，其次种子文件链接，交给 qBittorrent 均可
    var downloadLink: String? {
        if let magnetUrl, !magnetUrl.isEmpty { return magnetUrl }
        if let downloadUrl, !downloadUrl.isEmpty { return downloadUrl }
        return nil
    }

    var rejectionReason: String? {
        guard rejected == true else { return nil }
        let reason = rejections?.joined(separator: "\n") ?? ""
        return reason.isEmpty ? "资源不符合 Radarr 的匹配或质量要求" : reason
    }

    var qualityName: String? { quality?.quality?.name }

    enum CodingKeys: String, CodingKey {
        case guid, title, size, indexer, indexerId, seeders, leechers, quality, magnetUrl, downloadUrl, rejected, rejections
        case protocolName = "protocol"
    }
}

struct RadarrReleaseQuality: Codable {
    let quality: RadarrReleaseQualityInner?
}

struct RadarrReleaseQualityInner: Codable {
    let name: String?
}

struct RadarrAlternateTitle: Codable {
    let title: String
}

struct RadarrDownloadPage: Decodable {
    let records: [RadarrDownloadRecord]
}

struct RadarrDownloadRecord: Decodable {
    let movieId: Int?
    let downloadId: String?
}

struct MoviePosterCatalog {
    let movies: [RadarrMovie]
    let movieIDsByHash: [String: Int]
}
