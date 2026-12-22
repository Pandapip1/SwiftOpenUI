import Foundation
import Network
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class ProxyConfigurationTests: XCTestCase {
    func testURLSessionConfigurationKeepsItsProxyConfigurations() throws {
        let port = try XCTUnwrap(NWEndpoint.Port(rawValue: 8_080))
        var first = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: port), tlsOptions: nil)
        XCTAssertFalse(first.allowFailover)
        XCTAssertEqual(first.excludedDomains, [])
        XCTAssertEqual(first.matchDomains, [])
        first.excludedDomains = ["example.com"]
        var second = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "proxy.invalid", port: port), tlsOptions: nil)
        second.allowFailover = true
        second.matchDomains = [".example.org"]

        let configuration = URLSessionConfiguration.ephemeral
        configuration.proxyConfigurations = [first, second]
        let kept = configuration.proxyConfigurations
        XCTAssertEqual(kept.map(\.allowFailover), [false, true])
        XCTAssertEqual(kept.map(\.excludedDomains), [["example.com"], []])
        XCTAssertEqual(kept.map(\.matchDomains), [[], [".example.org"]])
        XCTAssertEqual((configuration.copy() as? URLSessionConfiguration)?.proxyConfigurations.count, 2)
    }
}
