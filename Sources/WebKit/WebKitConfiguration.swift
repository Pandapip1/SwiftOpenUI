import CWebKitGTK
import Foundation
import Network
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class WKHTTPCookieStore: @unchecked Sendable {
    private let session: OpaquePointer

    init(session: OpaquePointer) { self.session = session }

    public func getAllCookies(_ completionHandler: @escaping @MainActor @Sendable ([HTTPCookie]) -> Void) {
        let read = Unmanaged.passRetained(CookieRead(completionHandler))
        swift_openui_wk_session_get_cookies(session, { name, value, domain, done, context in
            guard let context else { return }
            let read = Unmanaged<CookieRead>.fromOpaque(context)
            if done != 0 {
                let state = read.takeRetainedValue()
                MainActor.assumeIsolated { state.completion(state.cookies) }
            } else if let name, let value, let domain {
                read.takeUnretainedValue().append(name: String(cString: name), value: String(cString: value), domain: String(cString: domain))
            }
        }, read.toOpaque())
    }

    public func allCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            getAllCookies { continuation.resume(returning: $0) }
        }
    }
}

nonisolated private final class CookieRead: @unchecked Sendable {
    let completion: @MainActor @Sendable ([HTTPCookie]) -> Void
    private(set) var cookies: [HTTPCookie] = []

    init(_ completion: @escaping @MainActor @Sendable ([HTTPCookie]) -> Void) { self.completion = completion }

    func append(name: String, value: String, domain: String) {
        guard let cookie = HTTPCookie(properties: [.name: name, .value: value, .domain: domain, .path: "/"]) else { return }
        cookies.append(cookie)
    }
}

public final class WKWebsiteDataStore: @unchecked Sendable {
    public let httpCookieStore: WKHTTPCookieStore
    public let isPersistent: Bool
    public var identifier: UUID? { nil }

    let networkSession: OpaquePointer

    private init(isPersistent: Bool) {
        self.isPersistent = isPersistent
        networkSession = isPersistent
            ? OpaquePointer(g_object_ref(gpointer(webkit_network_session_get_default())))
            : webkit_network_session_new_ephemeral()
        httpCookieStore = WKHTTPCookieStore(session: networkSession)
    }

    isolated deinit { g_object_unref(gpointer(networkSession)) }

    public var proxyConfigurations: [ProxyConfiguration] = [] {
        didSet { applyProxyConfigurations() }
    }

    private func applyProxyConfigurations() {
        guard let configuration = proxyConfigurations.first else {
            return swift_openui_wk_session_use_system_proxy(networkSession)
        }
        precondition(proxyConfigurations.count == 1, "WebKitGTK takes one proxy per data store")
        precondition(!configuration.allowFailover, "WebKitGTK cannot fail over from a proxy to a direct connection")
        precondition(configuration.matchDomains.isEmpty, "WebKitGTK cannot limit a proxy to some domains")
        let uri = "http://\(configuration.httpCONNECTProxy.debugDescription)"
        let excluded = (Self.directHosts + configuration.excludedDomains).map { UnsafePointer(strdup($0)) } + [nil]
        defer { for pointer in excluded { free(UnsafeMutablePointer(mutating: pointer)) } }
        swift_openui_wk_session_use_proxy(networkSession, uri, excluded)
    }
    private static let directHosts = ["localhost", "localhost.", "127.0.0.0/8", "::1"]

    public static func `default`() -> WKWebsiteDataStore { WKWebsiteDataStore(isPersistent: true) }
    public static func nonPersistent() -> WKWebsiteDataStore { WKWebsiteDataStore(isPersistent: false) }
}

public enum WKUserScriptInjectionTime: Int, Sendable {
    case atDocumentStart
    case atDocumentEnd
}

public final class WKUserScript: @unchecked Sendable {
    public let source: String
    public let injectionTime: WKUserScriptInjectionTime
    public let isForMainFrameOnly: Bool

    public init(source: String, injectionTime: WKUserScriptInjectionTime, forMainFrameOnly: Bool) {
        self.source = source
        self.injectionTime = injectionTime
        self.isForMainFrameOnly = forMainFrameOnly
    }
}

public final class WKUserContentController: @unchecked Sendable {
    public private(set) var userScripts: [WKUserScript] = []
    let manager: OpaquePointer = webkit_user_content_manager_new()
    private var handlers: [String: ScriptMessageHandlerRegistration] = [:]
    private var contentRuleLists: [WKContentRuleList] = []

    public init() {}

    isolated deinit {
        for name in Array(handlers.keys) { removeScriptMessageHandler(forName: name) }
        g_object_unref(gpointer(manager))
    }

    public func addUserScript(_ userScript: WKUserScript) {
        userScripts.append(userScript)
        let time: WebKitUserScriptInjectionTime = userScript.injectionTime == .atDocumentStart
            ? WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START : WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_END
        swift_openui_wk_manager_add_script(manager, userScript.source, time, userScript.isForMainFrameOnly ? 1 : 0)
    }

    public func removeAllUserScripts() {
        userScripts.removeAll()
        webkit_user_content_manager_remove_all_scripts(manager)
    }

    public func add(_ scriptMessageHandler: any WKScriptMessageHandler, name: String) {
        precondition(handlers[name] == nil, "Attempt to add script message handler with name '\(name)' when one already exists.")
        precondition(webkit_user_content_manager_register_script_message_handler(manager, name, nil) != 0,
                     "WebKitGTK refused script message handler '\(name)'.")
        let registration = ScriptMessageHandlerRegistration(handler: scriptMessageHandler, name: name, controller: self)
        registration.signal = swift_openui_wk_on_script_message(manager, name, { _, value, context in
            guard let context else { return }
            let registration = Unmanaged<ScriptMessageHandlerRegistration>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { registration.deliver(JavaScriptValue(value)) }
        }, Unmanaged.passUnretained(registration).toOpaque())
        handlers[name] = registration
    }

    public func removeScriptMessageHandler(forName name: String) {
        guard let registration = handlers.removeValue(forKey: name) else { return }
        g_signal_handler_disconnect(gpointer(manager), registration.signal)
        webkit_user_content_manager_unregister_script_message_handler(manager, name, nil)
    }

    public func removeAllScriptMessageHandlers() {
        for name in Array(handlers.keys) { removeScriptMessageHandler(forName: name) }
    }

    public func add(_ contentRuleList: WKContentRuleList) {
        contentRuleLists.append(contentRuleList)
        webkit_user_content_manager_add_filter(manager, contentRuleList.filter)
    }

    public func remove(_ contentRuleList: WKContentRuleList) {
        contentRuleLists.removeAll { $0 === contentRuleList }
        webkit_user_content_manager_remove_filter(manager, contentRuleList.filter)
    }

    public func removeAllContentRuleLists() {
        contentRuleLists.removeAll()
        webkit_user_content_manager_remove_all_filters(manager)
    }
}

final class ScriptMessageHandlerRegistration {
    let handler: any WKScriptMessageHandler
    let name: String
    unowned let controller: WKUserContentController
    var signal: gulong = 0

    init(handler: any WKScriptMessageHandler, name: String, controller: WKUserContentController) {
        self.handler = handler
        self.name = name
        self.controller = controller
    }

    func deliver(_ value: JavaScriptValue) {
        handler.userContentController(controller, didReceive: WKScriptMessage(body: value.object, name: name))
    }
}

public final class WKContentWorld: @unchecked Sendable {
    public static let page = WKContentWorld()
    private init() {}
}
