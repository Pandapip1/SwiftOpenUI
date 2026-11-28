#if canImport(WebKit) && (os(macOS) || os(iOS) || os(visionOS))
import Foundation
import SwiftUI
import WebKit
import PlatformSupport

/// The SwiftUI WebKit model API, available on older Apple releases through
/// `WKWebView`. Keeping this in SwiftOpenUI lets applications use the same
/// surface as WebKit's newer `WebPage`/`WebView` pair on every supported OS.
@MainActor
public final class WebPage {
    public struct Configuration {
        /// Each configuration gets its own non-persistent store, so a page
        /// shares no cookies, storage or cache with any other page and keeps
        /// nothing after it closes. Persistence is an explicit opt-in: set
        /// `.default()`, or a store deliberately shared between pages.
        public var websiteDataStore: WKWebsiteDataStore = .nonPersistent()
        public var userContentController = WKUserContentController()
        /// What the page tells sites it is (see `BrowserIdentity`). nil: the
        /// embedded web view's own user agent, or `customUserAgent`.
        public var identity: BrowserIdentity?
        public init() {}
    }

    /// A navigation the page is about to perform.
    public struct NavigationAction {
        public let request: URLRequest
        /// Whether the navigation replaces the page itself rather than a
        /// frame inside it (an embedded captcha, an ad). New-window requests
        /// count as main-frame navigations.
        public let isMainFrame: Bool
    }

    public enum NavigationActionPolicy: Sendable {
        case allow
        case cancel
    }

    /// Decides whether a navigation may proceed, including server redirects.
    /// Unlike WebKit's own `WebPage.NavigationDeciding`, the decision is
    /// synchronous: every backend has to answer before the load continues.
    @MainActor
    public protocol NavigationDeciding: AnyObject {
        func decidePolicy(for action: NavigationAction) -> NavigationActionPolicy
    }

    fileprivate let webView: WKWebView
    private let navigationDelegate: NavigationDelegate
    public var url: URL? { webView.url }
    /// The store the page keeps its cookies, storage and cache in.
    public var websiteDataStore: WKWebsiteDataStore { webView.configuration.websiteDataStore }
    public var title: String { webView.title ?? "" }
    public var customUserAgent: String? {
        get { webView.customUserAgent }
        set { webView.customUserAgent = newValue }
    }

    /// `navigationDecider` is retained for the page's lifetime.
    public init(configuration: Configuration = Configuration(),
                navigationDecider: (any NavigationDeciding)? = nil) {
        let native = WKWebViewConfiguration()
        native.websiteDataStore = configuration.websiteDataStore
        native.userContentController = configuration.userContentController
        var userAgent: String?
        switch configuration.identity {
        case .requested(let requested): userAgent = requested
        case .platformBrowser(let mobile): userAgent = Self.presentAsSafari(native, mobile: mobile)
        case nil: break
        }
        webView = WKWebView(frame: .zero, configuration: native)
        webView.customUserAgent = userAgent
        navigationDelegate = NavigationDelegate(navigationDecider)
        webView.navigationDelegate = navigationDelegate
    }

    /// A page of `kind`, prepared ahead of time when one is ready (see
    /// `WebPage.prepare`), otherwise made now. Either way it has its own new,
    /// non-persistent data store, and `userScripts` run in it.
    public init(prepared kind: Kind, userScripts: [WKUserScript] = [],
                navigationDecider: (any NavigationDeciding)? = nil) {
        webView = PreparedWebViews.shared.take(kind)
        for script in userScripts { webView.configuration.userContentController.addUserScript(script) }
        navigationDelegate = NavigationDelegate(navigationDecider)
        webView.navigationDelegate = navigationDelegate
    }

    /// A kind of page an app opens again and again (a sign-in page, say).
    public struct Kind: Hashable, Sendable {
        public let name: String
        public init(_ name: String) { self.name = name }
    }

    /// Keeps one page of `kind` prepared, made while the main thread is idle,
    /// so that opening one doesn't stall the main thread. Prepared pages are
    /// isolated like any other: each is used once and has its own new store.
    public static func prepare(_ kind: Kind) {
        PreparedWebViews.shared.register(kind)
    }

    /// Makes the page identify as Safari does here, mobile or desktop. Returns
    /// a whole user agent where WebKit has no such mode of its own (mobile on
    /// the Mac); otherwise WebKit builds it, with Safari's application name.
    private static func presentAsSafari(_ native: WKWebViewConfiguration, mobile: Bool) -> String? {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        #if os(macOS)
        let version = "\(system.majorVersion >= 26 ? system.majorVersion : system.majorVersion + 3).\(system.minorVersion)"
        guard !mobile else {
            return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) "
                + "Version/\(version) Mobile/15E148 Safari/604.1"
        }
        native.applicationNameForUserAgent = "Version/\(version) Safari/605.1.15"
        #else
        #if os(visionOS)
        let major = system.majorVersion >= 26 ? system.majorVersion : system.majorVersion + 16
        #else
        let major = system.majorVersion
        #endif
        let version = "\(major).\(system.minorVersion)"
        if mobile {
            native.applicationNameForUserAgent = "Version/\(version) Mobile/15E148 Safari/604.1"
        } else {
            native.defaultWebpagePreferences.preferredContentMode = .desktop
            native.applicationNameForUserAgent = "Version/\(version) Safari/605.1.15"
        }
        #endif
        return nil
    }

    public func load(_ url: URL?) {
        guard let url else { return }
        webView.load(URLRequest(url: url))
    }

    public func load(html: String, baseURL: URL = URL(string: "about:blank")!) {
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    public func stopLoading() { webView.stopLoading() }

    /// Runs `functionBody` as the body of an async function in the page and
    /// returns what it returns, awaiting a returned promise. `arguments` are
    /// passed to it by name. Same contract as SwiftUI's `WebPage.callJavaScript`.
    public func callJavaScript(
        _ functionBody: String,
        arguments: [String: Any] = [:]
    ) async throws -> sending Any? {
        // evaluateJavaScript doesn't await promises: an async function's
        // result (a Promise) fails to convert, so every value was lost.
        // callAsyncJavaScript awaits it and passes arguments natively.
        let result = try await webView.callAsyncJavaScript(
            functionBody, arguments: arguments, in: nil, contentWorld: .page
        )
        // Results are JSON-shaped (strings, numbers, arrays, dictionaries,
        // null). Copying through JSON gives the caller a fresh value that
        // shares nothing with the web view.
        let data = try JSONSerialization.data(
            withJSONObject: [result ?? NSNull()], options: [.fragmentsAllowed]
        )
        let copy = (try JSONSerialization.jsonObject(with: data) as? [Any])?.first
        return copy is NSNull ? nil : copy
    }
}

/// Bridges `WKNavigationDelegate` to the page's decider, and keeps the page
/// alive when WebKit ends its content process (memory pressure, a crash):
/// the page reloads instead of staying blank. WebKit calls the delegate on
/// the main thread, and its decision handler is main-actor.
@MainActor
private final class NavigationDelegate: NSObject, WKNavigationDelegate {
    private let decider: (any WebPage.NavigationDeciding)?

    init(_ decider: (any WebPage.NavigationDeciding)?) { self.decider = decider }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let decider else { return decisionHandler(.allow) }
        let action = WebPage.NavigationAction(
            request: navigationAction.request,
            isMainFrame: navigationAction.targetFrame?.isMainFrame ?? true
        )
        switch decider.decidePolicy(for: action) {
        case .allow: decisionHandler(.allow)
        case .cancel: decisionHandler(.cancel)
        }
    }
}

#if os(macOS)
public struct WebView: NSViewRepresentable {
    public let page: WebPage
    public init(_ page: WebPage) { self.page = page }
    public func makeNSView(context: Context) -> WKWebView { page.webView }
    public func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#else
public struct WebView: UIViewRepresentable {
    public let page: WebPage
    public init(_ page: WebPage) { self.page = page }
    public func makeUIView(context: Context) -> WKWebView { page.webView }
    public func updateUIView(_ uiView: WKWebView, context: Context) {}
}
#endif
#endif
