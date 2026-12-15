import Foundation

actor QBitApi {
    static let shared = QBitApi()
    init(session: URLSession = URLSession(configuration: .ephemeral)) { self.session = session }

    // MARK: - State
    var activeServer: ServerConfig?
    var session: URLSession
    var mainSnapshot = SyncSnapshot()
    var peerSnapshots: [String: SyncSnapshot] = [:]
    var serverGeneration = UUID()
    let decoder = JSONDecoder()

    // MARK: - Server Management
    func loadSavedConfig() -> ServerConfig? {
        guard let host = KeychainService.loadString(forKey: "qbit_host") else {
            guard let legacyHost = UserDefaults.standard.string(forKey: "qbit_host") else { return nil }
            let config = ServerConfig(
                name: UserDefaults.standard.string(forKey: "qbit_name") ?? legacyHost,
                host: legacyHost,
                port: UserDefaults.standard.integer(forKey: "qbit_port"),
                username: UserDefaults.standard.string(forKey: "qbit_username") ?? "",
                password: UserDefaults.standard.string(forKey: "qbit_password") ?? "",
                https: UserDefaults.standard.bool(forKey: "qbit_https")
            )
            setActiveServer(config)
            removeLegacyKeys()
            return config
        }
        return ServerConfig(
            name: KeychainService.loadString(forKey: "qbit_name") ?? host,
            host: host,
            port: Int(KeychainService.loadString(forKey: "qbit_port") ?? "") ?? 0,
            username: KeychainService.loadString(forKey: "qbit_username") ?? "",
            password: KeychainService.loadString(forKey: "qbit_password") ?? "",
            https: KeychainService.loadString(forKey: "qbit_https") == "true"
        )
    }

    func setActiveServer(_ config: ServerConfig) {
        session.configuration.httpCookieStorage?.removeCookies(since: .distantPast)
        session = URLSession(configuration: .ephemeral)
        mainSnapshot = SyncSnapshot()
        peerSnapshots.removeAll()
        serverGeneration = UUID()
        activeServer = config
        KeychainService.saveString(config.name, forKey: "qbit_name")
        KeychainService.saveString(config.host, forKey: "qbit_host")
        KeychainService.saveString(String(config.port), forKey: "qbit_port")
        KeychainService.saveString(config.username, forKey: "qbit_username")
        KeychainService.saveString(config.password, forKey: "qbit_password")
        KeychainService.saveString(config.https ? "true" : "false", forKey: "qbit_https")
        removeLegacyKeys()
    }

    func loadServers() -> [ServerConfig] {
        if let data = KeychainService.load(key: "qbit_servers"),
           let servers = try? JSONDecoder().decode([ServerConfig].self, from: data) {
            return servers
        }
        if let data = UserDefaults.standard.data(forKey: "qbit_servers"),
           let servers = try? JSONDecoder().decode([ServerConfig].self, from: data) {
            if let encoded = try? JSONEncoder().encode(servers) {
                _ = KeychainService.save(key: "qbit_servers", data: encoded)
            }
            UserDefaults.standard.removeObject(forKey: "qbit_servers")
            return servers
        }
        if let legacy = legacyServerConfig() {
            return [legacy]
        }
        return []
    }

    func upsertServer(_ server: ServerConfig) {
        var servers = loadServers()
        if let idx = servers.firstIndex(of: server) {
            servers[idx] = server
        } else {
            servers.append(server)
        }
        saveServers(servers)
    }

    func removeServer(_ server: ServerConfig) {
        var servers = loadServers()
        servers.removeAll { $0 == server }
        saveServers(servers)
        if loadSavedConfig() == server { clearActiveServer() }
    }

    func clearActiveServer() {
        activeServer = nil
        serverGeneration = UUID()
        mainSnapshot = SyncSnapshot()
        peerSnapshots.removeAll()
        session.configuration.httpCookieStorage?.removeCookies(since: .distantPast)
        for key in ["qbit_name", "qbit_host", "qbit_port", "qbit_username", "qbit_password", "qbit_https"] {
            KeychainService.delete(key: key)
        }
        removeLegacyKeys()
    }

    private func saveServers(_ servers: [ServerConfig]) {
        guard let data = try? JSONEncoder().encode(servers) else { return }
        _ = KeychainService.save(key: "qbit_servers", data: data)
        UserDefaults.standard.removeObject(forKey: "qbit_servers")
    }

    private func removeLegacyKeys() {
        let keys = ["qbit_name", "qbit_host", "qbit_port", "qbit_username", "qbit_password", "qbit_https"]
        for key in keys {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func legacyServerConfig() -> ServerConfig? {
        guard let host = KeychainService.loadString(forKey: "qbit_host") ??
                UserDefaults.standard.string(forKey: "qbit_host") else { return nil }
        let port: Int = Int(KeychainService.loadString(forKey: "qbit_port") ?? "") ?? UserDefaults.standard.integer(forKey: "qbit_port")
        let username = KeychainService.loadString(forKey: "qbit_username") ?? UserDefaults.standard.string(forKey: "qbit_username") ?? ""
        let password = KeychainService.loadString(forKey: "qbit_password") ?? UserDefaults.standard.string(forKey: "qbit_password") ?? ""
        let https: Bool = KeychainService.loadString(forKey: "qbit_https").map { $0 == "true" } ?? UserDefaults.standard.bool(forKey: "qbit_https")

        guard !username.isEmpty else { return nil }

        let config = ServerConfig(
            name: KeychainService.loadString(forKey: "qbit_name") ?? UserDefaults.standard.string(forKey: "qbit_name") ?? "Default",
            host: host,
            port: port,
            username: username,
            password: password,
            https: https
        )

        setActiveServer(config)
        removeLegacyKeys()
        return config
    }

    // MARK: - URL Building
    static func buildUrl(host: String, port: Int, https: Bool) -> String {
        ServerConfig(name: "", host: host, port: port, username: "", password: "", https: https).url
    }

    func apiUrl(_ path: String) -> URL? {
        guard let server = activeServer else { return nil }
        let base = Self.buildUrl(host: server.host, port: server.port, https: server.https)
        return URL(string: "\(base)\(path)")
    }

    // MARK: - Auth
    static func testConnection(server: ServerConfig) async -> ConnectResult {
        let tester = QBitApi()
        return await tester.login(server: server)
    }

    func connect() async -> ConnectResult {
        guard let server = activeServer else {
            return ConnectResult(status: .unknown, message: "No server configured")
        }
        return await login(server: server)
    }

    func login(server: ServerConfig) async -> ConnectResult {
        guard !server.url.isEmpty, let url = URL(string: "\(server.url)/api/v2/auth/login") else {
            return ConnectResult(status: .unknown, message: "Invalid URL")
        }

        return await attemptLogin(url: url, server: server, remainingAttempts: 2)
    }

    private func attemptLogin(url: URL, server: ServerConfig, remainingAttempts: Int) async -> ConnectResult {
        let generation = serverGeneration
        let loginSession = session
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(server.url, forHTTPHeaderField: "Origin")
        req.setValue("\(server.url)/", forHTTPHeaderField: "Referer")

        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let encUser = server.username.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let encPass = server.password.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let body = "username=\(encUser)&password=\(encPass)"
        req.httpBody = body.data(using: .utf8)
        req.timeoutInterval = NetworkTimeout.login

        do {
            let (data, response) = try await loginSession.data(for: req)
            guard generation == serverGeneration else { return .unknown("服务器已切换，请重新连接") }
            guard let httpResp = response as? HTTPURLResponse else {
                return ConnectResult(status: .unknown, message: "Invalid response")
            }

            if httpResp.statusCode == 200 || httpResp.statusCode == 204 {
                let reply = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                if reply == "Fails." { return .authFailed }
                guard let checkURL = URL(string: "\(server.url)/api/v2/app/version") else {
                    return ConnectResult(status: .unknown, message: "服务器地址无效")
                }
                var check = URLRequest(url: checkURL)
                check.timeoutInterval = NetworkTimeout.login
                let (versionData, checkedResponse) = try await loginSession.data(for: check)
                guard generation == serverGeneration else { return .unknown("服务器已切换，请重新连接") }
                guard let checked = checkedResponse as? HTTPURLResponse else {
                    return ConnectResult(status: .network, message: "服务器未返回有效响应")
                }
                if checked.statusCode == 401 || checked.statusCode == 403 { return .authFailed }
                guard checked.statusCode == 200 else {
                    return ConnectResult(status: .network, message: "登录验证失败：HTTP \(checked.statusCode)")
                }
                let version = versionData.utf8String?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard version.range(of: "^v?[0-9]+\\.[0-9]+", options: .regularExpression) != nil else {
                    return .unknown("服务器未返回有效的 qBittorrent 版本，请检查地址和反向代理")
                }
                return .ok
            } else if httpResp.statusCode == 403 {
                return .authFailed
            } else {
                return ConnectResult(status: .network, message: "HTTP \(httpResp.statusCode)")
            }
        } catch {
            guard generation == serverGeneration else { return .unknown("服务器已切换，请重新连接") }
            if remainingAttempts > 1 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                return await attemptLogin(url: url, server: server, remainingAttempts: remainingAttempts - 1)
            }
            let nsError = error as NSError
            let hint: String
            switch URLError.Code(rawValue: nsError.code) {
            case .notConnectedToInternet:
                hint = "App 无法联网，请检查 设置 → Orbix 的无线数据权限"
            case .timedOut:
                hint = "连接超时，请检查服务器地址、端口和网络"
            case .cannotConnectToHost:
                hint = "无法连接服务器，请检查端口及 HTTPS 开关"
            case .appTransportSecurityRequiresSecureConnection:
                hint = "系统阻止了 HTTP 连接，请检查 App 的网络安全配置"
            case .cannotFindHost:
                hint = "找不到服务器，请检查 IP 或域名"
            default:
                hint = nsError.localizedDescription
            }
            return ConnectResult(status: .network, message: "\(hint)（错误码 \(nsError.code)）")
        }
    }

    // MARK: - Authenticated Request
    func authedGet<T: Decodable>(_ path: String, type: T.Type) async throws -> T? {
        let data = try await authedGetData(path)
        return try decoder.decode(T.self, from: data)
    }

    private func sendAuthenticated(_ request: URLRequest) async throws -> Data {
        let generation = serverGeneration
        let (data, response) = try await session.data(for: request)
        guard generation == serverGeneration else { throw CancellationError() }
        if let http = response as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
            guard let server = activeServer else { throw ApiError.unauthorized }
            let result = await login(server: server)
            guard generation == serverGeneration else { throw CancellationError() }
            guard result.isSuccess else { throw ApiError.unauthorized }
            let (retryData, retryResponse) = try await session.data(for: request)
            guard generation == serverGeneration else { throw CancellationError() }
            try checkAuth(response: retryResponse)
            return retryData
        }
        try checkAuth(response: response)
        return data
    }

    func authedGetData(_ path: String) async throws -> Data {
        guard let url = apiUrl(path) else { throw ApiError.invalidURL }

        var req = URLRequest(url: url)
        req.timeoutInterval = NetworkTimeout.brief

        return try await sendAuthenticated(req)
    }

    func authedPost(_ path: String, body: [String: String]) async throws -> Data {
        guard let url = apiUrl(path) else { throw ApiError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        if let server = activeServer {
            req.setValue(server.url, forHTTPHeaderField: "Origin")
            req.setValue("\(server.url)/", forHTTPHeaderField: "Referer")
        }
        req.timeoutInterval = NetworkTimeout.download

        req.httpBody = FormEncoding.encode(body)

        return try await sendAuthenticated(req)
    }

    func authedPostData(_ path: String, multipartData: Data, boundary: String) async throws -> Data {
        guard let url = apiUrl(path) else { throw ApiError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let server = activeServer {
            req.setValue(server.url, forHTTPHeaderField: "Origin")
            req.setValue("\(server.url)/", forHTTPHeaderField: "Referer")
        }
        req.timeoutInterval = NetworkTimeout.download
        req.httpBody = multipartData

        return try await sendAuthenticated(req)
    }

    func checkAuth(response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw ApiError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else { throw ApiError.http(http.statusCode) }
    }

    func renewSession() async {
        guard let server = activeServer else { return }
        _ = await login(server: server)
    }
}

enum ApiError: LocalizedError {
    case invalidURL
    case unauthorized
    case networkError(String)
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid URL"
        case .unauthorized: return "Unauthorized"
        case .networkError(let msg): return msg
        case .http(let code): return "服务器返回 HTTP \(code)"
        }
    }
}

extension Data {
    var utf8String: String? { String(data: self, encoding: .utf8) }
}
