import Foundation

public enum NWError: Error, Equatable, Sendable, CustomDebugStringConvertible {
    case posix(POSIXErrorCode)

    static func current() -> NWError { .posix(POSIXErrorCode(rawValue: errno) ?? .EIO) }

    public var debugDescription: String {
        switch self {
        case .posix(let code): "POSIXErrorCode(rawValue: \(code.rawValue)): \(String(cString: strerror(code.rawValue)))"
        }
    }
}

public final class NWParameters: Sendable {
    public static let tcp = NWParameters()

    private init() {}
}
