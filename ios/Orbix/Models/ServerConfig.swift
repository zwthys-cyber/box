import Foundation

struct ServerConfig: Codable, Identifiable, Equatable {
    var id: String { "\(host):\(port)\(username)" }

    var name: String
    var host: String
    var port: Int
    var username: String
    var password: String
    var https: Bool

    var url: String {
        guard (1...65535).contains(port) else { return "" }
        let scheme = https ? "https" : "http"
        let raw = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: raw.contains("://") ? raw : "\(scheme)://\(raw)") else { return "" }
        guard let parsedHost = components.host, !parsedHost.isEmpty,
              !parsedHost.contains(" "), !parsedHost.contains("://") else { return "" }
        components.scheme = scheme
        components.port = port
        components.path = ""
        components.query = nil
        components.fragment = nil
        components.user = nil
        components.password = nil
        return components.url?.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
    }

    static func == (lhs: ServerConfig, rhs: ServerConfig) -> Bool {
        lhs.host == rhs.host && lhs.port == rhs.port && lhs.username == rhs.username
    }
}

enum ConnectStatus {
    case ok
    case authFailed
    case network
    case unknown

    var isSuccess: Bool { self == .ok }
}

struct ConnectResult {
    let status: ConnectStatus
    let message: String

    var isSuccess: Bool { status == .ok }

    static let ok = ConnectResult(status: .ok, message: "连接成功")
    static let authFailed = ConnectResult(status: .authFailed, message: "认证失败，请手动填写用户名和密码")
    static let networkError = ConnectResult(status: .network, message: "网络连接失败")

    static func unknown(_ msg: String) -> ConnectResult {
        ConnectResult(status: .unknown, message: msg)
    }
}
