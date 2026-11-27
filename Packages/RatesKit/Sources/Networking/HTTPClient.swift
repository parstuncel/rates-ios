import Foundation

public enum NetworkError: Error, Equatable, Sendable {
    case invalidResponse
    case httpStatus(Int)
    case transport(URLError.Code)
    case decoding(String)

    /// Errors worth retrying: the same request may succeed a moment later.
    public var isTransient: Bool {
        switch self {
        case .transport(let code):
            [.timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .dnsLookupFailed]
                .contains(code)
        case .httpStatus(let status):
            status == 429 || status >= 500
        case .invalidResponse, .decoding:
            false
        }
    }
}

public protocol HTTPClient: Sendable {
    /// Performs the request and returns the body of a 2xx response.
    func data(for request: URLRequest) async throws -> Data
}

/// `HTTPClient` over `URLSession`, with retries for transient failures.
public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession
    private let retryPolicy: RetryPolicy

    public init(session: URLSession = .shared, retryPolicy: RetryPolicy = .default) {
        self.session = session
        self.retryPolicy = retryPolicy
    }

    public func data(for request: URLRequest) async throws -> Data {
        try await retryPolicy.run {
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch let error as URLError {
                throw NetworkError.transport(error.code)
            }
            guard let http = response as? HTTPURLResponse else {
                throw NetworkError.invalidResponse
            }
            guard (200..<300).contains(http.statusCode) else {
                throw NetworkError.httpStatus(http.statusCode)
            }
            return data
        }
    }
}
