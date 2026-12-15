import XCTest
@testable import Orbix

final class NetworkRegressionTests: XCTestCase {
    func testFormPreservesMagnetAndSpecialCharacters() throws {
        let fields = ["urls": "magnet:?xt=urn:btih:abc&dn=电影+A=B&tr=https://tracker.test/a?x=1&y=2",
                      "name": "A+B & 中文 = 100%", "password": "a&b=c+d"]
        let body = String(decoding: FormEncoding.encode(fields), as: UTF8.self)
        let decoded = Dictionary(uniqueKeysWithValues: body.split(separator: "&").map { pair -> (String, String) in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            return (String(parts[0]).removingPercentEncoding!, String(parts[1]).removingPercentEncoding!)
        })
        XCTAssertEqual(decoded, fields)
        XCTAssertFalse(body.contains("+"))
    }

    func testMainSyncMergesPatchAndInjectsHash() throws {
        var snapshot = SyncSnapshot()
        _ = try snapshot.apply(Data(#"{"rid":1,"full_update":true,"torrents":{"abc":{"name":"Film","state":"downloading","progress":0.1}},"server_state":{"dl_info_speed":10}}"#.utf8), collection: "torrents")
        _ = try snapshot.apply(Data(#"{"rid":2,"torrents":{"abc":{"progress":0.8}},"server_state":{"up_info_speed":20}}"#.utf8), collection: "torrents")
        XCTAssertEqual(snapshot.records["abc"]?["hash"] as? String, "abc")
        XCTAssertEqual(snapshot.records["abc"]?["name"] as? String, "Film")
        XCTAssertEqual(snapshot.records["abc"]?["progress"] as? Double, 0.8)
        XCTAssertEqual(snapshot.serverState["dl_info_speed"] as? Int, 10)
        XCTAssertEqual(snapshot.serverState["up_info_speed"] as? Int, 20)
        XCTAssertEqual(snapshot.rid, 2)
        _ = try snapshot.apply(Data(#"{"rid":3,"torrents_removed":["abc"]}"#.utf8), collection: "torrents")
        XCTAssertTrue(snapshot.records.isEmpty)
    }

    func testPeersKeepUnchangedRemoveDisconnectedAndResetOnFullUpdate() throws {
        var snapshot = SyncSnapshot()
        _ = try snapshot.apply(Data(#"{"rid":1,"full_update":true,"peers":{"a":{"ip":"1.1.1.1","dl_speed":10},"b":{"ip":"2.2.2.2"}}}"#.utf8), collection: "peers")
        _ = try snapshot.apply(Data(#"{"rid":2,"peers":{"a":{"dl_speed":40}},"peers_removed":["b"]}"#.utf8), collection: "peers")
        XCTAssertEqual(snapshot.records.count, 1)
        XCTAssertEqual(snapshot.records["a"]?["ip"] as? String, "1.1.1.1")
        XCTAssertEqual(snapshot.records["a"]?["dl_speed"] as? Int, 40)
        _ = try snapshot.apply(Data(#"{"rid":3}"#.utf8), collection: "peers")
        XCTAssertEqual(snapshot.records.count, 1)
        _ = try snapshot.apply(Data(#"{"rid":4,"full_update":true,"peers":{}}"#.utf8), collection: "peers")
        XCTAssertTrue(snapshot.records.isEmpty)
    }

    func testMalformedSyncDoesNotAdvanceRID() throws {
        var snapshot = SyncSnapshot()
        XCTAssertThrowsError(try snapshot.apply(Data("{}".utf8), collection: "torrents"))
        XCTAssertEqual(snapshot.rid, 0)
    }

    func testLegacyAndStructuredAddReplies() throws {
        XCTAssertNoThrow(try TorrentAddResponse.validate(Data("Ok.".utf8)))
        XCTAssertNoThrow(try TorrentAddResponse.validate(Data(#"{"success_count":1,"failure_count":0,"pending_count":0}"#.utf8)))
        for body in ["Fails.", "", "<html>502</html>", #"{"failure_count":1,"success_count":0}"#,
                     #"{"pending_count":1,"success_count":0}"#, #"{"success_count":1,"failure_count":1}"#] {
            XCTAssertThrowsError(try TorrentAddResponse.validate(Data(body.utf8)), body)
        }
    }

    func testHTTPFailuresAreNotSuccess() async {
        let api = QBitApi()
        for code in [400, 401, 403, 404, 409, 500, 502] {
            let response = HTTPURLResponse(url: URL(string: "https://example.test")!, statusCode: code, httpVersion: nil, headerFields: nil)!
            do { try await api.checkAuth(response: response); XCTFail("Accepted HTTP \(code)") }
            catch { /* expected */ }
        }
        do {
            try await api.checkAuth(response: HTTPURLResponse(url: URL(string: "https://example.test")!, statusCode: 204, httpVersion: nil, headerFields: nil)!)
        } catch { XCTFail("Rejected HTTP 204: \(error)") }
    }

    func testPastedURLIsNormalizedForAllServices() {
        let server = ServerConfig(name: "Test", host: " http://nas.local:1234/ ", port: 8081,
                                  username: "admin", password: "", https: false)
        XCTAssertEqual(server.url, "http://nas.local:8081")
        XCTAssertEqual(QBitApi.buildUrl(host: server.host, port: 8081, https: false), server.url)
        XCTAssertEqual(SubtitleServiceConfig(host: "https://nas.local:99/", port: 8788, https: true, apiKey: "key").baseURL,
                       "https://nas.local:8788")
    }

    func testReleaseRejectionReasonIsDecoded() throws {
        let json = #"{"guid":"r","title":"Wrong Movie","indexerId":1,"rejected":true,"rejections":["Unknown Movie","Not enough seeders"]}"#
        let release = try JSONDecoder().decode(RadarrRelease.self, from: Data(json.utf8))
        XCTAssertEqual(release.rejectionReason, "Unknown Movie\nNot enough seeders")
    }

    func testCachedReleaseRetainsIPAAndNotes() throws {
        let json = #"{"tag_name":"v1.1.4","body":"Fixed","assets":[{"name":"Orbix.ipa","size":100,"browser_download_url":"https://github.com/zwthys-cyber/box/releases/download/v1.1.4/Orbix.ipa"}]}"#
        let release = try JSONDecoder().decode(AppRelease.self, from: Data(json.utf8))
        XCTAssertNotNil(release.ipaUrl)
        XCTAssertEqual(release.ipaSize, 100)
        XCTAssertEqual(release.notes, "Fixed")
    }
}

/// Stubbed transport: tests never contact the user's download server.
private final class QBitStubProtocol: URLProtocol {
    static var reply: (URLRequest) -> (Int, String) = { _ in (500, "") }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (status, body) = Self.reply(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class QBitLoginRegressionTests: XCTestCase {
    private func api() -> QBitApi {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [QBitStubProtocol.self]
        return QBitApi(session: URLSession(configuration: config))
    }
    private let server = ServerConfig(name: "Mock", host: "example.test", port: 8080, username: "admin", password: "pass", https: false)

    func testHTTP200FailsIsRejected() async {
        QBitStubProtocol.reply = { _ in (200, "Fails.") }
        let result = await api().login(server: server)
        XCTAssertFalse(result.isSuccess)
    }

    func testHTTP204RequiresAuthenticatedProbe() async {
        QBitStubProtocol.reply = { request in request.url!.path.hasSuffix("login") ? (204, "") : (403, "Forbidden") }
        let failed = await api().login(server: server)
        XCTAssertFalse(failed.isSuccess)
        QBitStubProtocol.reply = { request in request.url!.path.hasSuffix("login") ? (204, "") : (200, "v5.3.1") }
        let success = await api().login(server: server)
        XCTAssertTrue(success.isSuccess)
    }

    func testLoginDoesNotSelectOrPersistTestServer() async {
        QBitStubProtocol.reply = { request in request.url!.path.hasSuffix("login") ? (200, "Ok.") : (200, "v5.3.1") }
        let service = api()
        _ = await service.login(server: server)
        let active = await service.activeServer
        XCTAssertNil(active)
    }
}
