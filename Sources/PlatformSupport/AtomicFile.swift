import Foundation
import Synchronization
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// The one way persisted state reaches disk. A write either lands whole or
/// leaves the previous state exactly as it was: a full disk (ENOSPC), a
/// crash or a kill part way never leaves a file half written.
///
/// Whole files go to a temporary file beside the target, are synced, and
/// replace it in one rename(2); the directory is synced after, so the rename
/// itself is durable. Append-only logs use `AppendLog`, which cuts a torn
/// append back off before anything else is written.
public enum AtomicFile {
    /// Writes `data` to `url` in one step. `protection`, where the platform
    /// has file protection, is set on the new file before any data is in it.
    public static func write(_ data: Data, to url: URL, protection: FileProtection.Class? = nil) throws {
        try write(to: url, protection: protection) { stream in try stream.append(data) }
    }

    /// Streams a new version of `url`: `body` appends to a temporary file
    /// beside it, which then replaces it in one step. If `body` or any write
    /// fails, the temporary file goes and `url` is untouched.
    public static func write(to url: URL, protection: FileProtection.Class? = nil,
                             _ body: (inout Stream) throws -> Void) throws {
        let temporary = temporaryURL(for: url)
        var stream = try Stream(creating: temporary, protection: protection)
        do {
            try body(&stream)
            try stream.finish()
            try rename(temporary, to: url)
        } catch {
            stream.abandon()
            unlink(temporary.path)
            throw error
        }
        syncDirectory(of: url)
    }

    /// The contents of `url`: nil only when there is no such file. Any other
    /// failure (the device locked before its first unlock, an I/O error)
    /// throws, so a store never takes a file it couldn't read for an empty
    /// one and writes that over it.
    public static func contents(of url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            return nil
        }
    }

    /// Moves `source` to `destination` in one step: a rename on the same
    /// volume; across volumes a synced copy beside the destination renamed
    /// into place, then the source removed. Without `replacing`, an existing
    /// destination is never overwritten (the move fails with `EEXIST`).
    public static func move(_ source: URL, to destination: URL, replacing: Bool) throws {
        // A file someone just wrote is on disk before it is renamed in.
        let file = open(source.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        if file >= 0 {
            var status = stat()
            if fstat(file, &status) == 0, (status.st_mode & S_IFMT) == S_IFREG { _ = try? barrier(file) }
            close(file)
        }
        do {
            try rename(source, to: destination, replacing: replacing)
        } catch let error as POSIXError where error.code == .EXDEV {
            try copyFile(source, to: destination, replacing: replacing)
            try FileManager.default.removeItem(at: source)
        }
        syncDirectory(of: destination)
        syncDirectory(of: source)
    }

    /// Makes what was written through `handle` durable: for files whose
    /// contents another, atomically written file vouches for (a media file
    /// and the metadata listing its complete ranges), synced before that
    /// file is written.
    public static func sync(_ handle: FileHandle) throws {
        try barrier(handle.fileDescriptor)
    }

    /// A file being written for `AtomicFile.write(to:_:)`.
    public struct Stream: ~Copyable {
        fileprivate let descriptor: Int32
        private var closed = false

        fileprivate init(creating url: URL, protection: FileProtection.Class?) throws {
            unlink(url.path)
            let opened = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            guard opened >= 0 else { throw POSIXError.current() }
            if let protection {
                do { try FileProtection.set(protection, for: url) } catch {
                    close(opened)
                    unlink(url.path)
                    throw error
                }
            }
            descriptor = opened
        }

        /// Appends `data`; throws if any of it could not be written.
        public mutating func append(_ data: Data) throws {
            try writeAll(descriptor, data)
        }

        fileprivate mutating func finish() throws {
            try barrier(descriptor)
            closed = true
            guard close(descriptor) == 0 else { throw POSIXError.current() }
        }

        fileprivate mutating func abandon() {
            guard !closed else { return }
            closed = true
            close(descriptor)
        }

        deinit { if !closed { close(descriptor) } }
    }

    // MARK: simulated disk space

    /// Space left on a pretend disk, for tests: inside
    /// `AtomicFile.$simulatedSpace.withValue(_:)`, writes through
    /// `AtomicFile` and `AppendLog` fail with `ENOSPC` once it runs out,
    /// after writing what still fit, as a full disk does.
    public final class SimulatedSpace: Sendable {
        private let remaining: Mutex<Int>
        public init(bytes: Int) { remaining = Mutex(bytes) }

        /// How many of `count` bytes fit; what fits is used up.
        fileprivate func take(_ count: Int) -> Int {
            remaining.withLock { remaining in
                let granted = min(count, remaining)
                remaining -= granted
                return granted
            }
        }
    }

    @TaskLocal public static var simulatedSpace: SimulatedSpace? = nil

    // MARK: system calls

    static func temporaryURL(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).atomic")
    }

    static func writeAll(_ descriptor: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard var pointer = buffer.baseAddress else { return }
            var remaining = buffer.count
            while remaining > 0 {
                var allowed = remaining
                if let space = simulatedSpace {
                    allowed = space.take(remaining)
                    if allowed == 0 { throw POSIXError(.ENOSPC) }
                }
                let written = systemWrite(descriptor, pointer, allowed)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw POSIXError.current()
                }
                pointer += written
                remaining -= written
            }
        }
    }

    /// Orders everything written before it ahead of anything after (a
    /// rename, a later append), so a crash can't leave the later step with
    /// the earlier one missing.
    static func barrier(_ descriptor: Int32) throws {
        #if canImport(Darwin)
        if fcntl(descriptor, F_BARRIERFSYNC) == 0 { return }
        #endif
        guard fsync(descriptor) == 0 else { throw POSIXError.current() }
    }

    static func syncDirectory(of url: URL) {
        let directory = open(url.deletingLastPathComponent().path, O_RDONLY | O_CLOEXEC)
        guard directory >= 0 else { return }
        _ = try? barrier(directory)
        close(directory)
    }

    static func rename(_ source: URL, to destination: URL, replacing: Bool = true) throws {
        if replacing {
            guard systemRename(source.path, destination.path) == 0 else { throw POSIXError.current() }
            return
        }
        #if canImport(Darwin)
        guard renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 else { throw POSIXError.current() }
        #else
        // link(2) fails rather than replace; a directory can't be linked, so
        // it is checked first (nothing else in this process writes there).
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory), isDirectory.boolValue {
            guard access(destination.path, F_OK) != 0 else { throw POSIXError(.EEXIST) }
            guard systemRename(source.path, destination.path) == 0 else { throw POSIXError.current() }
            return
        }
        guard link(source.path, destination.path) == 0 else { throw POSIXError.current() }
        unlink(source.path)
        #endif
    }

    private static func copyFile(_ source: URL, to destination: URL, replacing: Bool) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory) else {
            throw POSIXError(.ENOENT)
        }
        guard !isDirectory.boolValue else {
            // A directory across volumes: each file moved on its own, then
            // the emptied source removed.
            if !FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            } else if !replacing {
                throw POSIXError(.EEXIST)
            }
            for name in try FileManager.default.contentsOfDirectory(atPath: source.path) {
                try move(source.appendingPathComponent(name), to: destination.appendingPathComponent(name),
                         replacing: replacing)
            }
            return
        }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let temporary = temporaryURL(for: destination)
        var stream = try Stream(creating: temporary, protection: FileProtection.current(of: source))
        do {
            while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty { try stream.append(chunk) }
            try stream.finish()
            try rename(temporary, to: destination, replacing: replacing)
        } catch {
            stream.abandon()
            unlink(temporary.path)
            throw error
        }
    }
}

/// An append-only log file (the pending-write queue, the synced cache's
/// partitions). An append lands whole or not at all: a write that fails part
/// way (a full disk) is cut back off at once, so the next append never
/// follows half a record. A crash mid-append can still leave a torn tail;
/// the owner finds it when it reads the file and cuts it with `truncate`.
/// Rewriting the whole log (`replace`) is atomic, as `AtomicFile.write` is.
public final class AppendLog {
    public let url: URL
    private let protection: FileProtection.Class?
    private var descriptor: Int32

    /// Opens the log at `url`, creating it (with `protection`) if missing.
    public init(url: URL, protection: FileProtection.Class? = nil) throws {
        self.url = url
        self.protection = protection
        var created = false
        var opened = open(url.path, O_RDWR | O_CLOEXEC)
        if opened < 0, errno == ENOENT {
            // Created whole, empty, by rename: never half there.
            try AtomicFile.write(Data(), to: url, protection: protection)
            opened = open(url.path, O_RDWR | O_CLOEXEC)
            created = true
        }
        guard opened >= 0 else { throw POSIXError.current() }
        descriptor = opened
        if !created, let protection { try FileProtection.set(protection, for: url) }
    }

    deinit { close(descriptor) }

    /// Everything in the log.
    public func contents() throws -> Data {
        let size = try length()
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { pread(descriptor, $0.baseAddress, size, 0) }
        guard read >= 0 else { throw POSIXError.current() }
        return data.prefix(read)
    }

    /// Appends `data`, durably, or leaves the log exactly as it was.
    public func append(_ data: Data) throws {
        let end = try length()
        do {
            guard lseek(descriptor, off_t(end), SEEK_SET) >= 0 else { throw POSIXError.current() }
            try AtomicFile.writeAll(descriptor, data)
            try AtomicFile.barrier(descriptor)
        } catch {
            try? truncate(to: end)
            throw error
        }
    }

    /// Cuts the log back to its first `length` bytes (a torn tail found on
    /// reading it).
    public func truncate(to length: Int) throws {
        guard ftruncate(descriptor, off_t(length)) == 0 else { throw POSIXError.current() }
        try AtomicFile.barrier(descriptor)
    }

    /// Replaces the whole log with `data` in one step (compaction); the log
    /// stays open on the new file.
    public func replace(with data: Data) throws {
        try AtomicFile.write(data, to: url, protection: protection)
        let reopened = open(url.path, O_RDWR | O_CLOEXEC)
        guard reopened >= 0 else { throw POSIXError.current() }
        close(descriptor)
        descriptor = reopened
    }

    private func length() throws -> Int {
        var status = stat()
        guard fstat(descriptor, &status) == 0 else { throw POSIXError.current() }
        return Int(status.st_size)
    }
}

private func systemWrite(_ descriptor: Int32, _ pointer: UnsafeRawPointer, _ count: Int) -> Int {
    #if canImport(Darwin)
    Darwin.write(descriptor, pointer, count)
    #else
    Glibc.write(descriptor, pointer, count)
    #endif
}

private func systemRename(_ source: String, _ destination: String) -> Int32 {
    #if canImport(Darwin)
    Darwin.rename(source, destination)
    #else
    Glibc.rename(source, destination)
    #endif
}

extension POSIXError {
    static func current() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}
