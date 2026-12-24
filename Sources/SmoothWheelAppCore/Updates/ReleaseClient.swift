import Foundation

enum ReleaseClient {
    typealias Fetch = (URLSession, URLRequest) async throws -> (Data, URLResponse)

    static func latest(installed: String? = nil,
                       fetch: Fetch = { try await $0.data(for: $1) }) async throws -> ReleaseCheck {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let endpoint = URL(string: "https://api.github.com/repos/AntonMazur/SmoothWheel/releases/latest")!
        var request = URLRequest(url: endpoint)
        request.setValue("SmoothWheel", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await fetch(session, request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try ReleaseCheck(data: data, installed: installed ?? ReleaseCheck.installed)
    }
}
