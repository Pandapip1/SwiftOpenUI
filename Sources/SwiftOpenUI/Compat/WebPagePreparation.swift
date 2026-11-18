import Foundation

/// Keeps pages an app opens again and again (sign-in pages) prepared ahead
/// of time, so opening one doesn't stall the main thread. The same API on
/// every backend; WebKitGTK makes a page's view lazily when it is first
/// shown, so here there is nothing to prepare.
@MainActor
public enum WebPagePreparation {
    /// While this answers true (the device is saving energy or running hot),
    /// nothing is prepared ahead of time.
    public static var defersPreparation: @MainActor () -> Bool = { false }

    /// Keeps one page of the kind named `kind` prepared (`WebPage(prepared:)`).
    public static func prepare(_ kind: String) {}
}
