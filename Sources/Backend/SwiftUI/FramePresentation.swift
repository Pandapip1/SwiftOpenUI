#if canImport(SwiftUI)
import QuartzCore
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Runs work once the frame being built now is on screen. Call it while
/// building that frame (from `onAppear`): the action runs on the display's
/// next refresh after the frame has been committed, so a slow commit (layout,
/// drawing) delays it as it delays what the user sees.
@MainActor
public enum FramePresentation {
    public static func afterNextFrame(_ action: @escaping @MainActor () -> Void) {
        NextFrame(action).start()
    }
}

@MainActor
private final class NextFrame: NSObject {
    private var action: (@MainActor () -> Void)?

    init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    func start() {
        #if canImport(UIKit)
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        #else
        guard let link = NSScreen.main?.displayLink(target: self, selector: #selector(tick(_:))) else {
            DispatchQueue.main.async { self.fire() }
            return
        }
        #endif
        link.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        link.invalidate()
        fire()
    }

    private func fire() {
        let action = action
        self.action = nil
        action?()
    }
}
#endif
