// ABOUTME: How wide a horizontal label block can be inside its wedge before it crosses a spoke, the
// ABOUTME: hub, or the rim. Pure geometry, shared by the overlay ring and the Library's ring editor.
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

    /// The widest horizontal block of `blockHeight`, centered on the wedge's label point, that stays
    /// inside the wedge (between its spokes, outside the hub, inside the rim). Both horizontal
    /// edges of the block are checked and the narrower wins; text is centered on the label point,
    /// so the width is twice the shorter of the leftward and rightward runs.
    public func labelBlockWidth(wedge index: Int, blockHeight: CGFloat) -> CGFloat {
        let angle = CGFloat(index) * 2 * .pi / CGFloat(Self.wedgeCount)   // clockwise from up
        let center = CGPoint(x: labelRadius * sin(angle), y: -labelRadius * cos(angle))
        let edges = [center.y - blockHeight / 2, center.y + blockHeight / 2]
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
