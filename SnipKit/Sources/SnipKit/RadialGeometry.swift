// ABOUTME: How much horizontal room a wedge label has inside its own wedge, so long labels can be
// ABOUTME: truncated before they cross a spoke or the rim. Pure geometry, shared by ring and editor.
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

    /// The widest centered horizontal run through the wedge's label point that stays inside the
    /// wedge (between its two spokes, outside the hub, inside the rim). Labels are centered on that
    /// point, so the width is twice the shorter of the leftward and rightward runs.
    public func labelWidth(wedge index: Int) -> CGFloat {
        let angle = CGFloat(index) * 2 * .pi / CGFloat(Self.wedgeCount)   // clockwise from up
        let point = CGPoint(x: labelRadius * sin(angle), y: -labelRadius * cos(angle))
        let leftRun = run(from: point, direction: -1, wedge: index)
        let rightRun = run(from: point, direction: 1, wedge: index)
        return 2 * min(leftRun, rightRun)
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
