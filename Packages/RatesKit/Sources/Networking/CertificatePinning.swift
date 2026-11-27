import CryptoKit
import Foundation
import Security

/// Public-key (SPKI) pinning.
///
/// A connection to a pinned host is accepted only if the system trusts the
/// chain *and* at least one certificate in it carries a pinned key. Pinning the
/// intermediate and root keys rather than the leaf means routine certificate
/// renewals keep working; only a change of certificate authority needs an
/// app update.
public enum SPKIPinning {
    /// Base64 SHA-256 of the certificate's SubjectPublicKeyInfo, the format used
    /// by `openssl x509 -pubkey | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64`.
    public static func pin(for certificate: SecCertificate) -> String? {
        guard
            let key = SecCertificateCopyKey(certificate),
            let attributes = SecKeyCopyAttributes(key) as? [CFString: Any],
            let type = attributes[kSecAttrKeyType] as? String,
            let bits = attributes[kSecAttrKeySizeInBits] as? Int,
            let header = spkiHeader(keyType: type, bits: bits),
            let rawKey = SecKeyCopyExternalRepresentation(key, nil) as Data?
        else { return nil }
        return Data(SHA256.hash(data: header + rawKey)).base64EncodedString()
    }

    /// Validates the chain normally, then requires a pinned key somewhere in it.
    public static func evaluate(_ trust: SecTrust, pins: Set<String>) -> Bool {
        guard SecTrustEvaluateWithError(trust, nil) else { return false }
        let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate] ?? []
        return chain.contains { certificate in
            pin(for: certificate).map(pins.contains) ?? false
        }
    }

    /// `SecKeyCopyExternalRepresentation` returns the bare key. These ASN.1 prefixes
    /// turn it back into a DER SubjectPublicKeyInfo for the supported key types.
    static func spkiHeader(keyType: String, bits: Int) -> Data? {
        let isRSA = keyType == kSecAttrKeyTypeRSA as String
        let isEC = keyType == kSecAttrKeyTypeECSECPrimeRandom as String
        return switch (isRSA, isEC, bits) {
        case (true, _, 2048):
            Data([0x30, 0x82, 0x01, 0x22, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
                  0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x0F, 0x00])
        case (true, _, 4096):
            Data([0x30, 0x82, 0x02, 0x22, 0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
                  0x01, 0x05, 0x00, 0x03, 0x82, 0x02, 0x0F, 0x00])
        case (_, true, 256):
            Data([0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x08, 0x2A,
                  0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00])
        case (_, true, 384):
            Data([0x30, 0x76, 0x30, 0x10, 0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x05, 0x2B,
                  0x81, 0x04, 0x00, 0x22, 0x03, 0x62, 0x00])
        default:
            nil
        }
    }
}

/// `URLSessionDelegate` that enforces `SPKIPinning` for the configured hosts.
/// Hosts without pins get the system's default handling.
///
/// The type holds only immutable state, so sharing it across threads is safe.
public final class PinningSessionDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let pinsByHost: [String: Set<String>]

    public init(pinsByHost: [String: Set<String>]) {
        self.pinsByHost = pinsByHost
    }

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace
        guard
            space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
            let trust = space.serverTrust,
            let pins = pinsByHost[space.host]
        else {
            return (.performDefaultHandling, nil)
        }
        guard SPKIPinning.evaluate(trust, pins: pins) else {
            return (.cancelAuthenticationChallenge, nil)
        }
        return (.useCredential, URLCredential(trust: trust))
    }
}
