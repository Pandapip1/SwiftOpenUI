import Foundation
import FoundationNetworking

public let errSecCertificateExpired: OSStatus = -67818
public let errSecNotTrusted: OSStatus = -67843
public let errSecCreateChainFailed: OSStatus = -25318
public let errSecHostNameMismatch: OSStatus = -67602
public let errSecInvalidExtendedKeyUsage: OSStatus = -67609
public let errSecCertificateValidityPeriodTooLong: OSStatus = -67901

public final class SecTrust: @unchecked Sendable {
    fileprivate let certificateChain: [Data]
    fileprivate let failure: _ServerTrustFailure?

    fileprivate init(certificateChain: [Data], failure: _ServerTrustFailure?) {
        self.certificateChain = certificateChain
        self.failure = failure
    }
}

extension URLProtectionSpace {
    public var serverTrust: SecTrust? {
        _serverCertificateChain.map { SecTrust(certificateChain: $0, failure: _serverTrustFailure) }
    }
}

extension URLCredential {
    public convenience init(trust: SecTrust) {
        self.init(_serverCertificateChain: trust.certificateChain)
    }
}

public func SecTrustEvaluateWithError(_ trust: SecTrust, _ error: UnsafeMutablePointer<CFError?>?) -> Bool {
    guard let failure = trust.failure else { return true }
    error?.pointee = CFError(domain: kCFErrorDomainOSStatus, code: Int(failure.status))
    return false
}

private extension _ServerTrustFailure {
    var status: OSStatus {
        switch self {
        case .expired, .notYetValid: errSecCertificateExpired
        case .unknownIssuer: errSecCreateChainFailed
        case .hostnameMismatch: errSecHostNameMismatch
        case .wrongUsage: errSecInvalidExtendedKeyUsage
        case .validityPeriodTooLong: errSecCertificateValidityPeriodTooLong
        case .untrusted: errSecNotTrusted
        }
    }
}
