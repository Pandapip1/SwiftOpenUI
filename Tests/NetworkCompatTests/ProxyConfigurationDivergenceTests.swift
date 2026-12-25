import Foundation
import Network
import XCTest
import FoundationNetworking

final class ProxyConfigurationDivergenceTests: XCTestCase {
    func testExcludedAndMatchDomainsAreIndependent() throws {
        let port = try XCTUnwrap(NWEndpoint.Port(rawValue: 8_080))
        var proxy = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: port), tlsOptions: nil)
        XCTAssertEqual(proxy.excludedDomains, [])
        proxy.excludedDomains = ["example.com"]
        XCTAssertEqual(proxy.excludedDomains, ["example.com"])
        XCTAssertEqual(proxy.matchDomains, [])
        proxy.matchDomains = [".example.org"]
        XCTAssertEqual(proxy.excludedDomains, ["example.com"])
        XCTAssertEqual(proxy.matchDomains, [".example.org"])

        let configuration = URLSessionConfiguration.ephemeral
        configuration.proxyConfigurations = [proxy]
        XCTAssertEqual(configuration.proxyConfigurations.map(\.excludedDomains), [["example.com"]])
        XCTAssertEqual(configuration.proxyConfigurations.map(\.matchDomains), [[".example.org"]])
    }
}
