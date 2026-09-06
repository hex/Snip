// ABOUTME: Tests for TapDetector, the pure four-finger double-tap recognizer.
// ABOUTME: Fixtures are real finger-count transitions recorded from the trackpad spike, not invented.
import XCTest
@testable import SnipKit

final class TapDetectorTests: XCTestCase {
    /// Feeds (count, time) frames and returns the times at which the detector fired.
    private func fires(_ frames: [(Int, TimeInterval)], detector: TapDetector = TapDetector()) -> [TimeInterval] {
        var d = detector
        return frames.compactMap { d.feed(fingerCount: $0.0, at: $0.1) ? $0.1 : nil }
    }

    /// Two taps from the spike: fingers ramp 1,4 then 2,1,0 (72ms of four fingers), then 3,4 then
    /// 3,1,0 (72ms), the lifts 312ms apart. The second lift completes the double tap.
    func testRecordedDoubleTapFiresOnTheSecondLift() {
        let frames: [(Int, TimeInterval)] = [
            (1, 0.169), (4, 0.177), (2, 0.249), (1, 0.257), (0, 0.265),
            (3, 0.497), (4, 0.505), (3, 0.553), (1, 0.569), (0, 0.577),
        ]
        XCTAssertEqual(fires(frames), [0.577])
    }

    /// Four fingers resting 600ms then lifting is not a tap; a real tap right after it is only a
    /// first tap, so nothing fires.
    func testRestThenLiftDoesNotCountAsATap() {
        let frames: [(Int, TimeInterval)] = [
            (4, 0.0), (4, 0.3), (0, 0.61),
            (4, 0.80), (0, 0.87),
        ]
        XCTAssertEqual(fires(frames), [])
    }

    /// Three taps 300ms apart fire exactly once, on the second lift.
    func testTripleTapFiresOnce() {
        let frames: [(Int, TimeInterval)] = [
            (4, 0.00), (0, 0.07),
            (4, 0.30), (0, 0.37),
            (4, 0.60), (0, 0.67),
        ]
        XCTAssertEqual(fires(frames), [0.37])
    }

    /// A one-finger tap between two four-finger taps breaks the pair.
    func testOneFingerTapBetweenBreaksThePair() {
        let frames: [(Int, TimeInterval)] = [
            (4, 0.00), (0, 0.07),
            (1, 0.15), (0, 0.20),
            (4, 0.30), (0, 0.37),
        ]
        XCTAssertEqual(fires(frames), [])
    }

    /// The trackpad keeps sending zero-finger frames while idle; they must not cancel a pending tap.
    func testIdleZeroFramesDoNotCancelAPendingTap() {
        let frames: [(Int, TimeInterval)] = [
            (0, 0.00), (4, 0.10), (0, 0.17), (0, 0.18), (0, 0.19),
            (4, 0.40), (0, 0.47),
        ]
        XCTAssertEqual(fires(frames), [0.47])
    }

    /// Two taps 600ms apart are two single taps.
    func testTapsTooFarApartDoNotFire() {
        let frames: [(Int, TimeInterval)] = [
            (4, 0.00), (0, 0.07),
            (4, 0.60), (0, 0.67),
        ]
        XCTAssertEqual(fires(frames), [])
    }
}
