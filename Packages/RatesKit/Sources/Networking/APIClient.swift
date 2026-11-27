import Foundation

/// A typed description of one API call.
public struct Endpoint<Response: Decodable & Sendable>: Sendable {
    public var path: String
    public var queryItems: [URLQueryItem]

    public init(path: String, queryItems: [URLQueryItem] = []) {
        self.path = path
        self.queryItems = queryItems
    }
}

/// Builds requests from endpoints and decodes JSON responses.
public struct APIClient: Sendable {
    public let baseURL: URL
    private let http: any HTTPClient

    public init(baseURL: URL, http: any HTTPClient) {
        self.baseURL = baseURL
        self.http = http
    }

    public func request<Response>(for endpoint: Endpoint<Response>) -> URLRequest {
        var components = URLComponents(url: baseURL.appending(path: endpoint.path), resolvingAgainstBaseURL: false)!
        if !endpoint.queryItems.isEmpty {
            components.queryItems = endpoint.queryItems
        }
        var request = URLRequest(url: components.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    public func send<Response>(_ endpoint: Endpoint<Response>) async throws -> Response {
        let data = try await http.data(for: request(for: endpoint))
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw NetworkError.decoding(String(describing: error))
        }
    }
}
