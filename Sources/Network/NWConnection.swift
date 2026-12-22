import Foundation
import Glibc

public final class NWConnection: @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case setup
        case waiting(NWError)
        case preparing
        case ready
        case failed(NWError)
        case cancelled
    }

    public final class ContentContext: Sendable {
        public static let defaultMessage = ContentContext()
        public let isFinal = true

        private init() {}
    }

    public enum SendCompletion: Sendable {
        case contentProcessed(@Sendable (NWError?) -> Void)
        case idempotent
    }

    public var stateUpdateHandler: ((State) -> Void)? {
        get { lock.withLock { stateHandler } }
        set { lock.withLock { stateHandler = newValue } }
    }
    public private(set) var state: State {
        get { lock.withLock { currentState } }
        set { lock.withLock { currentState = newValue } }
    }

    private let lock = NSLock()
    private let descriptor: Int32
    private var stateHandler: ((State) -> Void)?
    private var currentState = State.setup
    private var queue: DispatchQueue?
    private var readSource: DispatchSourceRead?
    private var writeSource: DispatchSourceWrite?
    private var receives: [Receive] = []
    private var sends: [Send] = []
    private var buffered = Data()
    private var reachedEnd = false
    private var writeSuspended = true
    private var openSources = 0
    private var beforeStart: [() -> Void] = []

    private struct Receive {
        let minimum: Int
        let maximum: Int
        let completion: (Data?, ContentContext?, Bool, NWError?) -> Void
    }

    private struct Send {
        var content: Data
        let completion: SendCompletion
    }

    init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    public func start(queue: DispatchQueue) {
        let waiting = lock.withLock {
            self.queue = queue
            defer { beforeStart.removeAll() }
            return beforeStart
        }
        queue.async {
            guard self.state == .setup else { return }
            self.transition(to: .preparing)
            let reads = DispatchSource.makeReadSource(fileDescriptor: self.descriptor, queue: queue)
            reads.setEventHandler { [weak self] in self?.readAvailable() }
            reads.setCancelHandler { self.sourceCancelled() }
            let writes = DispatchSource.makeWriteSource(fileDescriptor: self.descriptor, queue: queue)
            writes.setEventHandler { [weak self] in self?.writePending() }
            writes.setCancelHandler { self.sourceCancelled() }
            self.openSources = 2
            self.readSource = reads
            self.writeSource = writes
            reads.resume()
            self.transition(to: .ready)
            for work in waiting { work() }
        }
    }

    public func receive(minimumIncompleteLength: Int, maximumLength: Int,
                        completion: @escaping (Data?, ContentContext?, Bool, NWError?) -> Void) {
        enqueue {
            self.receives.append(Receive(minimum: minimumIncompleteLength, maximum: maximumLength, completion: completion))
            self.deliverReceives()
        }
    }

    public func send(content: Data?, completion: SendCompletion) {
        enqueue {
            self.sends.append(Send(content: content ?? Data(), completion: completion))
            self.writePending()
        }
    }

    public func cancel() {
        let started = lock.withLock { queue != nil }
        guard started else {
            close(descriptor)
            return transition(to: .cancelled)
        }
        enqueue {
            guard self.state != .cancelled else { return }
            if self.openSources == 0 { close(self.descriptor) }
            self.readSource?.cancel()
            self.writeSource?.cancel()
            if self.writeSuspended { self.writeSource?.resume() }
            self.readSource = nil
            self.writeSource = nil
            self.transition(to: .cancelled)
        }
    }

    private func sourceCancelled() {
        openSources -= 1
        if openSources == 0, state == .cancelled { close(descriptor) }
    }

    private func enqueue(_ work: @escaping () -> Void) {
        let queue = lock.withLock { () -> DispatchQueue? in
            if queue == nil { beforeStart.append(work) }
            return queue
        }
        queue?.async(execute: work)
    }

    private func readAvailable() {
        var chunk = [UInt8](repeating: 0, count: Self.readSize)
        let count = read(descriptor, &chunk, chunk.count)
        if count > 0 { buffered.append(chunk, count: count) }
        else if count == 0 {
            reachedEnd = true
            readSource?.cancel()
        }
        else if errno != EAGAIN { return fail(.current()) }
        deliverReceives()
    }

    private func deliverReceives() {
        guard state == .ready else { return }
        while let next = receives.first, buffered.count >= next.minimum || reachedEnd {
            receives.removeFirst()
            if buffered.isEmpty {
                next.completion(nil, .defaultMessage, true, nil)
                continue
            }
            let length = min(next.maximum, buffered.count)
            let data = buffered.prefix(length)
            buffered.removeFirst(length)
            next.completion(Data(data), .defaultMessage, reachedEnd && buffered.isEmpty, nil)
        }
    }

    private func writePending() {
        guard state == .ready else { return }
        while var next = sends.first {
            let written = next.content.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
            if written < 0 {
                guard errno == EAGAIN else { return fail(.current()) }
                if writeSuspended { writeSource?.resume(); writeSuspended = false }
                return
            }
            next.content.removeFirst(written)
            guard next.content.isEmpty else {
                sends[0] = next
                continue
            }
            sends.removeFirst()
            if case .contentProcessed(let completion) = next.completion { completion(nil) }
        }
        if !writeSuspended { writeSource?.suspend(); writeSuspended = true }
    }

    private func fail(_ error: NWError) {
        for receive in receives { receive.completion(nil, nil, false, error) }
        receives.removeAll()
        for send in sends { if case .contentProcessed(let completion) = send.completion { completion(error) } }
        sends.removeAll()
        transition(to: .failed(error))
    }

    private func transition(to newState: State) {
        state = newState
        stateUpdateHandler?(newState)
    }

    private static let readSize = 65_536
}
