import Foundation
import Network
import XCTest
#if canImport(Glibc)
import Glibc
#endif

final class NWListenerTests: XCTestCase {
    private static let timeout: TimeInterval = 10
    private let queue = DispatchQueue(label: "NWListenerTests")

    func testListenerWithoutAConnectionHandlerFailsToStart() throws {
        let listener = try NWListener(using: .tcp, on: .any)
        defer { listener.cancel() }
        let failed = expectation(description: "failed")
        listener.stateUpdateHandler = { if case .failed(.posix(.EINVAL)) = $0 { failed.fulfill() } }
        listener.start(queue: queue)
        wait(for: [failed], timeout: Self.timeout)
    }

    func testListenerOnAnyPortBecomesReadyWithAnAssignedPort() throws {
        let listener = try NWListener(using: .tcp, on: .any)
        defer { listener.cancel() }
        listener.newConnectionHandler = { $0.cancel() }
        XCTAssertEqual(listener.port?.rawValue, NWEndpoint.Port.any.rawValue)
        let port = try start(listener)
        XCTAssertNotEqual(port, NWEndpoint.Port.any.rawValue)
        XCTAssertEqual(listener.port?.rawValue, port)
    }

    func testConnectionReceivesBoundedChunksThenCompletesAndSends() throws {
        let listener = try NWListener(using: .tcp, on: .any)
        defer { listener.cancel() }
        let maximumLength = 4
        let received = Recorder()
        let replied = expectation(description: "reply processed")
        listener.newConnectionHandler = { [queue] connection in
            received.record(state: connection.state)
            connection.stateUpdateHandler = { received.record(state: $0) }
            connection.start(queue: queue)
            func receive() {
                connection.receive(minimumIncompleteLength: 1, maximumLength: maximumLength) { data, _, complete, error in
                    received.record(chunk: data, complete: complete, error: error)
                    guard complete || error != nil else { return receive() }
                    connection.send(content: Data("reply".utf8), completion: .contentProcessed { error in
                        XCTAssertNil(error)
                        connection.cancel()
                        replied.fulfill()
                    })
                }
            }
            receive()
        }
        let port = try start(listener)
        let reply = try exchange(host: "127.0.0.1", port: port, sending: "hello world")
        wait(for: [replied], timeout: Self.timeout)
        XCTAssertEqual(reply, "reply")
        XCTAssertEqual(received.text, "hello world")
        XCTAssertTrue(received.chunkSizes.allSatisfy { $0 <= maximumLength && $0 > 0 }, "\(received.chunkSizes)")
        XCTAssertEqual(received.completions.last, true)
        XCTAssertEqual(received.completions.dropLast().filter { $0 }.count, 0)
        XCTAssertTrue(received.errors.isEmpty)
        XCTAssertEqual(received.states.first, "setup")
        XCTAssertTrue(received.states.contains("ready"), "\(received.states)")
        XCTAssertEqual(received.states.last, "cancelled")
    }

    func testListenerOnAnyPortAcceptsIPv6Loopback() throws {
        let listener = try NWListener(using: .tcp, on: .any)
        defer { listener.cancel() }
        listener.newConnectionHandler = { [queue] connection in
            connection.start(queue: queue)
            connection.send(content: Data("six".utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
        let port = try start(listener)
        XCTAssertEqual(try exchange(host: "::1", port: port, sending: nil), "six")
    }

    func testCancelledListenerReportsCancelledAndRefusesConnections() throws {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { $0.cancel() }
        let port = try start(listener)
        let cancelled = expectation(description: "cancelled")
        listener.stateUpdateHandler = { if case .cancelled = $0 { cancelled.fulfill() } }
        listener.cancel()
        wait(for: [cancelled], timeout: Self.timeout)
        XCTAssertThrowsError(try exchange(host: "127.0.0.1", port: port, sending: nil))
    }

    func testListenerOnAPortInUseFails() throws {
        let first = try NWListener(using: .tcp, on: .any)
        defer { first.cancel() }
        first.newConnectionHandler = { $0.cancel() }
        let port = try XCTUnwrap(NWEndpoint.Port(rawValue: try start(first)))
        let second = try NWListener(using: .tcp, on: port)
        defer { second.cancel() }
        second.newConnectionHandler = { $0.cancel() }
        let failed = expectation(description: "failed")
        second.stateUpdateHandler = { if case .failed = $0 { failed.fulfill() } }
        second.start(queue: queue)
        wait(for: [failed], timeout: Self.timeout)
    }

    private func start(_ listener: NWListener) throws -> UInt16 {
        let ready = expectation(description: "ready")
        let states = StateLog()
        listener.stateUpdateHandler = { state in
            states.append("\(state)")
            if case .ready = state { ready.fulfill() }
        }
        listener.start(queue: queue)
        let result = XCTWaiter().wait(for: [ready], timeout: Self.timeout)
        guard result == .completed else { throw StartFailure(states: states.all) }
        return try XCTUnwrap(listener.port?.rawValue)
    }

    private struct StartFailure: Error, CustomStringConvertible {
        let states: [String]
        var description: String { "listener not ready; states: \(states)" }
    }

    private func exchange(host: String, port: UInt16, sending text: String?) throws -> String {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        #if canImport(Glibc)
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #else
        hints.ai_socktype = SOCK_STREAM
        #endif
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &result) == 0, let info = result else { throw POSIXError(.EINVAL) }
        defer { freeaddrinfo(result) }
        let fd = socket(info.pointee.ai_family, info.pointee.ai_socktype, 0)
        defer { close(fd) }
        guard connect(fd, info.pointee.ai_addr, info.pointee.ai_addrlen) == 0 else { throw POSIXError(.ECONNREFUSED) }
        if let text { _ = text.withCString { write(fd, $0, strlen($0)) } }
        shutdown(fd, Int32(SHUT_WR))
        var timeout = timeval(tv_sec: Int(Self.timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var all = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while true {
            let count = read(fd, &buffer, buffer.count)
            guard count > 0 else { break }
            all.append(buffer, count: count)
        }
        return String(decoding: all, as: UTF8.self)
    }
}

private final class StateLog: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [String] = []

    var all: [String] { lock.withLock { states } }

    func append(_ state: String) { lock.withLock { states.append(state) } }
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private(set) var chunkSizes: [Int] = []
    private(set) var completions: [Bool] = []
    private(set) var errors: [NWError] = []
    private(set) var states: [String] = []

    var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }

    func record(chunk: Data?, complete: Bool, error: NWError?) {
        lock.withLock {
            if let chunk {
                data.append(chunk)
                chunkSizes.append(chunk.count)
            }
            completions.append(complete)
            if let error { errors.append(error) }
        }
    }

    func record(state: NWConnection.State) {
        let name: String
        switch state {
        case .setup: name = "setup"
        case .preparing: name = "preparing"
        case .ready: name = "ready"
        case .waiting: name = "waiting"
        case .failed: name = "failed"
        case .cancelled: name = "cancelled"
        @unknown default: name = "unknown"
        }
        lock.withLock { states.append(name) }
    }
}
