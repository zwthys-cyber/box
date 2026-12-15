import Foundation

// MARK: - Service Kinds
enum ServiceKind: String, Codable, CaseIterable {
    case qBittorrent = "qBittorrent"

    var icon: String {
        "arrow.down.circle"
    }
}

// MARK: - Credential Model
struct ServiceCredential: Codable, Identifiable, Equatable {
    var id: String { "\(kind.rawValue)_\(host):\(port)" }
    var kind: ServiceKind
    var name: String
    var host: String
    var port: Int
    var https: Bool
    var apiKey: String
    var username: String
    var password: String

    var baseURL: String {
        let scheme = https ? "https" : "http"
        return "\(scheme)://\(host):\(port)"
    }

    var apiURL: String { baseURL }
}

// MARK: - Credentials Manager
@MainActor
final class CredentialsManager: ObservableObject {
    static let shared = CredentialsManager()

    @Published var qBittorrent: ServiceCredential?

    private let key = "service_credentials"

    private init() { loadAll() }

    // MARK: - Load / Save
    private func loadAll() {
        guard let data = KeychainService.load(key: key),
              let list = try? JSONDecoder().decode([ServiceCredential].self, from: data)
        else { return }
        for cred in list {
            switch cred.kind {
            case .qBittorrent: qBittorrent = cred
            }
        }
    }

    func save(_ credential: ServiceCredential) {
        var list = allCredentials
        list.removeAll { $0.kind == credential.kind }
        list.append(credential)
        persist(list)

        switch credential.kind {
        case .qBittorrent: qBittorrent = credential
        }
    }

    func remove(_ kind: ServiceKind) {
        var list = allCredentials
        list.removeAll { $0.kind == kind }
        persist(list)

        switch kind {
        case .qBittorrent: qBittorrent = nil
        }
    }

    var allCredentials: [ServiceCredential] {
        [qBittorrent].compactMap { $0 }
    }

    var activeServices: [ServiceKind] {
        allCredentials.map(\.kind)
    }

    func credential(for kind: ServiceKind) -> ServiceCredential? {
        switch kind {
        case .qBittorrent: return qBittorrent
        }
    }

    private func persist(_ list: [ServiceCredential]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        _ = KeychainService.save(key: key, data: data)
    }

    // MARK: - Connection Test
    enum TestResult: Equatable {
        case ok
        case okInsecure
        case invalidHost
        case authFailed
        case timeout
        case unknown(String)

        var message: String {
            switch self {
            case .ok: return OrbixStrings.connSuccess
            case .okInsecure: return OrbixStrings.connSuccess + "\n" + String(localized: "注意：未启用 HTTPS，凭证将以明文传输", comment: "Insecure HTTP warning")
            case .invalidHost: return OrbixStrings.connInvalidHost
            case .authFailed: return OrbixStrings.connAuthFailed
            case .timeout: return OrbixStrings.connTimeout
            case .unknown(let m): return m
            }
        }

        var isSuccess: Bool { self == .ok || self == .okInsecure }
    }

    static func testConnection(
        kind: ServiceKind,
        host: String,
        port: Int,
        https: Bool,
        apiKey: String = "",
        username: String = "",
        password: String = ""
    ) async -> TestResult {
        let config = ServerConfig(name: host, host: host, port: port, username: username, password: password, https: https)
        guard !config.url.isEmpty else { return .invalidHost }
        let result = await QBitApi.testConnection(server: config)
        if result.isSuccess { return https ? .ok : .okInsecure }
        if result.status == .authFailed { return .authFailed }
        return .unknown(result.message)
    }
}
