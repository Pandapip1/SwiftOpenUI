import Foundation

/// Keeps pages an app opens again and again (sign-in pages) prepared ahead
/// of time, so opening one doesn't stall the main thread. The same API on
/// every backend: here, on platforms with WebKit, it keeps one prepared web
/// view per kind (`PreparedWebViews`); where there are no web pages (tvOS) it
/// does nothing.
@MainActor
public enum WebPagePreparation {
    /// While this answers true (the device is saving energy or running hot),
    /// nothing is prepared ahead of time; pages are still made on demand.
    public static var defersPreparation: @MainActor () -> Bool = { false } {
        didSet { apply() }
    }

    /// Keeps one page of the kind named `kind` prepared (`WebPage(prepared:)`).
    public static func prepare(_ kind: String) {
        prepareKind(kind)
    }
}

#if canImport(WebKit) && (os(macOS) || os(iOS) || os(visionOS))
extension WebPagePreparation {
    fileprivate static func apply() { PreparedWebViews.shared.defersPreparation = defersPreparation }
    fileprivate static func prepareKind(_ kind: String) { WebPage.prepare(WebPage.Kind(kind)) }
}
#else
extension WebPagePreparation {
    fileprivate static func apply() {}
    fileprivate static func prepareKind(_ kind: String) {}
}
#endif
