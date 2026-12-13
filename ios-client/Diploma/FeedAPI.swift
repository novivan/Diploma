import Foundation

struct Lesson: Decodable, Identifiable {
    let id: Int64
    let courseTitle: String
    let title: String
    let description: String
    let durationSeconds: Int
    let watchedSeconds: Int
    let completed: Bool
}

struct FeedAPI {
    enum Failure: LocalizedError {
        case invalidAddress
        case unexpectedResponse
        case httpError(Int)

        var errorDescription: String? {
            switch self {
            case .invalidAddress:
                return "Введи полный адрес сервера, например http://192.168.1.10:8080."
            case .unexpectedResponse:
                return "Сервер вернул неизвестный ответ."
            case .httpError(let code):
                return "Сервер ответил с ошибкой HTTP \(code)."
            }
        }
    }

    private let baseURL: URL

    init(address: String) throws {
        let input = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: input),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              let url = parts.url else {
            throw Failure.invalidAddress
        }
        baseURL = url
    }

    func lessons() async throws -> [Lesson] {
        let data = try await request(URLRequest(url: baseURL.appendingPathComponent("api/demo/feed")))
        return try JSONDecoder().decode([Lesson].self, from: data)
    }

    func complete(_ lesson: Lesson) async throws {
        let url = baseURL.appendingPathComponent("api/demo/videos/\(lesson.id)/watch")
        var watch = URLRequest(url: url)
        watch.httpMethod = "POST"
        watch.setValue("application/json", forHTTPHeaderField: "Content-Type")
        watch.httpBody = try JSONEncoder().encode(WatchProgress(watchedSeconds: lesson.durationSeconds))
        _ = try await request(watch)
    }

    private func request(_ original: URLRequest) async throws -> Data {
        var request = original
        request.timeoutInterval = 10
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.unexpectedResponse }
        guard (200..<300).contains(http.statusCode) else { throw Failure.httpError(http.statusCode) }
        return data
    }

    private struct WatchProgress: Encodable {
        let watchedSeconds: Int
    }
}
