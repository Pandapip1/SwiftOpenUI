import CWebKitGTK
import Foundation

nonisolated public enum WKInactiveSchedulingPolicy: Sendable {
    case throttle
    case none
}

@MainActor
open class WKPreferences {
    public var javaScriptCanOpenWindowsAutomatically = false
    public var inactiveSchedulingPolicy: WKInactiveSchedulingPolicy = .throttle

    public init() {}

    func copy() -> WKPreferences {
        let copy = WKPreferences()
        copy.javaScriptCanOpenWindowsAutomatically = javaScriptCanOpenWindowsAutomatically
        copy.inactiveSchedulingPolicy = inactiveSchedulingPolicy
        return copy
    }
}

nonisolated public struct WKAudiovisualMediaTypes: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let audio = WKAudiovisualMediaTypes(rawValue: 1 << 0)
    public static let video = WKAudiovisualMediaTypes(rawValue: 1 << 1)
    public static let all: WKAudiovisualMediaTypes = [.audio, .video]
}

@MainActor
open class WKWebViewConfiguration {
    public var websiteDataStore: WKWebsiteDataStore = .default()
    public var userContentController = WKUserContentController()
    public var preferences = WKPreferences()
    public var mediaTypesRequiringUserActionForPlayback: WKAudiovisualMediaTypes = .all
    public var allowsAirPlayForMediaPlayback = true
    public var suppressesIncrementalRendering = false
    weak var relatedWebView: WKWebView?

    public init() {}

    func copy() -> WKWebViewConfiguration {
        let copy = WKWebViewConfiguration()
        copy.websiteDataStore = websiteDataStore
        copy.userContentController = userContentController
        copy.preferences = preferences.copy()
        copy.mediaTypesRequiringUserActionForPlayback = mediaTypesRequiringUserActionForPlayback
        copy.allowsAirPlayForMediaPlayback = allowsAirPlayForMediaPlayback
        copy.suppressesIncrementalRendering = suppressesIncrementalRendering
        copy.relatedWebView = relatedWebView
        return copy
    }

    static let hiddenPageTimerThrottling = "HiddenPageDOMTimerThrottlingEnabled"
    static let incrementalRenderingSuppression = "SuppressesIncrementalRendering"

    func makeSettings() -> OpaquePointer {
        let settings: OpaquePointer = webkit_settings_new()
        webkit_settings_set_javascript_can_open_windows_automatically(settings, preferences.javaScriptCanOpenWindowsAutomatically ? 1 : 0)
        Self.set(Self.hiddenPageTimerThrottling, preferences.inactiveSchedulingPolicy == .throttle, in: settings)
        Self.set(Self.incrementalRenderingSuppression, suppressesIncrementalRendering, in: settings)
        return settings
    }

    private static func set(_ feature: String, _ enabled: Bool, in settings: OpaquePointer) {
        precondition(swift_openui_wk_settings_set_feature(settings, feature, enabled ? 1 : 0) != 0,
                     "WebKitGTK has no \(feature) feature")
    }

    func makeWebsitePolicies() -> OpaquePointer {
        let autoplay: WebKitAutoplayPolicy
        if mediaTypesRequiringUserActionForPlayback.contains(.video) { autoplay = WEBKIT_AUTOPLAY_DENY }
        else if mediaTypesRequiringUserActionForPlayback.contains(.audio) { autoplay = WEBKIT_AUTOPLAY_ALLOW_WITHOUT_SOUND }
        else { autoplay = WEBKIT_AUTOPLAY_ALLOW }
        return swift_openui_wk_website_policies_new(autoplay)
    }
}
