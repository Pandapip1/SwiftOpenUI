import Foundation

nonisolated public let WKErrorDomain = "WKErrorDomain"
nonisolated public let WKJavaScriptExceptionMessageErrorKey = "WKJavaScriptExceptionMessage"

nonisolated public struct WKError: Error, Sendable {
    public enum Code: Int, Sendable {
        case unknown = 1
        case webContentProcessTerminated = 2
        case webViewInvalidated = 3
        case javaScriptExceptionOccurred = 4
        case javaScriptResultTypeIsUnsupported = 5
        case contentRuleListStoreCompileFailed = 6
        case contentRuleListStoreLookUpFailed = 7
        case contentRuleListStoreRemoveFailed = 8
        case contentRuleListStoreVersionMismatch = 9
    }

    public let code: Code
    public let userInfo: [String: any Sendable]

    public init(_ code: Code, userInfo: [String: any Sendable] = [:]) {
        self.code = code
        self.userInfo = userInfo
    }

    public static var errorDomain: String { WKErrorDomain }
    public var errorCode: Int { code.rawValue }
    public var errorUserInfo: [String: Any] { userInfo }
}

nonisolated extension WKError: CustomNSError, LocalizedError {
    public var errorDescription: String? {
        switch code {
        case .javaScriptExceptionOccurred: "A JavaScript exception occurred"
        case .javaScriptResultTypeIsUnsupported: "JavaScript execution returned a result of an unsupported type"
        case .contentRuleListStoreCompileFailed: "Compiling a WKContentRuleList failed."
        case .webContentProcessTerminated: "The Web Content process was terminated"
        default: "An unknown error occurred"
        }
    }
}
