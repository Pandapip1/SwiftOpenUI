import Foundation

public enum NWEndpoint: Hashable, Sendable, CustomDebugStringConvertible {
    case hostPort(host: NWEndpoint.Host, port: NWEndpoint.Port)

    public struct Host: Hashable, Sendable, ExpressibleByStringLiteral, CustomDebugStringConvertible {
        package let name: String

        public init(_ name: String) { self.name = name }
        public init(stringLiteral value: String) { name = value }

        public var debugDescription: String { name }

        package var uriAuthority: String { name.contains(":") ? "[\(name)]" : name }
    }

    public struct Port: Hashable, Sendable, RawRepresentable, ExpressibleByIntegerLiteral, CustomDebugStringConvertible {
        public let rawValue: UInt16

        public static let any = Port(integerLiteral: 0)

        public init?(rawValue: UInt16) { self.rawValue = rawValue }
        public init(integerLiteral value: UInt16) { rawValue = value }

        public var debugDescription: String { String(rawValue) }
    }

    public var debugDescription: String {
        switch self {
        case .hostPort(let host, let port): "\(host.uriAuthority):\(port.rawValue)"
        }
    }
}

public enum NWProtocolTLS {
    public final class Options: Sendable {}
}
