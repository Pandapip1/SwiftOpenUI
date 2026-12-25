import Foundation
import Glibc

public final class NWListener: @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case setup
        case waiting(NWError)
        case ready
        case failed(NWError)
        case cancelled
    }

    public let parameters: NWParameters
    public var stateUpdateHandler: ((State) -> Void)? {
        get { lock.withLock { stateHandler } }
        set { lock.withLock { stateHandler = newValue } }
    }
    public var newConnectionHandler: ((NWConnection) -> Void)? {
        get { lock.withLock { connectionHandler } }
        set { lock.withLock { connectionHandler = newValue } }
    }
    public var port: NWEndpoint.Port? { lock.withLock { boundPort } }
    public private(set) var state: State {
        get { lock.withLock { currentState } }
        set { lock.withLock { currentState = newValue } }
    }

    private let lock = NSLock()
    private var stateHandler: ((State) -> Void)?
    private var connectionHandler: ((NWConnection) -> Void)?
    private var boundPort: NWEndpoint.Port
    private var currentState = State.setup
    private var queue: DispatchQueue?
    private var source: DispatchSourceRead?

    public init(using parameters: NWParameters, on port: NWEndpoint.Port = .any) throws {
        self.parameters = parameters
        boundPort = port
    }

    public func start(queue: DispatchQueue) {
        lock.withLock { self.queue = queue }
        queue.async { self.listen(on: queue) }
    }

    public func cancel() {
        guard let queue = lock.withLock({ self.queue }) else { return transition(to: .cancelled) }
        queue.async {
            guard self.state != .cancelled else { return }
            self.source?.cancel()
            self.source = nil
            self.transition(to: .cancelled)
        }
    }

    private func listen(on queue: DispatchQueue) {
        guard state == .setup else { return }
        guard newConnectionHandler != nil else { return transition(to: .failed(.posix(.EINVAL))) }
        let descriptor = Socket.stream(family: AF_INET6)
        guard descriptor >= 0 else { return transition(to: .failed(.current())) }
        var off: Int32 = 0
        var on: Int32 = 1
        setsockopt(descriptor, Int32(IPPROTO_IPV6), IPV6_V6ONLY, &off, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in6()
        address.sin6_family = sa_family_t(AF_INET6)
        address.sin6_port = port.map { $0.rawValue.bigEndian } ?? 0
        address.sin6_addr = in6addr_any
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) }
        }
        guard bound == 0, Glibc.listen(descriptor, SOMAXCONN) == 0, Socket.setNonBlocking(descriptor) else {
            let error = NWError.current()
            close(descriptor)
            return transition(to: .failed(error))
        }
        var length = socklen_t(MemoryLayout<sockaddr_in6>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        lock.withLock { boundPort = NWEndpoint.Port(integerLiteral: UInt16(bigEndian: address.sin6_port)) }
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler { [weak self] in self?.accept(from: descriptor, queue: queue) }
        source.setCancelHandler { close(descriptor) }
        self.source = source
        source.resume()
        transition(to: .ready)
    }

    private func accept(from descriptor: Int32, queue: DispatchQueue) {
        while true {
            let client = Glibc.accept(descriptor, nil, nil)
            guard client >= 0 else { return }
            guard Socket.setNonBlocking(client) else {
                close(client)
                continue
            }
            newConnectionHandler?(NWConnection(descriptor: client))
        }
    }

    private func transition(to newState: State) {
        state = newState
        stateUpdateHandler?(newState)
    }
}

enum Socket {
    static func stream(family: Int32) -> Int32 {
        socket(family, Int32(SOCK_STREAM.rawValue), 0)
    }

    static func setNonBlocking(_ descriptor: Int32) -> Bool {
        let flags = fcntl(descriptor, F_GETFL)
        return flags >= 0 && fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) == 0
    }
}
