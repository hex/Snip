// ABOUTME: Recognizes a four-finger double tap in a stream of trackpad finger counts.
// ABOUTME: Pure and clock-free (times are fed in), so the app can test it with recorded frames.
import Foundation

/// A tap is: the count reaches `fingers`, then every finger lifts within `maxTapDuration`. Two taps
/// whose lifts are within `maxInterval` fire once. Fingers land and lift in a ramp (1, 3, 4, 3, 1, 0),
/// so only "reached the count" and "all lifted" matter; intermediate values are ignored.
public struct TapDetector {
    private let fingers: Int
    private let maxTapDuration: TimeInterval
    private let maxInterval: TimeInterval

    /// When the current contact first reached `fingers`; nil while it has not (or nothing is down).
    private var reachedAt: TimeInterval?
    /// The lift time of a completed first tap that is waiting for its partner.
    private var pendingTapEnd: TimeInterval?
    private var lastCount = 0

    public init(fingers: Int = 4, maxTapDuration: TimeInterval = 0.25, maxInterval: TimeInterval = 0.45) {
        self.fingers = fingers
        self.maxTapDuration = maxTapDuration
        self.maxInterval = maxInterval
    }

    /// Feed one contact frame. Returns true on the frame that completes a double tap.
    public mutating func feed(fingerCount count: Int, at time: TimeInterval) -> Bool {
        defer { lastCount = count }
        if count >= fingers, reachedAt == nil { reachedAt = time }
        // Only a transition to zero is a lift; idle zero frames must not disturb a pending tap.
        guard count == 0, lastCount > 0 else { return false }
        let reached = reachedAt
        reachedAt = nil
        // A lift that never reached the count (a one-finger tap) or held too long (a rest, a swipe)
        // is not a tap and breaks any pair in progress.
        guard let reached, time - reached <= maxTapDuration else { pendingTapEnd = nil; return false }
        if let pending = pendingTapEnd, time - pending <= maxInterval {
            pendingTapEnd = nil   // reset so a triple tap fires once
            return true
        }
        pendingTapEnd = time
        return false
    }
}
