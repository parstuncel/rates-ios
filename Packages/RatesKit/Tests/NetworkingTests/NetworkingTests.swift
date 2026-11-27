import Foundation
import Security
import Testing
@testable import Networking

struct SPKIPinningTests {
    /// Expected values computed independently with
    /// `openssl x509 -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64`.
    @Test(arguments: [
        ("gts-we1", "kIdp6NNEd8wsugYyyIYFsi1ylMCED3hZbSR8ZFsa/A4="),             // EC P-256
        ("gts-root-r4", "mEflZT5enoR1FuXLgYYGqnVEoZvmf9c2bVBpiOjYQ0c="),         // EC P-384
        ("self-signed-rsa2048", "ZylT/SrImaBdBq0pt0WV/dZh8PDkHHXVFWzro5EesdI="), // RSA 2048
    ])
    func pinMatchesOpenSSL(fixture: String, expected: String) throws {
        let url = try #require(Bundle.module.url(forResource: fixture, withExtension: "cer", subdirectory: "Fixtures"))
        let certificate = try #require(SecCertificateCreateWithData(nil, try Data(contentsOf: url) as CFData))
        #expect(SPKIPinning.pin(for: certificate) == expected)
    }

    @Test func unsupportedKeyTypesHaveNoHeader() {
        #expect(SPKIPinning.spkiHeader(keyType: kSecAttrKeyTypeRSA as String, bits: 1024) == nil)
        #expect(SPKIPinning.spkiHeader(keyType: kSecAttrKeyTypeECSECPrimeRandom as String, bits: 521) == nil)
    }
}

/// Counts calls and fails a set number of times before succeeding.
actor FlakyOperation {
    private(set) var calls = 0
    private let failures: Int
    private let error: NetworkError

    init(failures: Int, error: NetworkError) {
        self.failures = failures
        self.error = error
    }

    func run() throws -> String {
        calls += 1
        if calls <= failures { throw error }
        return "ok"
    }
}

struct RetryPolicyTests {
    let fast = RetryPolicy(maxAttempts: 3, baseDelay: .milliseconds(1))

    @Test func retriesTransientErrorsUntilSuccess() async throws {
        let operation = FlakyOperation(failures: 2, error: .httpStatus(503))
        let result = try await fast.run { try await operation.run() }
        #expect(result == "ok")
        #expect(await operation.calls == 3)
    }

    @Test func givesUpAfterMaxAttempts() async {
        let operation = FlakyOperation(failures: 10, error: .transport(.timedOut))
        await #expect(throws: NetworkError.transport(.timedOut)) {
            try await fast.run { try await operation.run() }
        }
        #expect(await operation.calls == 3)
    }

    @Test(arguments: [NetworkError.httpStatus(404), .decoding("bad"), .invalidResponse])
    func doesNotRetryPermanentErrors(error: NetworkError) async {
        let operation = FlakyOperation(failures: 1, error: error)
        await #expect(throws: error) {
            try await fast.run { try await operation.run() }
        }
        #expect(await operation.calls == 1)
    }

    @Test func backsOffExponentially() {
        let policy = RetryPolicy(maxAttempts: 4, baseDelay: .milliseconds(300))
        #expect(policy.delay(beforeRetry: 1) == .milliseconds(300))
        #expect(policy.delay(beforeRetry: 2) == .milliseconds(600))
        #expect(policy.delay(beforeRetry: 3) == .milliseconds(1200))
    }

    @Test func classifiesTransientErrors() {
        #expect(NetworkError.httpStatus(429).isTransient)
        #expect(NetworkError.httpStatus(502).isTransient)
        #expect(NetworkError.transport(.networkConnectionLost).isTransient)
        #expect(!NetworkError.httpStatus(401).isTransient)
        #expect(!NetworkError.transport(.badURL).isTransient)
    }
}

/// Returns a canned body and records the request.
final class StubHTTPClient: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    private let body: Data

    init(json: String) {
        body = Data(json.utf8)
    }

    var requests: [URLRequest] { lock.withLock { _requests } }

    func data(for request: URLRequest) async throws -> Data {
        lock.withLock { _requests.append(request) }
        return body
    }
}

struct APIClientTests {
    struct Greeting: Decodable, Equatable, Sendable {
        let message: String
    }

    @Test func buildsTheRequestAndDecodesTheResponse() async throws {
        let http = StubHTTPClient(json: #"{"message":"hello"}"#)
        let client = APIClient(baseURL: URL(string: "https://example.com/v1/")!, http: http)

        let greeting = try await client.send(Endpoint<Greeting>(
            path: "greet",
            queryItems: [URLQueryItem(name: "lang", value: "en")]
        ))

        #expect(greeting == Greeting(message: "hello"))
        let request = try #require(http.requests.first)
        #expect(request.url?.absoluteString == "https://example.com/v1/greet?lang=en")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test func reportsDecodingFailuresAsNetworkErrors() async {
        let client = APIClient(baseURL: URL(string: "https://example.com/")!, http: StubHTTPClient(json: "[]"))
        await #expect {
            try await client.send(Endpoint<Greeting>(path: "greet"))
        } throws: { error in
            if case NetworkError.decoding = error { true } else { false }
        }
    }
}
