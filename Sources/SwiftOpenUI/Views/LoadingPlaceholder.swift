import Foundation

/// Stands in for content that is still loading: a soft rounded block the size
/// of what will replace it (a line of text, a thumbnail, an avatar). Pages
/// draw what they already know at once and these for the rest, so nothing
/// waits on a load before it appears.
public struct LoadingPlaceholder: View {
    private let width: Double?
    private let height: Double
    private let cornerRadius: Double

    /// A block `height` points tall, `width` wide (or as wide as offered).
    public init(width: Double? = nil, height: Double, cornerRadius: Double = 6) {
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
