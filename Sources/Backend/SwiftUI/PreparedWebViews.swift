#if canImport(WebKit) && (os(macOS) || os(iOS) || os(visionOS))
import Foundation
import WebKit

/// Web views made ahead of time, while the main thread is idle.
///
/// Creating a `WKWebView` is expensive on the main thread, above all the first
/// one in a process (WebKit starts its processes and registers fonts). Made
/// at the moment a page opens, that cost is a visible stall; made beforehand,
/// it is hidden. A kind is registered with its configuration, and one view of
/// it is kept prepared.
///
/// Isolation is unchanged: every prepared view has its own new, non-persistent
/// website data store, set after the kind's configuration so a kind cannot
/// opt out, and each view is handed out exactly once. Nothing is shared
/// between two uses; the user of a view seeds and exports only what it means
/// to, exactly as with a view made on demand.
@MainActor
public final class PreparedWebViews {
    public static let shared = PreparedWebViews()

    private var configurers: [WebPage.Kind: @MainActor (WKWebViewConfiguration) -> Void] = [:]
    private var prepared: [WebPage.Kind: WKWebView] = [:]
    private var scheduled: Set<WebPage.Kind> = []

    /// Whether preparation should wait (the device is saving energy or running
    /// hot). While it answers true nothing is prepared ahead of time; views
    /// are still made on demand by `take`. The app sets it from its
    /// background-work policy.
    public var defersPreparation: @MainActor () -> Bool = { false }

    /// How long to wait before asking again while preparation is deferred.
    private static let deferredRetry: DispatchTimeInterval = .seconds(30)

    /// How long after a request the main thread is given before a view is made.
    private static let idleDelay: DispatchTimeInterval = .seconds(1)

    /// Registers `kind`, whose views `configure` sets up, and prepares one at
    /// the next idle moment. Registering again replaces the configuration and
    /// discards a view prepared with the old one.
    public func register(_ kind: WebPage.Kind, configure: @escaping @MainActor (WKWebViewConfiguration) -> Void = { _ in }) {
        configurers[kind] = configure
        prepared[kind] = nil
        scheduleIdlePreparation(of: kind)
    }

    /// A new web view of `kind` for one use: the prepared one when there is
    /// one, otherwise one made now. Another is prepared at the next idle
    /// moment. A kind not registered yet is registered with `configure`.
    public func take(_ kind: WebPage.Kind,
                     configure: @escaping @MainActor (WKWebViewConfiguration) -> Void = { _ in }) -> WKWebView {
        if configurers[kind] == nil { configurers[kind] = configure }
        let view = prepared.removeValue(forKey: kind) ?? make(kind)
        scheduleIdlePreparation(of: kind)
        return view
    }

    /// Whether a view of `kind` is ready to be taken; for tests.
    public func isPrepared(_ kind: WebPage.Kind) -> Bool { prepared[kind] != nil }

    /// Makes the view of `kind` now instead of at the next idle moment; for tests.
    public func prepareNow(_ kind: WebPage.Kind) {
        if prepared[kind] == nil { prepared[kind] = make(kind) }
    }

    private func make(_ kind: WebPage.Kind) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configurers[kind]?(configuration)
        // Every view starts empty and nothing it stores outlives it.
        configuration.websiteDataStore = .nonPersistent()
        return WKWebView(frame: .zero, configuration: configuration)
    }

    /// Makes a view once the main run loop is free: after a short delay, and
    /// only in the default run-loop mode, so not during a scroll or a drag.
    private func scheduleIdlePreparation(of kind: WebPage.Kind, after delay: DispatchTimeInterval = PreparedWebViews.idleDelay) {
        guard configurers[kind] != nil, prepared[kind] == nil, scheduled.insert(kind).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            RunLoop.main.perform(inModes: [.default]) {
                MainActor.assumeIsolated {
                    let pool = PreparedWebViews.shared
                    pool.scheduled.remove(kind)
                    guard pool.configurers[kind] != nil, pool.prepared[kind] == nil else { return }
                    guard !pool.defersPreparation() else {
                        pool.scheduleIdlePreparation(of: kind, after: Self.deferredRetry)
                        return
                    }
                    pool.prepared[kind] = pool.make(kind)
                }
            }
        }
    }
}
#endif
