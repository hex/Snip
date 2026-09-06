// ABOUTME: How wide a horizontal label block can be inside its wedge before it crosses a spoke, the
// ABOUTME: hub, or the rim. Pure geometry, shared by the overlay ring and the Library's ring editor.
import CoreGraphics
import Foundation

public struct RadialGeometry {
    public static let wedgeCount = 8

    public let outerRadius: CGFloat
    public let hubRadius: CGFloat
    public let labelRadius: CGFloat
    /// The fixed height of a label slot: two lines of the 12pt wedge type. One-line and two-line
    /// names share the slot, so neighbors sit at the same anchor.
    public let labelBlockHeight: CGFloat

    public init(outerRadius: CGFloat, hubRadius: CGFloat, labelRadius: CGFloat, labelBlockHeight: CGFloat = 30) {
        self.outerRadius = outerRadius
        self.hubRadius = hubRadius
        self.labelRadius = labelRadius
        self.labelBlockHeight = labelBlockHeight
    }

    /// The wedge's centre angle, clockwise from up.
    public func angle(wedge index: Int) -> CGFloat {
        CGFloat(index) * 2 * .pi / CGFloat(Self.wedgeCount)
    }

    /// Where a wedge's label sits, for a label ring of the given radius (the overlay shrinks the
    /// radius while the ring is hidden, so it is a parameter, not `labelRadius`).
    public func labelCenter(wedge index: Int, radius: CGFloat) -> CGPoint {
        let angle = angle(wedge: index)
        return CGPoint(x: radius * sin(angle), y: -radius * cos(angle))
    }

    /// The widest horizontal block of `labelBlockHeight`, centered on the wedge's label point, that
    /// stays inside the wedge (between its spokes, outside the hub, inside the rim). Both horizontal
    /// edges of the block are checked and the narrower wins; text is centered on the label point,
    /// so the width is twice the shorter of the leftward and rightward runs.
    public func labelBlockWidth(wedge index: Int) -> CGFloat {
        let center = labelCenter(wedge: index, radius: labelRadius)
        let edges = [center.y - labelBlockHeight / 2, center.y + labelBlockHeight / 2]
        let runs = edges.flatMap { y -> [CGFloat] in
            let p = CGPoint(x: center.x, y: y)
            return [run(from: p, direction: -1, wedge: index), run(from: p, direction: 1, wedge: index)]
        }
        return 2 * (runs.min() ?? 0)
    }

    /// Walks horizontally from `point` in half-point steps until leaving the wedge.
    private func run(from point: CGPoint, direction: CGFloat, wedge index: Int) -> CGFloat {
        let step: CGFloat = 0.5
        var distance: CGFloat = 0
        while contains(CGPoint(x: point.x + direction * (distance + step), y: point.y), wedge: index) {
            distance += step
        }
        return distance
    }

    private func contains(_ p: CGPoint, wedge index: Int) -> Bool {
        let r = hypot(p.x, p.y)
        guard r >= hubRadius, r <= outerRadius else { return false }
        // Angle clockwise from up, normalized to [0, 2π); wedge i spans (i−½)·45° … (i+½)·45°.
        var theta = atan2(p.x, -p.y)
        if theta < 0 { theta += 2 * .pi }
        let wedgeAngle = 2 * .pi / CGFloat(Self.wedgeCount)
        var delta = theta - CGFloat(index) * wedgeAngle
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        return abs(delta) <= wedgeAngle / 2
    }
}
