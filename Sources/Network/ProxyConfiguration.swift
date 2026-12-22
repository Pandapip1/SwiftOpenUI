import Foundation

public struct ProxyConfiguration: Sendable, CustomDebugStringConvertible {
    package let httpCONNECTProxy: NWEndpoint
    public var allowFailover = false
    public var excludedDomains: [String] = []

    public init(httpCONNECTProxy: NWEndpoint, tlsOptions: NWProtocolTLS.Options?) {
        self.httpCONNECTProxy = httpCONNECTProxy
    }

    public var debugDescription: String { "HTTP CONNECT \(httpCONNECTProxy.debugDescription)" }
}
