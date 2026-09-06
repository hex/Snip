// ABOUTME: Where a wedge label sits and how it is turned to run along its spoke, and how long it can
// ABOUTME: be before crossing the hub or rim. Pure geometry, shared by the overlay ring and the editor.
import CoreGraphics
import Foundation

public struct RadialGeometry {
    public static let wedgeCount = 8

    public let outerRadius: CGFloat
    public let hubRadius: CGFloat
    public let labelRadius: CGFloat

    public init(outerRadius: CGFloat, hubRadius: CGFloat, labelRadius: CGFloat) {
        self.outerRadius = outerRadius
        self.hubRadius = hubRadius
        self.labelRadius = labelRadius
    }

    // MARK: - Labels along the spoke

    /// How long a label can be when it runs along its spoke, centered on the label point: twice the
    /// shorter of the runs to the hub and to the rim.
    public var spokeLabelLength: CGFloat {
        2 * min(labelRadius - hubRadius, outerRadius - labelRadius)
    }

    /// The rotation that lays a label along its wedge's spoke, reading outward. Text turned past a
    /// quarter turn would be upside-down, so the left half of the ring flips by a half turn and
    /// reads inward instead; every label stays upright.
    public func spokeLabelRotationDegrees(wedge index: Int) -> CGFloat {
        let alongSpoke = CGFloat(index) * 360 / CGFloat(Self.wedgeCount) - 90
        return alongSpoke >= 90 ? alongSpoke - 180 : alongSpoke
    }
}
