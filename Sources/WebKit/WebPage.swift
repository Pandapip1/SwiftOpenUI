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
    public var customUserAgent: String? { didSet { _backend?.setCustomUserAgent(customUserAgent) } }

    private enum PendingLoad { case request(URLRequest), html(String, URL) }
    private var pendingLoad: PendingLoad?
    private let configuration: Configuration
    private let navigationDecider: (any NavigationDeciding)?
    @_spi(SwiftOpenUIBackend) public var _backend: (any _WebPageBackend)? {
        didSet {
            guard let backend = _backend else { return }
            backend.configure(
                persistentDataStore: configuration.websiteDataStore.isPersistent,
                userScripts: configuration.userContentController.scripts
            )
            configuration.websiteDataStore.httpCookieStore.reader = { [weak backend] completion in
                backend?.getAllCookies(completion) ?? completion([])
            }
            _backend?.setCustomUserAgent(customUserAgent)
            if let pendingLoad { perform(pendingLoad) }
        }
    }

    /// `navigationDecider` is retained for the page's lifetime.
    public convenience init(configuration: Configuration = Configuration(),
                            navigationDecider: (any NavigationDeciding)? = nil) {
        self.init(configuration: configuration, initialURL: nil, navigationDecider: navigationDecider)
    }

    @_spi(SwiftOpenUIBackend)
    public init(configuration: Configuration = Configuration(), initialURL: URL?,
                navigationDecider: (any NavigationDeciding)? = nil) {
        self.configuration = configuration
        self.navigationDecider = navigationDecider
        if case .requested(let requested) = configuration.identity { customUserAgent = requested }
        if let initialURL { pendingLoad = .request(URLRequest(url: initialURL)) }
    }

    @discardableResult
    public func load(_ request: URLRequest) -> AsyncThrowingStream<NavigationEvent, any Error> {
        pendingLoad = .request(request)
        perform(.request(request))
        return eventsForCurrentNavigation()
    }

    @discardableResult
    public func load(_ url: URL?) -> AsyncThrowingStream<NavigationEvent, any Error> {
        guard let url else {
            return AsyncThrowingStream { $0.finish(throwing: NavigationError.invalidURL) }
        }
        let request = URLRequest(url: url)
        pendingLoad = .request(request)
        perform(.request(request))
        return eventsForCurrentNavigation()
    }

    @discardableResult
    public func load(
        html: String,
        baseURL: URL = URL(string: "about:blank")!
    ) -> AsyncThrowingStream<NavigationEvent, any Error> {
        pendingLoad = .html(html, baseURL)
        perform(.html(html, baseURL))
        return eventsForCurrentNavigation()
    }

    @discardableResult
    public func reload(fromOrigin: Bool) -> AsyncThrowingStream<NavigationEvent, any Error> {
        _backend?.reload(fromOrigin: fromOrigin)
        return eventsForCurrentNavigation()
    }
    public func stopLoading() { _backend?.stopLoading() }

    @discardableResult
    public func callJavaScript(
        _ functionBody: String,
        arguments: [String: Any] = [:],
        in frame: FrameInfo? = nil,
        contentWorld: WKContentWorld? = nil
    ) async throws -> sending Any? {
        _ = frame; _ = contentWorld
        guard let backend = _backend else { throw NavigationError.pageClosed }
        let names = arguments.keys.sorted()
        let values = try names.map { key -> String in
            let data = try JSONSerialization.data(withJSONObject: [arguments[key] ?? NSNull()])
            let json = String(decoding: data, as: UTF8.self)
            return String(json.dropFirst().dropLast())
        }
        let source = "(async function(\(names.joined(separator: ","))){\(functionBody)})(\(values.joined(separator: ",")))"
        return try await backend.evaluateJavaScript(source)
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

    private func perform(_ load: PendingLoad) {
        guard let backend = _backend else { return }
        switch load {
        case .request(let request): backend.load(request)
        case .html(let html, let baseURL): backend.load(html: html, baseURL: baseURL)
        }
    }

    @_spi(SwiftOpenUIBackend)
    public func _navigationEvent(_ event: NavigationEvent, url: URL?, title: String, progress: Double) {
        _updateProperties(url: url, title: title, progress: progress)
        isLoading = event != .finished
        for observer in observers.values { observer.yield(event) }
        if event == .finished {
            for observer in observers.values { observer.finish() }
            observers.removeAll()
        }
    }


    /// Asks the decider about a navigation. Backends cancel the navigation
    /// when this returns `.cancel`.
    @_spi(SwiftOpenUIBackend)
    public func _decidePolicy(for action: NavigationAction) -> NavigationActionPolicy {
        navigationDecider?.decidePolicy(for: action) ?? .allow
    }

    @_spi(SwiftOpenUIBackend)
    public func _updateProperties(url: URL?, title: String, progress: Double) {
        self.url = url
        self.title = title
        estimatedProgress = progress
    }
}

@_spi(SwiftOpenUIBackend)
@MainActor
public protocol _WebPageBackend: AnyObject {
    func load(_ request: URLRequest)
    func load(html: String, baseURL: URL)
    func setCustomUserAgent(_ userAgent: String?)
    func reload(fromOrigin: Bool)
    func stopLoading()
    func configure(persistentDataStore: Bool, userScripts: [WKUserScript])
    func getAllCookies(_ completion: @escaping ([HTTPCookie]) -> Void)
    func evaluateJavaScript(_ source: String) async throws -> sending Any?
}
