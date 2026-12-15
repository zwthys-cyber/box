import Foundation

/// Encode form values separately: magnet '&', '+', '=' must never become form separators.
enum FormEncoding {
    static func encode(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return fields.sorted { $0.key < $1.key }.map {
            let key = $0.key.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            let value = $0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            return "\(key)=\(value)"
        }.joined(separator: "&").data(using: .utf8)!
    }
}

/// qBittorrent sync values are patches keyed by hash/peer ID, not complete records.
struct SyncSnapshot {
    private(set) var rid = 0
    private(set) var records: [String: [String: Any]] = [:]
    private(set) var serverState: [String: Any] = [:]

    mutating func apply(_ data: Data, collection: String) throws -> Data {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nextRID = json["rid"] as? Int else { throw URLError(.cannotParseResponse) }
        if json["full_update"] as? Bool == true {
            records.removeAll()
            serverState.removeAll()
        }
        for (id, patch) in json[collection] as? [String: [String: Any]] ?? [:] {
            records[id, default: [:]].merge(patch) { _, new in new }
            if collection == "torrents" { records[id]?["hash"] = id }
        }
        for id in json["\(collection)_removed"] as? [String] ?? [] { records.removeValue(forKey: id) }
        serverState.merge(json["server_state"] as? [String: Any] ?? [:]) { _, new in new }
        rid = nextRID
        return try JSONSerialization.data(withJSONObject: [collection: records, "rid": rid, "server_state": serverState])
    }
}

/// Validate both old text replies and qBittorrent 5.3 structured add results.
enum TorrentAddResponse {
    static func validate(_ data: Data) throws {
        let text = data.utf8String?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if text == "Ok." { return }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let failed = (json["failure_count"] as? Int) ?? (json["failed_count"] as? Int) ?? 0
            let success = (json["success_count"] as? Int) ?? (json["added_count"] as? Int) ?? 0
            let pending = (json["pending_count"] as? Int) ?? 0
            if failed > 0 { throw ApiError.networkError("添加失败：\(failed) 个资源被下载器拒绝") }
            if success > 0 { return }
            if pending > 0 { throw ApiError.networkError("下载器仍在解析资源，尚未确认添加成功，请稍后刷新任务列表") }
        }
        throw ApiError.networkError("下载器未确认添加成功，请检查资源链接或种子文件")
    }
}
