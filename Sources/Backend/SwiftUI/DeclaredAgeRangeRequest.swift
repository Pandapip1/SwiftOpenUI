#if canImport(SwiftUI) && canImport(DeclaredAgeRange) && (os(iOS) || os(macOS) || os(visionOS))
import Foundation
import DeclaredAgeRange
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// One Declared Age Range request, for `AgeAssurance` and
/// `SystemParentalControls`.
///
/// The system may answer at once, or show its consent sheet and answer when
/// the person does. It may also never answer: the Simulator, for one, takes
/// the request and neither answers nor shows anything. A request that has
/// shown nothing for `unansweredLimit` is given up and reported as no
/// answer; while the system shows its sheet, the person has all the time
/// they need.
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@MainActor
enum DeclaredAgeRangeRequest {
    /// What the system answered, as far as this backend uses it.
    enum Answer: Sendable, Equatable {
        case declined
        /// The shared range, and whether a parent manages it (parental
        /// controls are on, or a guardian declared the range).
        case sharing(lowerBound: Int?, upperBound: Int?, supervised: Bool)
    }

    static let unansweredLimit: Duration = .seconds(5)
    private static let pollInterval: Duration = .milliseconds(250)

    /// The system's answer for the given age gates, or nil when there is
    /// none: no window to ask in, an error, or no answer and nothing shown.
    static func ask(_ first: Int, _ second: Int?, _ third: Int?) async -> Answer? {
        guard let anchor = Anchor.current() else { return nil }
        return await withCheckedContinuation { continuation in
            let reply = Reply(continuation)
            let request = Task {
                reply.finish((try? await anchor.request(first, second, third)).flatMap(Answer.init))
            }
            Task {
                var quiet: Duration = .zero
                while reply.isPending {
                    try? await Task.sleep(for: pollInterval)
                    quiet = anchor.isShowingSystemUI ? .zero : quiet + pollInterval
                    if quiet >= unansweredLimit {
                        reply.finish(nil)
                        request.cancel()
                    }
                }
            }
        }
    }

    @MainActor
    private final class Reply {
        private var continuation: CheckedContinuation<Answer?, Never>?

        init(_ continuation: CheckedContinuation<Answer?, Never>) {
            self.continuation = continuation
        }

        var isPending: Bool { continuation != nil }

        func finish(_ answer: Answer?) {
            continuation?.resume(returning: answer)
            continuation = nil
        }
    }

    /// Where the system presents its sheet, and whether it shows one.
    @MainActor
    private struct Anchor {
        #if os(macOS)
        let window: NSWindow

        static func current() -> Anchor? {
            guard let app = NSApp, let window = app.keyWindow ?? app.mainWindow ?? app.windows.first else { return nil }
            return Anchor(window: window)
        }

        func request(_ first: Int, _ second: Int?, _ third: Int?) async throws -> AgeRangeService.Response {
            try await AgeRangeService.shared.requestAgeRange(ageGates: first, second, third, in: window)
        }

        var isShowingSystemUI: Bool {
            window.attachedSheet != nil || NSApp.modalWindow != nil || NSApp.keyWindow !== window
        }
        #else
        let presenter: UIViewController

        static func current() -> Anchor? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
            var controller = window?.rootViewController
            while let presented = controller?.presentedViewController { controller = presented }
            return controller.map(Anchor.init(presenter:))
        }

        func request(_ first: Int, _ second: Int?, _ third: Int?) async throws -> AgeRangeService.Response {
            try await AgeRangeService.shared.requestAgeRange(ageGates: first, second, third, in: presenter)
        }

        var isShowingSystemUI: Bool {
            presenter.presentedViewController != nil || presenter.view.window?.isKeyWindow == false
        }
        #endif
    }
}
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
private extension DeclaredAgeRangeRequest.Answer {
    init?(_ response: AgeRangeService.Response) {
        switch response {
        case .declinedSharing:
            self = .declined
        case .sharing(let range):
            self = .sharing(lowerBound: range.lowerBound, upperBound: range.upperBound,
                            supervised: !range.activeParentalControls.isEmpty || range.ageRangeDeclaration == .guardianDeclared)
        @unknown default:
            return nil
        }
    }
}
#endif
