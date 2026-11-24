import Foundation

/// Runs work once the frame being built now is on screen. Call it while
/// building that frame (from `onAppear`). Here no display refresh is
/// reachable, so the action runs on the main loop's next turn, after the
/// frame's layout.
@MainActor
public enum FramePresentation {
    public static func afterNextFrame(_ action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { action() } }
    }
}
