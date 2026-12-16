#if canImport(SwiftUI)
import Foundation

/// The platform's answer to "how old is the person using this device?",
/// asked at the moment a decision needs it. Nothing here caches or stores
/// the answer: age changes over time, and the platform is the authority.
/// Same API as the core (GTK, Win32) implementation.
public enum AgeAssurance {
    public enum Answer: Sendable, Equatable {
        /// The age range the platform shared, bounds inclusive and in years.
        /// Either bound can be open. The bounds are no finer than the gates
        /// that were asked for.
        case range(lowerBound: Int?, upperBound: Int?)
        /// The person, or whoever manages their account, chose not to share.
        /// Not an age and not "unavailable": what it means is the app's call.
        case declined
        /// This platform, account or region has no age source right now.
        case unavailable
    }

    /// Asks the platform now. `gates` are the ages the decision cares about
    /// (at most three are used, the smallest first); the platform may show
    /// its own consent UI.
    ///
    /// Apple: Declared Age Range (iOS, iPadOS, visionOS and macOS 26). It can
    /// throw "not available" (some regions, and macOS in practice), or never
    /// answer (the Simulator); both are reported as `.unavailable`
    /// (`DeclaredAgeRangeRequest`).
    @MainActor
    public static func currentAgeRange(gates: [Int]) async -> Answer {
        let sorted = Array(Set(gates.filter { $0 > 0 })).sorted()
        guard let first = sorted.first else { return .unavailable }
        let second = sorted.count > 1 ? sorted[1] : nil
        let third = sorted.count > 2 ? sorted[2] : nil
        #if canImport(DeclaredAgeRange) && (os(iOS) || os(macOS) || os(visionOS))
        guard #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) else { return .unavailable }
        switch await DeclaredAgeRangeRequest.ask(first, second, third) {
        case .declined: return .declined
        case .sharing(let lowerBound, let upperBound, _): return .range(lowerBound: lowerBound, upperBound: upperBound)
        case nil: return .unavailable
        }
        #else
        _ = (first, second, third)
        return .unavailable
        #endif
    }
}
#endif
