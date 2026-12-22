import Foundation
import FoundationNetworking

public struct ProxyConfiguration: Sendable, CustomDebugStringConvertible {
    package let httpCONNECTProxy: NWEndpoint
    public var allowFailover = false
    public var excludedDomains: [String] = []
    public var matchDomains: [String] = []

    public init(httpCONNECTProxy: NWEndpoint, tlsOptions: NWProtocolTLS.Options?) {
        self.httpCONNECTProxy = httpCONNECTProxy
    }

    init(_ proxy: _URLSessionProxy) {
        httpCONNECTProxy = .hostPort(host: NWEndpoint.Host(proxy.host), port: NWEndpoint.Port(integerLiteral: UInt16(proxy.port)))
        allowFailover = proxy.allowFailover
        excludedDomains = proxy.excludedDomains
        matchDomains = proxy.matchDomains
    }

    var urlSessionProxy: _URLSessionProxy {
        var proxy: _URLSessionProxy
        switch httpCONNECTProxy {
        case .hostPort(let host, let port): proxy = _URLSessionProxy(httpCONNECTHost: host.name, port: Int(port.rawValue))
        }
        proxy.allowFailover = allowFailover
        proxy.excludedDomains = excludedDomains
        proxy.matchDomains = matchDomains
        return proxy
    }

    public var debugDescription: String { "HTTP CONNECT \(httpCONNECTProxy.debugDescription)" }
}

extension URLSessionConfiguration {
    public var proxyConfigurations: [ProxyConfiguration] {
        get { _proxies.map(ProxyConfiguration.init) }
        set { _proxies = newValue.map(\.urlSessionProxy) }
    }
}
