// ABOUTME: SwiftUI radial (pie) menu, render only, zero input handling (display-only invariant).
// ABOUTME: A magnifying lens lands first, then the glass ring unfurls around it.
import SwiftUI
import SnipKit

/// An annular sector covering one wedge of the ring.
struct WedgeShape: Shape {
    let index: Int
    let wedgeCount: Int
    let innerRadiusFraction: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * innerRadiusFraction
        let wedge = 360.0 / Double(wedgeCount)
        let centerAngle = -90.0 + Double(index) * wedge   // wedge 0 points straight up
        let start = Angle(degrees: centerAngle - wedge / 2)
        let end = Angle(degrees: centerAngle + wedge / 2)

        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

/// A donut. Filled with `FillStyle(eoFill: true)` so the hub stays a hole.
struct RingShape: Shape {
    let holeFraction: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addEllipse(in: rect)
        let side = rect.width * holeFraction
        path.addEllipse(in: CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2,
                                   width: side, height: side))
        return path
    }
}

/// The glossy dressing over the hub: caustic sheen, opposed edge cues, lit rim. Shared by the live
/// overlay's loupe and the Library's static ring, so the hub reads identically in both places.
struct GlassHubDressing: View {
    let hubSize: CGFloat

    var body: some View {
        ZStack {
            // Caustic: a soft off-centre highlight, like light pooling inside glass.
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.22), .clear],
                                     center: UnitPoint(x: 0.34, y: 0.26),
                                     startRadius: 0, endRadius: hubSize * 0.55))
                .blendMode(.plusLighter)

            Circle()
                .stroke(.black.opacity(0.32), lineWidth: 6)
                .blur(radius: 4)
                .offset(y: -4)
                .mask(Circle())

            Circle()
                .stroke(.white.opacity(0.3), lineWidth: 3)
                .blur(radius: 2.5)
                .offset(y: 4)
                .mask(Circle())

            Circle().strokeBorder(.black.opacity(0.22), lineWidth: 1)
            Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.04)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1.2)
        }
    }
}

/// Hairlines on the boundaries between wedges.
struct SpokesShape: Shape {
    let wedgeCount: Int
    let innerRadiusFraction: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * innerRadiusFraction
        let wedge = 2 * Double.pi / Double(wedgeCount)

        var path = Path()
        for i in 0..<wedgeCount {
            let angle = -Double.pi / 2 + (Double(i) + 0.5) * wedge   // boundary, not center
            let from = CGPoint(x: center.x + inner * cos(angle), y: center.y + inner * sin(angle))
            let to = CGPoint(x: center.x + outer * cos(angle), y: center.y + outer * sin(angle))
            path.move(to: from)
            path.addLine(to: to)
        }
        return path
    }
}

/// The inner arc of one wedge, traced just outside the hub. Stroked, this is the "lit bearing":
/// the selected wedge reads as backlit from behind rather than filled with flat colour.
struct WedgeInnerArc: Shape {
    let index: Int
    let wedgeCount: Int
    let innerRadiusFraction: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let radius = outer * innerRadiusFraction + 1.5
        let wedge = 360.0 / Double(wedgeCount)
        let centerAngle = -90.0 + Double(index) * wedge
        var path = Path()
        // Inset the arc ends a few degrees so the lit bearing never touches its boundary spokes.
        path.addArc(center: center, radius: radius,
                    startAngle: .degrees(centerAngle - wedge / 2 + 3),
                    endAngle: .degrees(centerAngle + wedge / 2 - 3), clockwise: false)
        return path
    }
}

/// The two boundary spokes framing one wedge, lit when that wedge is the active bearing.
struct WedgeBoundarySpokes: Shape {
    let index: Int
    let wedgeCount: Int
    let innerRadiusFraction: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * innerRadiusFraction
        let wedge = 2 * Double.pi / Double(wedgeCount)
        let base = -Double.pi / 2 + Double(index) * wedge
        var path = Path()
        for edge in [base - wedge / 2, base + wedge / 2] {
            path.move(to: CGPoint(x: center.x + inner * cos(edge), y: center.y + inner * sin(edge)))
            path.addLine(to: CGPoint(x: center.x + outer * cos(edge), y: center.y + outer * sin(edge)))
        }
        return path
    }
}

struct RadialMenuView: View {
    var model: RadialViewModel

    static let ringSize: CGFloat = 236
    /// Headroom so the spring's overshoot, the unwinding rotation, and label shadows
    /// are not guillotined by the window bounds.
    static let canvasSize: CGFloat = 320
    /// Hub diameter as a fraction of the ring, and equally the wedge inner-radius fraction.
    static let hubFraction: CGFloat = 0.30

    private var hubSize: CGFloat { Self.ringSize * Self.hubFraction }
    private let labelRadius: CGFloat = 80
    /// Two lines of 12pt text. Shared with the ring editor so both rings wrap identically.
    static let labelBlockHeight: CGFloat = 30
    private var geometry: RadialGeometry {
        RadialGeometry(outerRadius: Self.ringSize / 2, hubRadius: hubSize / 2, labelRadius: labelRadius)
    }

    /// The wedge to light while the pointer is over one.
    private var litIndex: Int? {
        if case let .wedge(index) = model.selection { return index }
        return nil
    }

    // The lens irises in first, then the ring unfurls around it, so the eye gets an anchor.
    // Delays are short: the sequence should read as one quick gesture, not a slideshow.
    private let ringDelay = 0.07
    private let labelDelay = 0.12

    // Snappy springs: response under 300ms, still low-damped enough to overshoot for life.
    private var lensBloom: Animation { .spring(response: 0.24, dampingFraction: 0.6) }
    private var bloom: Animation { .spring(response: 0.26, dampingFraction: 0.64) }
    private var dismiss: Animation { .easeIn(duration: 0.12) }

    /// An exit is not an entrance in reverse: it barely shrinks, and it never un-rotates.
    private var hiddenScale: CGFloat { model.isDismissing ? 0.94 : 0.72 }
    private var hiddenRotation: Double { model.isDismissing ? 0 : -6 }
    private var hiddenLabelScale: CGFloat { model.isDismissing ? 1.0 : 0.55 }
    private var hiddenHubScale: CGFloat { model.isDismissing ? 1.0 : 0.32 }

    var body: some View {
        ZStack {
            Color.clear
            ringGroup
            hubGroup   // a sibling, not a child: a parent's transform would drag it along
        }
        .frame(width: Self.canvasSize, height: Self.canvasSize)
    }

    // MARK: - Ring

    private var ringGroup: some View {
        ZStack {
            // Drop shadow drawn in SwiftUI, so it springs with the ring instead of lagging it.
            // Blurring a plain Shape is safe; blurring the hosted NSVisualEffectView is not.
            RingShape(holeFraction: Self.hubFraction)
                .fill(.black.opacity(0.26), style: FillStyle(eoFill: true))
                .blur(radius: 13)
                .offset(y: 6)

            VisualEffectView(diameter: Self.ringSize, holeFraction: Self.hubFraction)

            // A whisper of tint on the glass only. Labels carry their own contrast via shadow.
            RingShape(holeFraction: Self.hubFraction)
                .fill(.black.opacity(0.16), style: FillStyle(eoFill: true))

            // Specular sheen: light falls from above, like real glass.
            RingShape(holeFraction: Self.hubFraction)
                .fill(LinearGradient(colors: [.white.opacity(0.12), .clear],
                                     startPoint: .top, endPoint: .center),
                      style: FillStyle(eoFill: true))

            calibrationTicks

            SpokesShape(wedgeCount: 8, innerRadiusFraction: Self.hubFraction)
                .stroke(.white.opacity(0.14), lineWidth: 1)

            // The lit bearing: the active wedge reads as backlit, matching the window's dial. The
            // wash is a touch stronger than the window's (0.12): the overlay floats over arbitrary
            // busy content, so the selection needs to read faster while staying backlit, not filled.
            if let index = litIndex {
                WedgeShape(index: index, wedgeCount: 8, innerRadiusFraction: Self.hubFraction)
                    .fill(HUD.signal.opacity(0.20))
                WedgeBoundarySpokes(index: index, wedgeCount: 8, innerRadiusFraction: Self.hubFraction)
                    .stroke(HUD.signal.opacity(0.5), lineWidth: 1)
                WedgeInnerArc(index: index, wedgeCount: 8, innerRadiusFraction: Self.hubFraction)
                    .stroke(HUD.signal.opacity(0.35), lineWidth: 4).blur(radius: 4)
                WedgeInnerArc(index: index, wedgeCount: 8, innerRadiusFraction: Self.hubFraction)
                    .stroke(HUD.signal, lineWidth: 1.5)
                WedgeInnerArc(index: index, wedgeCount: 8, innerRadiusFraction: Self.hubFraction)
                    .stroke(HUD.signalCore, lineWidth: 0.75)
            }

            Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.10)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 1)

            ForEach(0..<8, id: \.self) { index in
                wedgeLabel(index)
            }
        }
        .frame(width: Self.ringSize, height: Self.ringSize)
        .scaleEffect(model.isVisible ? 1.0 : hiddenScale)
        .rotationEffect(.degrees(model.isVisible ? 0 : hiddenRotation))
        .opacity(model.isVisible ? 1.0 : 0.0)
        .animation(model.isVisible ? bloom.delay(ringDelay) : dismiss, value: model.isVisible)
    }

    /// Engraved graduations milled into the bezel, matching the window's dial.
    private var calibrationTicks: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = min(size.width, size.height) / 2
            for i in 0..<32 {   // minor graduations every 11.25 degrees
                let a = -Double.pi / 2 + Double(i) * (2 * Double.pi / 32)
                var p = Path()
                p.move(to: CGPoint(x: c.x + (outer - 5) * cos(a), y: c.y + (outer - 5) * sin(a)))
                p.addLine(to: CGPoint(x: c.x + (outer - 1) * cos(a), y: c.y + (outer - 1) * sin(a)))
                ctx.stroke(p, with: .color(.white.opacity(0.08)), lineWidth: 1)
            }
            for i in 0..<8 {    // major ticks on the wedge boundaries
                let a = -Double.pi / 2 + (Double(i) + 0.5) * (2 * Double.pi / 8)
                var p = Path()
                p.move(to: CGPoint(x: c.x + (outer - 8) * cos(a), y: c.y + (outer - 8) * sin(a)))
                p.addLine(to: CGPoint(x: c.x + (outer - 1) * cos(a), y: c.y + (outer - 1) * sin(a)))
                ctx.stroke(p, with: .color(.white.opacity(0.18)), lineWidth: 1)
            }
        }
        .frame(width: Self.ringSize, height: Self.ringSize)
        .allowsHitTesting(false)
    }

    // MARK: - Lens

    /// A magnifying, barrel-distorted loupe onto the content behind the window, framed by painted
    /// glass cues (an inner shadow on the near edge, a specular on the far, a lit rim, a caustic).
    ///
    /// The loupe self-animates its elastic iris + fade (see BackdropLoupeView); it is NOT scaled by
    /// SwiftUI, because transforming its procedural backdrop re-samples at the end and snaps. The
    /// painted cues scale/fade in SwiftUI alongside it. Where the private API is unavailable the
    /// loupe is a plain see-through hole and the cues still read.
    private var hubGroup: some View {
        ZStack {
            if BackdropLoupeView.isSupported {
                BackdropLoupe(magnification: 1.6, lensDistortion: 0.45, revealed: model.isVisible)
            } else {
                Circle().fill(.white.opacity(0.03))
                    .scaleEffect(model.isVisible ? 1.0 : hiddenHubScale)
                    .opacity(model.isVisible ? 1.0 : 0.0)
                    .animation(model.isVisible ? lensBloom : dismiss, value: model.isVisible)
            }

            hubGlass
            hubReadout
        }
        .frame(width: hubSize, height: hubSize)
    }

    /// The full name of the lit wedge, over the loupe, so a label that wrapped or truncated in its
    /// wedge can still be read before release.
    @ViewBuilder private var hubReadout: some View {
        if let litIndex, let name = model.labels[litIndex] {
            Text(name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .shadow(color: .black.opacity(0.7), radius: 3, y: 1)
                .frame(width: hubSize - 12)
                .transition(.opacity)
        }
    }

    /// The glass dressing over the loupe. Scales and fades with its own elastic spring, timed to
    /// match the loupe's iris.
    private var hubGlass: some View {
        GlassHubDressing(hubSize: hubSize)
            .scaleEffect(model.isVisible ? 1.0 : hiddenHubScale)
            .opacity(model.isVisible ? 1.0 : 0.0)
            .animation(model.isVisible ? lensBloom : dismiss, value: model.isVisible)
    }

    // MARK: - Labels

    @ViewBuilder private func wedgeLabel(_ index: Int) -> some View {
        let angle = Double(index) * .pi / 4          // clockwise from up
        let isSelected = model.selection == .wedge(index)
        let label = model.labels[index]
        // Petals travel outward as the ring opens, but they do not retract on the way out.
        let radius = labelRadius * (model.isVisible ? 1.0 : hiddenLabelScale)

        Text(label ?? "+")
            .font(.system(size: 12, weight: label == nil ? .regular : .semibold))
            .foregroundStyle(labelColor(isSelected: isSelected, isEmpty: label == nil))
            // The ring is translucent, so type carries its own contrast over any background.
            .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
            .shadow(color: HUD.signal.opacity(isSelected ? 0.55 : 0), radius: 8)
            .scaleEffect(isSelected ? 1.06 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: isSelected)
            // A long name wraps to a second line inside a fixed two-line slot, so one-line neighbors
            // sit at the same anchor; past two lines it loses its tail. Size never changes.
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(width: geometry.labelBlockWidth(wedge: index, blockHeight: Self.labelBlockHeight),
                   height: Self.labelBlockHeight)
            .offset(x: radius * sin(angle), y: -radius * cos(angle))
            .opacity(model.isVisible ? 1.0 : 0.0)
            .animation(model.isVisible ? bloom.delay(labelDelay + Double(index) * 0.014) : dismiss,
                       value: model.isVisible)
    }

    private func labelColor(isSelected: Bool, isEmpty: Bool) -> Color {
        if isSelected { return .white }
        if isEmpty { return .white.opacity(0.34) }
        return .white.opacity(0.94)
    }
}
