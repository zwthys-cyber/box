import Foundation

actor TranslateService {
    static let shared = TranslateService()
    private init() {}

    private let session = URLSession.shared

    func toChinese(_ text: String) async throws -> String {
        guard !text.isEmpty else { return text }

        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [URLQueryItem(name: "client", value: "gtx"),
                                URLQueryItem(name: "sl", value: "auto"),
                                URLQueryItem(name: "tl", value: "zh-CN"),
                                URLQueryItem(name: "dt", value: "t"),
                                URLQueryItem(name: "q", value: text)]
        guard let url = components.url else { throw URLError(.badURL) }

        let (data, _) = try await session.data(from: url)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = json.first as? [Any] else {
            return text
        }

        let translated = sentences.compactMap { item -> String? in
            if let arr = item as? [Any], let str = arr.first as? String {
                return str
            }
            return nil
        }.joined()

        return translated.isEmpty ? text : translated
    }
}
