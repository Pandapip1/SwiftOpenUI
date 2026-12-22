import Foundation
import PlatformSupport
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor
public final class WebPage {
    public struct Configuration: Sendable {
        public var loadsSubresources = true
        /// Each configuration gets its own non-persistent store (on GTK, its
        /// own ephemeral WebKit network session), so a page shares no
        /// cookies, storage or cache with any other page and keeps nothing
        /// after it closes. Persistence is an explicit opt-in: set `.default()`.
        public var websiteDataStore: WKWebsiteDataStore = .nonPersistent()
        public var userContentController = WKUserContentController()
        /// What the page tells sites it is (see `BrowserIdentity`). nil: the
        /// engine's own user agent, or `customUserAgent`. WebKitGTK's own
        /// already identifies as Safari, so `.platformBrowser` keeps it.
        public var identity: BrowserIdentity?
        public init() {}
    }

    public enum NavigationEvent: Hashable, Sendable {
        case startedProvisionalNavigation
        case receivedServerRedirect
        case committed
        case finished
    }

    public enum NavigationError: Error, @unchecked Sendable {
        case failedProvisionalNavigation(any Error)
        case invalidURL
        case pageClosed
        case webContentProcessTerminated
    }

    public struct FrameInfo: Sendable {}

    /// A navigation the page is about to perform.
    public struct NavigationAction {
        public let request: URLRequest
        /// Whether the navigation replaces the page itself rather than a
        /// frame inside it. New-window requests count as main-frame. Where a
        /// backend cannot tell (WebKitGTK names only target frames), it
        /// reports true, so navigation confinement errs towards confining.
        public let isMainFrame: Bool
        @_spi(SwiftOpenUIBackend) public init(request: URLRequest, isMainFrame: Bool = true) {
            self.request = request
            self.isMainFrame = isMainFrame
        }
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

    public private(set) var url: URL?
    /// The store the page keeps its cookies, storage and cache in.
    public var websiteDataStore: WKWebsiteDataStore { configuration.websiteDataStore }
    public private(set) var title = ""
    public private(set) var isLoading = false
    public private(set) var estimatedProgress = 0.0
    public var customUserAgent: String? { didSet { loadedWebView?.customUserAgent = customUserAgent } }

    private let configuration: Configuration
    private let navigationDecider: (any NavigationDeciding)?
    private let navigation = PageNavigation()
    private var loadedWebView: WKWebView?
    private var pendingURL: URL?

    @_spi(SwiftOpenUIBackend) public var _webView: WKWebView {
        if let loadedWebView { return loadedWebView }
        let webConfiguration = WKWebViewConfiguration()
        webConfiguration.websiteDataStore = configuration.websiteDataStore
        webConfiguration.userContentController = configuration.userContentController
        let webView = WKWebView(frame: .zero, configuration: webConfiguration)
        webView.customUserAgent = customUserAgent
        navigation.page = self
        webView.navigationDelegate = navigation
        webView.propertiesChanged = { [weak self, weak webView] in
            guard let self, let webView else { return }
            self.updateProperties(from: webView)
        }
        loadedWebView = webView
        if let pendingURL {
            self.pendingURL = nil
            webView.load(URLRequest(url: pendingURL))
        }
        return webView
    }

    /// `navigationDecider` is retained for the page's lifetime.
    public convenience init(configuration: Configuration = Configuration(),
                            navigationDecider: (any NavigationDeciding)? = nil) {
        self.init(configuration: configuration, initialURL: nil, navigationDecider: navigationDecider)
    }

    /// A page of `kind` with its own new, non-persistent store, in which
    /// `userScripts` run. The same API as on Apple platforms, where pages are
    /// prepared ahead of time; a WebKitGTK view is made when it is first used,
    /// so there is nothing to prepare here.
    public convenience init(prepared kind: Kind, userScripts: [WKUserScript] = [],
                            navigationDecider: (any NavigationDeciding)? = nil) {
        var configuration = Configuration()
        for script in userScripts { configuration.userContentController.addUserScript(script) }
        self.init(configuration: configuration, initialURL: nil, navigationDecider: navigationDecider)
    }

    /// A kind of page an app opens again and again (a sign-in page, say).
    public struct Kind: Hashable, Sendable {
        public let name: String
        public init(_ name: String) { self.name = name }
    }

    /// Keeps one page of `kind` prepared on platforms where making one stalls
    /// the main thread. WebKitGTK makes its view lazily, so this does nothing.
    public static func prepare(_ kind: Kind) {}

    @_spi(SwiftOpenUIBackend)
    public init(configuration: Configuration = Configuration(), initialURL: URL?,
                navigationDecider: (any NavigationDeciding)? = nil) {
        self.configuration = configuration
        self.navigationDecider = navigationDecider
        if case .requested(let requested) = configuration.identity { customUserAgent = requested }
        pendingURL = initialURL
    }

    @discardableResult
    public func load(_ request: URLRequest) -> AsyncThrowingStream<NavigationEvent, any Error> {
        pendingURL = nil
        _webView.load(request)
        return eventsForCurrentNavigation()
    }

    @discardableResult
    public func load(_ url: URL?) -> AsyncThrowingStream<NavigationEvent, any Error> {
        guard let url else {
            return AsyncThrowingStream { $0.finish(throwing: NavigationError.invalidURL) }
        }
        return load(URLRequest(url: url))
    }

    @discardableResult
    public func load(
        html: String,
        baseURL: URL = URL(string: "about:blank")!
    ) -> AsyncThrowingStream<NavigationEvent, any Error> {
        pendingURL = nil
        _webView.loadHTMLString(html, baseURL: baseURL)
        return eventsForCurrentNavigation()
    }

    @discardableResult
    public func reload(fromOrigin: Bool) -> AsyncThrowingStream<NavigationEvent, any Error> {
        if fromOrigin { _webView.reloadFromOrigin() } else { _webView.reload() }
        return eventsForCurrentNavigation()
    }

    public func stopLoading() { loadedWebView?.stopLoading() }

    @discardableResult
    public func callJavaScript(
        _ functionBody: String,
        arguments: [String: Any] = [:],
        in frame: FrameInfo? = nil,
        contentWorld: WKContentWorld? = nil
    ) async throws -> sending Any? {
        try await _webView.callAsyncJavaScript(functionBody, arguments: arguments, contentWorld: contentWorld ?? .page)
    }

    private var observers: [UUID: AsyncThrowingStream<NavigationEvent, any Error>.Continuation] = [:]
    private func eventsForCurrentNavigation() -> AsyncThrowingStream<NavigationEvent, any Error> {
        AsyncThrowingStream { continuation in
            let id = UUID()
            observers[id] = continuation
            continuation.onTermination = { @Sendable [weak self] _ in
                Task { @MainActor in self?.observers.removeValue(forKey: id) }
            }
        }
    }

    fileprivate func navigationEvent(_ event: NavigationEvent, in webView: WKWebView) {
        updateProperties(from: webView)
        isLoading = event != .finished
        for observer in observers.values { observer.yield(event) }
        if event == .finished { finishObservers(throwing: nil) }
    }

    fileprivate func navigationFailed(_ error: any Error, in webView: WKWebView) {
        updateProperties(from: webView)
        isLoading = false
        finishObservers(throwing: error)
    }

    private func finishObservers(throwing error: (any Error)?) {
        for observer in observers.values { observer.finish(throwing: error) }
        observers.removeAll()
    }

    fileprivate func decidePolicy(for action: WKNavigationAction) -> NavigationActionPolicy {
        navigationDecider?.decidePolicy(for: NavigationAction(request: action.request, isMainFrame: action.mayTargetMainFrame)) ?? .allow
    }

    private func updateProperties(from webView: WKWebView) {
        url = webView.url
        title = webView.title ?? ""
        estimatedProgress = webView.estimatedProgress
    }
}

private final class PageNavigation: NSObject, WKNavigationDelegate {
    weak var page: WebPage?

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        decisionHandler(page?.decidePolicy(for: navigationAction) == .cancel ? .cancel : .allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        page?.navigationEvent(.startedProvisionalNavigation, in: webView)
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        page?.navigationEvent(.receivedServerRedirect, in: webView)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        page?.navigationEvent(.committed, in: webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        page?.navigationEvent(.finished, in: webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        page?.navigationFailed(WebPage.NavigationError.failedProvisionalNavigation(error), in: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        page?.navigationFailed(error, in: webView)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        page?.navigationFailed(WebPage.NavigationError.webContentProcessTerminated, in: webView)
    }
}
