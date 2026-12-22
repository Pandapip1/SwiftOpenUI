import CWebKitGTK
import Foundation

@MainActor
public protocol WKScriptMessageHandler: NSObjectProtocol {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)
}

@MainActor
open class WKScriptMessage {
    public let body: Any
    public let name: String

    init(body: Any?, name: String) {
        self.body = body ?? NSNull()
        self.name = name
    }
}

nonisolated enum JavaScriptValue {
    case undefined
    case value(Any)
    case unsupported

    init(_ value: OpaquePointer?) {
        var json: UnsafeMutablePointer<CChar>?
        var milliseconds = 0.0
        let kind = swift_openui_wk_value_classify(value, &json, &milliseconds)
        defer { g_free(json) }
        self.init(kind: kind, json: json.map { String(cString: $0) }, milliseconds: milliseconds)
    }

    init(kind: SwiftOpenUIWKValueKind, json: String?, milliseconds: Double) {
        switch kind {
        case SWIFT_OPENUI_WK_VALUE_UNDEFINED:
            self = .undefined
        case SWIFT_OPENUI_WK_VALUE_DATE:
            self = .value(Date(timeIntervalSince1970: milliseconds / Self.millisecondsPerSecond))
        case SWIFT_OPENUI_WK_VALUE_JSON:
            guard let json, let object = try? JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed]) else {
                self = .unsupported
                return
            }
            self = .value(object)
        default:
            self = .unsupported
        }
    }

    var object: Any? {
        guard case .value(let object) = self else { return nil }
        return object
    }

    private static let millisecondsPerSecond = 1_000.0
}
