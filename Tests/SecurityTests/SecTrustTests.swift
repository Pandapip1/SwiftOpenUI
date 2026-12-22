import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Security
import XCTest

private struct FixtureGenerationFailed: Error {
    let status: Int32
}

private let generatedFixtures = Result(catching: generateFixtures)

private func generateFixtures() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SecTrustTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let generator = Process()
    generator.executableURL = try executableOnPath("sh")
    generator.arguments = [
        try XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/ServerTrust/generate.sh").path,
        directory.path,
    ]
    generator.standardOutput = FileHandle.nullDevice
    generator.standardError = FileHandle.nullDevice
    try generator.run()
    generator.waitUntilExit()
    guard generator.terminationStatus == 0 else {
        throw FixtureGenerationFailed(status: generator.terminationStatus)
    }
    return directory
}

private func fixtureURL(_ name: String) throws -> URL {
    try generatedFixtures.get().appendingPathComponent("\(name).pem")
}

private func executableOnPath(_ name: String) throws -> URL {
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    let found = path.split(separator: ":")
        .map { URL(fileURLWithPath: String($0)).appendingPathComponent(name) }
        .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    return try XCTUnwrap(found, "\(name) is not on PATH; the SecTrust tests need it to run a local TLS server")
}

private final class TLSTestServer {
    private let process = Process()
    let url: URL

    init(certificate: String) throws {
        let output = Pipe()
        process.executableURL = try executableOnPath("openssl")
        process.arguments = [
            "s_server", "-accept", "0", "-www",
            "-cert", try fixtureURL(certificate).path,
            "-key", try fixtureURL("key").path,
        ]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()

        let acceptPrefix = "ACCEPT "
        var received = ""
        var acceptLine: Substring?
        while acceptLine == nil {
            let chunk = output.fileHandleForReading.availableData
            guard !chunk.isEmpty else { break }
            received += String(decoding: chunk, as: UTF8.self)
            acceptLine = received.split(separator: "\n").first { $0.hasPrefix(acceptPrefix) }
        }
        let line = try XCTUnwrap(acceptLine, "openssl s_server exited before accepting connections: \(received)")
        let port = try XCTUnwrap(line.split(separator: ":").last.flatMap { Int($0) })
        url = try XCTUnwrap(URL(string: "https://localhost:\(port)/"))
    }

    func stop() {
        process.terminate()
        process.waitUntilExit()
    }
}

private struct Evaluation: Sendable {
    let trusted: Bool
    let status: Int?
}

private final class TrustDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Evaluation] = []
    private let overrideTrust: Bool

    init(overrideTrust: Bool) {
        self.overrideTrust = overrideTrust
    }

    var evaluations: [Evaluation] {
        lock.withLock { recorded }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.rejectProtectionSpace, nil)
            return
        }
        var error: CFError?
        let trusted = SecTrustEvaluateWithError(trust, &error)
        lock.withLock { recorded.append(Evaluation(trusted: trusted, status: error.map { CFErrorGetCode($0) })) }
        if overrideTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

private enum Outcome: Equatable {
    case status(Int)
    case error(Int)
}

final class SecTrustTests: XCTestCase {
    private static let httpOK = 200
    private static let httpsPort = 443
    private var previousCertificateFile: String?

    override func setUpWithError() throws {
        previousCertificateFile = ProcessInfo.processInfo.environment["SSL_CERT_FILE"]
        setenv("SSL_CERT_FILE", try fixtureURL("ca").path, 1)
    }

    override func tearDown() {
        if let previousCertificateFile {
            setenv("SSL_CERT_FILE", previousCertificateFile, 1)
        } else {
            unsetenv("SSL_CERT_FILE")
        }
    }

    private func load(_ certificate: String, delegate: TrustDelegate) async throws -> Outcome {
        let server = try TLSTestServer(certificate: certificate)
        defer { server.stop() }
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (_, response) = try await session.data(from: server.url)
            return .status(try XCTUnwrap(response as? HTTPURLResponse).statusCode)
        } catch {
            return .error((error as NSError).code)
        }
    }

    func testTrustedChainEvaluatesAndLoads() async throws {
        let delegate = TrustDelegate(overrideTrust: false)
        let outcome = try await load("localhost", delegate: delegate)
        XCTAssertEqual(outcome, .status(Self.httpOK))
        XCTAssertEqual(delegate.evaluations.map(\.trusted), [true])
        XCTAssertEqual(delegate.evaluations.map(\.status), [nil])
    }

    func testExpiredChainFailsEvaluationAndDefaultHandling() async throws {
        let delegate = TrustDelegate(overrideTrust: false)
        let outcome = try await load("expired", delegate: delegate)
        XCTAssertEqual(outcome, .error(NSURLErrorServerCertificateHasBadDate))
        XCTAssertEqual(delegate.evaluations.map(\.trusted), [false])
        XCTAssertEqual(delegate.evaluations.map(\.status), [Int(errSecCertificateExpired)])
    }

    func testUnknownIssuerFailsEvaluation() async throws {
        let delegate = TrustDelegate(overrideTrust: false)
        let outcome = try await load("untrusted", delegate: delegate)
        XCTAssertEqual(outcome, .error(NSURLErrorServerCertificateUntrusted))
        XCTAssertEqual(delegate.evaluations.map(\.trusted), [false])
        XCTAssertEqual(delegate.evaluations.map(\.status), [Int(errSecCreateChainFailed)])
    }

    func testHostnameMismatchFailsEvaluation() async throws {
        let delegate = TrustDelegate(overrideTrust: false)
        let outcome = try await load("mismatch", delegate: delegate)
        XCTAssertEqual(outcome, .error(NSURLErrorServerCertificateUntrusted))
        XCTAssertEqual(delegate.evaluations.map(\.trusted), [false])
        XCTAssertEqual(delegate.evaluations.map(\.status), [Int(errSecHostNameMismatch)])
    }

    func testWrongUsageFailsEvaluation() async throws {
        let delegate = TrustDelegate(overrideTrust: false)
        let outcome = try await load("client-usage", delegate: delegate)
        XCTAssertEqual(outcome, .error(NSURLErrorServerCertificateUntrusted))
        XCTAssertEqual(delegate.evaluations.map(\.status), [Int(errSecInvalidExtendedKeyUsage)])
    }

    func testOverlongLeafFailsEvaluation() async throws {
        let delegate = TrustDelegate(overrideTrust: false)
        let outcome = try await load("validity-too-long", delegate: delegate)
        XCTAssertEqual(outcome, .error(NSURLErrorServerCertificateUntrusted))
        XCTAssertEqual(delegate.evaluations.map(\.status), [Int(errSecCertificateValidityPeriodTooLong)])
    }

    func testCredentialForTrustOverridesEvaluation() async throws {
        let delegate = TrustDelegate(overrideTrust: true)
        let outcome = try await load("untrusted", delegate: delegate)
        XCTAssertEqual(outcome, .status(Self.httpOK))
        XCTAssertEqual(delegate.evaluations.map(\.trusted), [false])
    }

    func testOtherProtectionSpacesHaveNoServerTrust() {
        let space = URLProtectionSpace(host: "localhost", port: Self.httpsPort, protocol: "https", realm: nil,
                                       authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        XCTAssertNil(space.serverTrust)
    }
}
