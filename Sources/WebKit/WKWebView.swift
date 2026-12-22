import CWebKitGTK
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor
open class WKNavigation {
    init() {}
}

@MainActor
open class WKNavigationAction {
    public let request: URLRequest
    public let shouldPerformDownload: Bool
    let mayTargetMainFrame: Bool

    init(request: URLRequest, shouldPerformDownload: Bool, mayTargetMainFrame: Bool) {
        self.request = request
        self.shouldPerformDownload = shouldPerformDownload
        self.mayTargetMainFrame = mayTargetMainFrame
    }

    convenience init(_ action: OpaquePointer?, mayTargetMainFrame: Bool) {
        let uri = swift_openui_wk_navigation_action_uri(action).map { String(cString: $0) }
        self.init(request: WKNavigationAction.makeRequest(uri: uri),
                  shouldPerformDownload: action.map { webkit_navigation_action_get_download_attribute($0) != nil } ?? false,
                  mayTargetMainFrame: mayTargetMainFrame)
    }

    private static func makeRequest(uri: String?) -> URLRequest {
        guard let uri, let url = URL(string: uri) else {
            var request = URLRequest(url: URL(fileURLWithPath: "/"))
            request.url = nil
            return request
        }
        return URLRequest(url: url)
    }
}

nonisolated public enum WKNavigationActionPolicy: Int, Sendable {
    case cancel
    case allow
    case download
}

@MainActor
open class WKNavigationResponse {
    public let canShowMIMEType: Bool

    init(canShowMIMEType: Bool) {
        self.canShowMIMEType = canShowMIMEType
    }
}

nonisolated public enum WKNavigationResponsePolicy: Int, Sendable {
    case cancel
    case allow
    case download
}

@MainActor
open class WKWindowFeatures {
    init() {}
}

@MainActor
public protocol WKNavigationDelegate: NSObjectProtocol {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void)
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void)
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!)
    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!)
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!)
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!)
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error)
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error)
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView)
}

extension WKNavigationDelegate {
    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        decisionHandler(.allow)
    }
    public func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                        decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .cancel)
    }
    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {}
    public func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {}
    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {}
    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {}
    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {}
    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {}
    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {}
}

@MainActor
public protocol WKUIDelegate: NSObjectProtocol {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView?
}

extension WKUIDelegate {
    public func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        nil
    }
}

@MainActor
open class WKWebView {
    public weak var navigationDelegate: (any WKNavigationDelegate)?
    public weak var uiDelegate: (any WKUIDelegate)?
    public var configuration: WKWebViewConfiguration { storedConfiguration.copy() }
    public var url: URL? { webkit_web_view_get_uri(view).flatMap { URL(string: String(cString: $0)) } }
    public var title: String? { webkit_web_view_get_title(view).map { String(cString: $0) } }
    public var isLoading: Bool { webkit_web_view_is_loading(view) != 0 }
    public var estimatedProgress: Double { webkit_web_view_get_estimated_load_progress(view) }
    public var customUserAgent: String? {
        didSet { webkit_settings_set_user_agent(webkit_web_view_get_settings(view), customUserAgent) }
    }
    var propertiesChanged: (() -> Void)?

    let view: UnsafeMutablePointer<WebKitWebView>
    private(set) weak var relatedWebView: WKWebView?
    private let storedConfiguration: WKWebViewConfiguration
    private var signalHandlers: [gulong] = []
    private var requestedNavigation: WKNavigation?
    private var currentNavigation: WKNavigation?
    private var currentNavigationFailed = false

    public init(frame: CGRect, configuration: WKWebViewConfiguration) {
        let configuration = configuration.copy()
        storedConfiguration = configuration
        relatedWebView = configuration.relatedWebView
        configuration.relatedWebView = nil
        let settings = configuration.makeSettings()
        let policies = configuration.makeWebsitePolicies()
        view = swift_openui_wk_web_view_new(
            configuration.websiteDataStore.networkSession, configuration.userContentController.manager,
            settings, policies, relatedWebView?.view
        )
        g_object_unref(gpointer(settings))
        g_object_unref(gpointer(policies))
        g_object_ref_sink(gpointer(view))
        gtk_widget_set_size_request(widget, Int32(frame.width), Int32(frame.height))
        connectSignals()
    }

    isolated deinit {
        for handler in signalHandlers { g_signal_handler_disconnect(gpointer(view), handler) }
        g_object_unref(gpointer(view))
    }

    @_spi(SwiftOpenUIBackend) public var _gtkWidget: OpaquePointer { OpaquePointer(widget) }

    var widget: UnsafeMutablePointer<GtkWidget> {
        UnsafeMutableRawPointer(view).assumingMemoryBound(to: GtkWidget.self)
    }

    @discardableResult
    public func load(_ request: URLRequest) -> WKNavigation? {
        guard let url = request.url else { return nil }
        precondition((request.httpMethod ?? "GET") == "GET" && request.httpBody == nil && request.httpBodyStream == nil,
                     "WebKitGTK loads GET requests without a body only")
        let navigation = WKNavigation()
        requestedNavigation = navigation
        let fields = (request.allHTTPHeaderFields ?? [:]).sorted { $0.key < $1.key }.flatMap { [$0.key, $0.value] }
        withCStrings(fields) { pointers in
            swift_openui_wk_load_request(view, url.absoluteString, pointers, gsize(pointers.count))
        }
        return navigation
    }

    @discardableResult
    public func loadHTMLString(_ string: String, baseURL: URL?) -> WKNavigation? {
        let navigation = WKNavigation()
        requestedNavigation = navigation
        webkit_web_view_load_html(view, string, baseURL?.absoluteString)
        return navigation
    }

    @discardableResult
    public func reload() -> WKNavigation? {
        let navigation = WKNavigation()
        requestedNavigation = navigation
        webkit_web_view_reload(view)
        return navigation
    }

    @discardableResult
    public func reloadFromOrigin() -> WKNavigation? {
        let navigation = WKNavigation()
        requestedNavigation = navigation
        webkit_web_view_reload_bypass_cache(view)
        return navigation
    }

    public func stopLoading() { webkit_web_view_stop_loading(view) }

    public func callAsyncJavaScript(_ functionBody: String, arguments: [String: Any] = [:],
                                    contentWorld: WKContentWorld) async throws -> sending Any? {
        let names = arguments.keys.sorted()
        let values = try names.map { name -> String in
            let data = try JSONSerialization.data(withJSONObject: [arguments[name] ?? NSNull()])
            return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
        }
        let body = "return await (async function(\(names.joined(separator: ","))) {\n\(functionBody)\n})(\(values.joined(separator: ",")));"
        return try await withCheckedThrowingContinuation { continuation in
            let call = Unmanaged.passRetained(AsyncCall(continuation))
            swift_openui_wk_call_async(view, body, { kind, json, milliseconds, message, context in
                guard let context else { return }
                let call = Unmanaged<AsyncCall>.fromOpaque(context).takeRetainedValue()
                let message = message.map { String(cString: $0) }
                let json = json.map { String(cString: $0) }
                call.finish(JavaScriptValue(kind: kind, json: json, milliseconds: milliseconds), exception: message)
            }, call.toOpaque())
        }
    }

    public func evaluateJavaScript(_ javaScriptString: String,
                                   completionHandler: (@MainActor @Sendable (Any?, (any Error)?) -> Void)? = nil) {
        let evaluation = Unmanaged.passRetained(Evaluation(completionHandler))
        swift_openui_wk_evaluate(view, javaScriptString, { kind, json, milliseconds, message, context in
            guard let context else { return }
            let evaluation = Unmanaged<Evaluation>.fromOpaque(context).takeRetainedValue()
            let message = message.map { String(cString: $0) }
            let json = json.map { String(cString: $0) }
            MainActor.assumeIsolated {
                evaluation.finish(JavaScriptValue(kind: kind, json: json, milliseconds: milliseconds), exception: message)
            }
        }, evaluation.toOpaque())
    }

    private func connectSignals() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        signalHandlers.append(swift_openui_webkit_on_load_changed(view, { _, event, context in
            guard let context else { return }
            let webView = Unmanaged<WKWebView>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { webView.loadChanged(event) }
        }, context))
        for property in ["notify::uri", "notify::title", "notify::estimated-load-progress", "notify::is-loading"] {
            signalHandlers.append(swift_openui_wk_on_notify(view, property, { _, _, context in
                guard let context else { return }
                let webView = Unmanaged<WKWebView>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { webView.propertiesChanged?() }
            }, context))
        }
        signalHandlers.append(swift_openui_wk_on_load_failed(view, { _, event, uri, error, context in
            guard let context else { return 0 }
            let webView = Unmanaged<WKWebView>.fromOpaque(context).takeUnretainedValue()
            let uri = uri.map { String(cString: $0) }
            let domain = error.map { String(cString: g_quark_to_string($0.pointee.domain)) }
            let code = error.map { Int($0.pointee.code) }
            let message = error.map { String(cString: $0.pointee.message) }
            MainActor.assumeIsolated { webView.loadFailed(event, WKWebView.error(domain: domain, code: code, message: message, uri: uri)) }
            return 1
        }, context))
        signalHandlers.append(swift_openui_webkit_on_decide_policy(view, { _, decision, type, context in
            guard let context, let decision else { return 0 }
            let webView = Unmanaged<WKWebView>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { webView.decide(PendingDecision(decision), type: type) }
            return 1
        }, context))
        signalHandlers.append(swift_openui_wk_on_web_process_terminated(view, { _, _, context in
            guard let context else { return }
            let webView = Unmanaged<WKWebView>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { webView.navigationDelegate?.webViewWebContentProcessDidTerminate(webView) }
        }, context))
        signalHandlers.append(swift_openui_wk_on_create(view, { _, action, context in
            guard let context else { return nil }
            let webView = Unmanaged<WKWebView>.fromOpaque(context).takeUnretainedValue()
            return MainActor.assumeIsolated { webView.createWebView(for: WKNavigationAction(action, mayTargetMainFrame: true)) }
        }, context))
    }

    private func loadChanged(_ event: WebKitLoadEvent) {
        switch event {
        case WEBKIT_LOAD_STARTED:
            currentNavigation = requestedNavigation ?? WKNavigation()
            requestedNavigation = nil
            currentNavigationFailed = false
            navigationDelegate?.webView(self, didStartProvisionalNavigation: currentNavigation)
        case WEBKIT_LOAD_REDIRECTED:
            navigationDelegate?.webView(self, didReceiveServerRedirectForProvisionalNavigation: currentNavigation)
        case WEBKIT_LOAD_COMMITTED:
            navigationDelegate?.webView(self, didCommit: currentNavigation)
        case WEBKIT_LOAD_FINISHED:
            guard !currentNavigationFailed else { return }
            navigationDelegate?.webView(self, didFinish: currentNavigation)
        default:
            break
        }
    }

    private func loadFailed(_ event: WebKitLoadEvent, _ error: NSError) {
        currentNavigationFailed = true
        if event == WEBKIT_LOAD_COMMITTED {
            navigationDelegate?.webView(self, didFail: currentNavigation, withError: error)
        } else {
            navigationDelegate?.webView(self, didFailProvisionalNavigation: currentNavigation, withError: error)
        }
    }

    private func decide(_ decision: PendingDecision, type: WebKitPolicyDecisionType) {
        switch type {
        case WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION, WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION:
            let action = WKNavigationAction(swift_openui_wk_decision_navigation_action(decision.decision),
                                            mayTargetMainFrame: swift_openui_webkit_navigation_decision_is_main_frame(decision.decision, type) != 0)
            guard let navigationDelegate else { return decision.apply(WKNavigationActionPolicy.allow) }
            navigationDelegate.webView(self, decidePolicyFor: action) { policy in decision.apply(policy) }
        case WEBKIT_POLICY_DECISION_TYPE_RESPONSE:
            let response = WKNavigationResponse(canShowMIMEType: swift_openui_wk_response_can_show_mime_type(decision.decision) != 0)
            guard let navigationDelegate else {
                return decision.apply(response.canShowMIMEType ? WKNavigationResponsePolicy.allow : .cancel)
            }
            navigationDelegate.webView(self, decidePolicyFor: response) { policy in decision.apply(policy) }
        default:
            decision.apply(WKNavigationResponsePolicy.allow)
        }
    }

    private func createWebView(for action: WKNavigationAction) -> UnsafeMutablePointer<GtkWidget>? {
        guard let uiDelegate else { return nil }
        let configuration = storedConfiguration.copy()
        configuration.relatedWebView = self
        guard let created = uiDelegate.webView(self, createWebViewWith: configuration, for: action, windowFeatures: WKWindowFeatures()) else {
            return nil
        }
        precondition(created.relatedWebView === self, "Returned WKWebView was not created with the given configuration.")
        return created.widget
    }

    private static func error(domain: String?, code: Int?, message: String?, uri: String?) -> NSError {
        var userInfo: [String: Any] = [:]
        if let uri { userInfo[NSURLErrorFailingURLStringErrorKey] = uri }
        if let message { userInfo[NSLocalizedDescriptionKey] = message }
        return NSError(domain: domain ?? WKErrorDomain, code: code ?? WKError.Code.unknown.rawValue, userInfo: userInfo)
    }
}

private final class PendingDecision {
    let decision: UnsafeMutablePointer<WebKitPolicyDecision>
    private var decided = false

    init(_ decision: UnsafeMutablePointer<WebKitPolicyDecision>) {
        self.decision = decision
        g_object_ref(gpointer(decision))
    }

    isolated deinit {
        precondition(decided, "Completion handler passed to a WKNavigationDelegate decidePolicyFor method was not called")
        g_object_unref(gpointer(decision))
    }

    func apply(_ policy: WKNavigationActionPolicy) {
        switch policy {
        case .cancel: decide(webkit_policy_decision_ignore)
        case .allow: decide(webkit_policy_decision_use)
        case .download: decide(webkit_policy_decision_download)
        }
    }

    func apply(_ policy: WKNavigationResponsePolicy) {
        switch policy {
        case .cancel: decide(webkit_policy_decision_ignore)
        case .allow: decide(webkit_policy_decision_use)
        case .download: decide(webkit_policy_decision_download)
        }
    }

    private func decide(_ operation: (UnsafeMutablePointer<WebKitPolicyDecision>?) -> Void) {
        precondition(!decided, "Completion handler passed to a WKNavigationDelegate decidePolicyFor method was called more than once")
        decided = true
        operation(decision)
    }
}

nonisolated private final class AsyncCall: @unchecked Sendable {
    let continuation: CheckedContinuation<Any?, any Error>

    init(_ continuation: CheckedContinuation<Any?, any Error>) {
        self.continuation = continuation
    }

    func finish(_ value: sending JavaScriptValue, exception: String?) {
        if let exception {
            return continuation.resume(throwing: WKError(.javaScriptExceptionOccurred, userInfo: [
                NSLocalizedFailureReasonErrorKey: exception, WKJavaScriptExceptionMessageErrorKey: exception,
            ]))
        }
        switch value {
        case .undefined: continuation.resume(returning: nil)
        case .value(let object): continuation.resume(returning: object)
        case .unsupported: continuation.resume(throwing: WKError(.javaScriptResultTypeIsUnsupported))
        }
    }
}

private final class Evaluation {
    let completion: (@MainActor @Sendable (Any?, (any Error)?) -> Void)?

    init(_ completion: (@MainActor @Sendable (Any?, (any Error)?) -> Void)?) {
        self.completion = completion
    }

    func finish(_ value: JavaScriptValue, exception: String?) {
        guard let completion else { return }
        if let exception {
            return completion(nil, WKError(.javaScriptExceptionOccurred, userInfo: [
                NSLocalizedFailureReasonErrorKey: exception, WKJavaScriptExceptionMessageErrorKey: exception,
            ]))
        }
        switch value {
        case .undefined: completion(nil, nil)
        case .value(let object): completion(object, nil)
        case .unsupported: completion(nil, WKError(.javaScriptResultTypeIsUnsupported))
        }
    }
}

private func withCStrings<Result>(_ strings: [String], _ body: ([UnsafePointer<CChar>?]) -> Result) -> Result {
    let duplicates = strings.map { UnsafePointer(strdup($0)) }
    defer { for pointer in duplicates { free(UnsafeMutablePointer(mutating: pointer)) } }
    return body(duplicates)
}
