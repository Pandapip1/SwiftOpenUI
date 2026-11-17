#if canImport(SwiftUI)
import SwiftUI

/// Stands in for content that is still loading: a soft rounded block the size
/// of what will replace it (a line of text, a thumbnail, an avatar). Pages
/// draw what they already know at once and these for the rest, so nothing
/// waits on a load before it appears.
public struct LoadingPlaceholder: View {
    private let width: CGFloat?
    private let height: CGFloat
    private let cornerRadius: CGFloat

    /// A block `height` points tall, `width` wide (or as wide as offered).
    public init(width: CGFloat? = nil, height: CGFloat, cornerRadius: CGFloat = 6) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(Color.secondary.opacity(0.15))
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .accessibilityLabel("Loading")
    }
}
#endif
