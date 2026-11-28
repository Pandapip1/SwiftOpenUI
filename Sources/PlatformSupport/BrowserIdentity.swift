import Foundation

/// What a web page tells the sites it loads it is (its user agent), kept
/// coherent with the engine that really renders it.
///
/// Every backend renders with WebKit (WKWebView, WebKitGTK). A requested user
/// agent that names another engine or another system, such as Chrome on
/// Android asked of WebKit on an iPhone, contradicts what the page's own
/// scripts can see (`navigator.platform`, touch points, no `window.chrome`),
/// and identity providers refuse to sign in such a page ("This browser or app
/// may not be secure"). A coherent request is kept; an incoherent one is
/// replaced by the engine's own browser, in the form factor requested, so a
/// mobile request still gets mobile sites.
public enum BrowserIdentity: Equatable, Sendable {
    /// The requested user agent, which matches the engine and the system.
    case requested(String)
    /// The engine's own browser (Safari, for WebKit), mobile or desktop.
    case platformBrowser(mobile: Bool)

    /// The system a page runs on.
    public enum Platform: Sendable, CaseIterable {
        case iOS, macOS, visionOS, linux

        public static var current: Platform {
            #if os(iOS)
            .iOS
            #elseif os(macOS)
            .macOS
            #elseif os(visionOS)
            .visionOS
            #else
            .linux
            #endif
        }

        /// Whether its browser is a mobile one.
        public var isMobile: Bool { self == .iOS }
    }

    /// The identity a page asked to present `requested` should present on
    /// `platform`. With no request, the platform's browser as it is.
    public static func coherent(requested: String?, on platform: Platform = .current) -> BrowserIdentity {
        guard let requested, !requested.isEmpty else { return .platformBrowser(mobile: platform.isMobile) }
        let claim = Claim(requested)
        if claim.engine == .webKit, claim.system.map(platform.accepts) ?? false { return .requested(requested) }
        return .platformBrowser(mobile: claim.isMobile)
    }

    /// What a user agent claims to be.
    struct Claim: Equatable {
        enum Engine { case webKit, blink, gecko, unknown }
        enum System { case iOS, macOS, android, windows, linux, chromeOS }

        let engine: Engine
        let system: System?
        let isMobile: Bool

        init(_ userAgent: String) {
            func has(_ token: String) -> Bool { userAgent.contains(token) }
            // Browsers on iOS (Chrome, Firefox, Edge) are WebKit underneath.
            if has("CriOS/") || has("FxiOS/") || has("EdgiOS/") {
                engine = .webKit
            } else if has("Firefox/") {
                engine = .gecko
            } else if has("Chrome/") || has("Chromium/") || has("Edg/") || has("OPR/") {
                engine = .blink
            } else if has("AppleWebKit/") {
                engine = .webKit
            } else {
                engine = .unknown
            }
            if has("Android") {
                system = .android
            } else if has("iPhone") || has("iPad") || has("iPod") {
                system = .iOS
            } else if has("CrOS") {
                system = .chromeOS
            } else if has("Macintosh") || has("Mac OS X") {
                system = .macOS
            } else if has("Windows") {
                system = .windows
            } else if has("Linux") || has("X11") {
                system = .linux
            } else {
                system = nil
            }
            isMobile = has("Mobile") || system == .android || has("iPhone") || has("iPod")
        }
    }
}

extension BrowserIdentity.Platform {
    /// Whether a page here can claim to run on `system`: its own, or for
    /// iPhone, iPad and Vision Pro, the Mac's (their browsers ask for desktop
    /// sites that way).
    func accepts(_ system: BrowserIdentity.Claim.System) -> Bool {
        switch self {
        case .iOS, .visionOS: system == .iOS || system == .macOS
        case .macOS: system == .macOS
        case .linux: system == .linux
        }
    }
}
