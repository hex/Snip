# Four-Finger Double-Tap Trigger Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Open the ring with a four-finger double tap on the trackpad, as a latched session that a click commits and Escape cancels.

**Architecture:** A pure `TapDetector` in SnipKit turns a finger-count stream into double-tap events. A single app file, `TrackpadMonitor`, loads the private MultitouchSupport framework at runtime and feeds the detector. `EventTapEngine` gains a latched session mode; `TriggerBinding` gains a payload-free case; the Trigger settings pane gains a third gesture.

**Tech Stack:** Swift, AppKit, CoreGraphics event taps, SwiftPM tests (`swift test --package-path SnipKit`), xcodegen + xcodebuild.

**Spec:** `docs/superpowers/specs/2026-09-06-trackpad-tap-trigger-design.md`

## Global Constraints

- Deployment target macOS 14.0; do not use 15.0+ API.
- SnipKit stays free of AppKit and of the private framework.
- Build check: `xcodegen generate && xcodebuild -project Snip.xcodeproj -scheme Snip -configuration Debug -derivedDataPath ./DerivedData build 2>&1 | rg -n "error:|BUILD"`
- Tests: `swift test --package-path SnipKit` must stay at zero failures.
- Every new file starts with two `// ABOUTME:` lines. Match the surrounding style (4-space indent, doc comments explain why).
- Commit after every task; never `git add -A`.

---

### Task 1: TapDetector (SnipKit)

**Files:**
- Create: `SnipKit/Sources/SnipKit/TapDetector.swift`
- Test: `SnipKit/Tests/SnipKitTests/TapDetectorTests.swift`

**Interfaces:**
- Produces: `public struct TapDetector { init(fingers: Int = 4, maxTapDuration: TimeInterval = 0.25, maxInterval: TimeInterval = 0.45); mutating func feed(fingerCount: Int, at time: TimeInterval) -> Bool }`

- [ ] **Step 1: Write the failing test (one clean double tap, from the spike log)**

```swift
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
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --package-path SnipKit --filter TapDetectorTests 2>&1 | rg "error:" | head -3`
Expected: compile error, `cannot find 'TapDetector' in scope`

- [ ] **Step 3: Write minimal implementation**

```swift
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
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --package-path SnipKit --filter TapDetectorTests 2>&1 | rg "Executed|failed:"`
Expected: `Executed 1 test, with 0 failures`

- [ ] **Step 5: Add the off-path tests one at a time, running after each**

Append inside the class, then run the filter after each addition:

```swift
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
```

Run: `swift test --package-path SnipKit 2>&1 | rg "Executed .* tests|failed:" | tail -2`
Expected: all green (previous total was 74 tests; now 80).

- [ ] **Step 6: Commit**

```bash
git add SnipKit/Sources/SnipKit/TapDetector.swift SnipKit/Tests/SnipKitTests/TapDetectorTests.swift
git commit -m "feat(SnipKit): TapDetector recognizes a four-finger double tap"
```

---

### Task 2: TriggerBinding.fourFingerDoubleTap (SnipKit)

**Files:**
- Modify: `SnipKit/Sources/SnipKit/TriggerConfig.swift`
- Test: `SnipKit/Tests/SnipKitTests/TriggerConfigTests.swift`, `SnipKit/Tests/SnipKitTests/TriggerRoutingTests.swift`

**Interfaces:**
- Produces: `TriggerBinding.fourFingerDoubleTap` (no payload). Existing accessors return false / nil for it. `TriggerConfig.fourFingerDoubleTapLabel == "Four-Finger Double Tap"`.

- [ ] **Step 1: Write the failing tests**

Append to `TriggerConfigTests`:

```swift
    // MARK: fourFingerDoubleTap — never opened by a mouse or key event

    func testFourFingerDoubleTapNeverOpensFromMouseOrKey() {
        let binding = TriggerBinding.fourFingerDoubleTap
        XCTAssertFalse(binding.mouseDownOpens(button: 2, clickState: 2))
        XCTAssertFalse(binding.keyOpens(code: 49, flags: []))
        XCTAssertFalse(binding.isMouseButton(2))
        XCTAssertFalse(binding.isKeyCode(49))
        XCTAssertNil(binding.keyCode)
        XCTAssertNil(binding.mouseButtonNumber)
    }

    func testFourFingerDoubleTapRoundTripsThroughJSON() throws {
        let config = TriggerConfig(binding: .fourFingerDoubleTap, label: TriggerConfig.fourFingerDoubleTapLabel)
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(TriggerConfig.self, from: data), config)
        XCTAssertEqual(config.label, "Four-Finger Double Tap")
    }
```

Append to `TriggerRoutingTests`:

```swift
    /// The tap is routed like any binding: suppressed where a rule suppresses, global elsewhere.
    func testFourFingerDoubleTapIsSuppressedByARule() {
        let tap = TriggerConfig(binding: .fourFingerDoubleTap, label: TriggerConfig.fourFingerDoubleTapLabel)
        let routing = TriggerRouting(global: tap, rules: ["company.thebrowser.Browser": .suppress])
        XCTAssertNil(routing.config(for: "company.thebrowser.Browser"))
        XCTAssertEqual(routing.config(for: "com.apple.finder")?.binding, .fourFingerDoubleTap)
    }
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `swift test --package-path SnipKit --filter "TriggerConfigTests|TriggerRoutingTests" 2>&1 | rg "error:" | head -3`
Expected: `type 'TriggerBinding' has no member 'fourFingerDoubleTap'`

- [ ] **Step 3: Implement**

In `TriggerConfig.swift`, add the case and update every switch. The enum doc comment gains one sentence.

```swift
/// How the ring is opened. A key chord and a mouse button are both "hold" gestures; a mouse button
/// can also be armed by a double-click whose second press is then held. A four-finger double tap on
/// the trackpad is the one gesture that cannot be held: it opens a latched ring instead.
/// Modelling the cases as one enum makes the illegal combination "double-click a keyboard key"
/// unrepresentable.
public enum TriggerBinding: Codable, Equatable {
    case holdKey(code: Int, modifierRawValue: UInt64)
    case holdMouseButton(Int)
    case doubleClickMouseButton(Int)
    case fourFingerDoubleTap
```

`mouseDownOpens`: add `case .holdKey, .fourFingerDoubleTap: return false` (replace the existing `.holdKey` arm).

`mouseButtonNumber`: change the last arm to `case .holdKey, .fourFingerDoubleTap: return nil`.

`keyOpens`, `isKeyCode`, `isMouseButton`, `keyCode` already use `guard case` and fall through to false / nil; no change.

Add to `TriggerConfig`:

```swift
    /// Display label for the trackpad gesture; it has no key or button to derive a label from.
    public static let fourFingerDoubleTapLabel = "Four-Finger Double Tap"
```

- [ ] **Step 4: Run all SnipKit tests**

Run: `swift test --package-path SnipKit 2>&1 | rg "Executed .* tests|failed:" | tail -2`
Expected: 83 tests, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add SnipKit/Sources/SnipKit/TriggerConfig.swift SnipKit/Tests/SnipKitTests/TriggerConfigTests.swift SnipKit/Tests/SnipKitTests/TriggerRoutingTests.swift
git commit -m "feat(SnipKit): fourFingerDoubleTap trigger binding"
```

---

### Task 3: Latched session in EventTapEngine

**Files:**
- Modify: `Snip/EventTap/EventTapEngine.swift`

**Interfaces:**
- Consumes: `TriggerBinding.fourFingerDoubleTap` (Task 2).
- Produces: `func openLatchedSession()` on `EventTapEngine`, safe to call from main.

No unit test: the engine is AppKit and a live tap. Verification is the build plus Task 6.

- [ ] **Step 1: Extend the event mask**

Around line 69, add left-button events:

```swift
        let mask: CGEventMask =
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue) |
            (1 << CGEventType.otherMouseDragged.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue)
```

- [ ] **Step 2: Add the latched state**

Replace the `OpenTrigger` enum and add two properties:

```swift
    /// Which input currently has the ring open, so mouse and key handling never interfere: a held
    /// mouse button streams `.otherMouseDragged`; a held key streams `.mouseMoved`; a latched ring
    /// (opened by a trackpad tap, nothing held) streams `.mouseMoved` and waits for a click.
    private enum OpenTrigger { case mouse, key, latched }
    private var openTrigger: OpenTrigger?
    /// The commit click of a latched ring is consumed; its mouse-up must be consumed too, or the app
    /// underneath sees an up without a down.
    private var swallowNextLeftUp = false
    private static let escapeKeyCode: Int64 = 53
```

- [ ] **Step 3: Add `openLatchedSession()` after `setPaused`**

```swift
    /// Opens a latched ring under the cursor, if the app in front is armed with the trackpad tap.
    /// Called on main by the trackpad monitor; session state belongs to the tap thread, so the work
    /// hops there. A ring that is already open (by any trigger) ignores the tap.
    func openLatchedSession() {
        guard let tapRunLoop else { return }
        CFRunLoopPerformBlock(tapRunLoop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            guard let self, !self.isOpen, self.armedBinding == .fourFingerDoubleTap,
                  let location = CGEvent(source: nil)?.location else { return }
            self.anchor = location
            self.selection = .none
            self.openTrigger = .latched
            self.heldBinding = .fourFingerDoubleTap
            DispatchQueue.main.async { self.onBloom(self.anchor) }
        }
        CFRunLoopWakeUp(tapRunLoop)
    }
```

- [ ] **Step 4: Handle the latched events**

In `handle`, before the `default:` arm, add:

```swift
        case .mouseMoved where openTrigger == .latched:
            updateSelection(at: event.location)
            return Unmanaged.passUnretained(event)   // never consume: swallowing this freezes the cursor

        case .leftMouseDown where openTrigger == .latched:
            swallowNextLeftUp = true
            commit()
            return nil   // the app underneath never sees the commit click

        case .leftMouseUp where swallowNextLeftUp:
            swallowNextLeftUp = false
            return nil

        case .keyDown where openTrigger == .latched
            && event.getIntegerValueField(.keyboardEventKeycode) == Self.escapeKeyCode:
            closeAndCancel()
            return nil
```

- [ ] **Step 5: Build**

Run: `xcodegen generate && xcodebuild -project Snip.xcodeproj -scheme Snip -configuration Debug -derivedDataPath ./DerivedData build 2>&1 | rg -n "error:|BUILD"`
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 6: Commit**

```bash
git add Snip/EventTap/EventTapEngine.swift
git commit -m "feat: latched ring session for a tap trigger (click commits, Esc cancels)"
```

---

### Task 4: TrackpadMonitor and launch wiring

**Files:**
- Create: `Snip/Trackpad/TrackpadMonitor.swift`
- Modify: `Snip/AppDelegate.swift` (properties near line 44; `applicationDidFinishLaunching`; `startEventTap`)

**Interfaces:**
- Consumes: `TapDetector` (Task 1), `EventTapEngine.openLatchedSession()` (Task 3).
- Produces: `final class TrackpadMonitor { static var isSupported: Bool; init?(); func start(onDoubleTap: @escaping () -> Void); func stop() }`

- [ ] **Step 1: Write the monitor**

```swift
// ABOUTME: Reads raw trackpad contacts through the private MultitouchSupport framework, loaded at
// ABOUTME: runtime, and reports four-finger double taps. The only file in Snip that knows this API.
import Foundation
import SnipKit

/// A finger tap with no click produces no CGEvent, so the event tap cannot see it; contact frames
/// are the only source. Everything here fails soft: if the framework or a symbol is missing, the
/// monitor is unavailable and Snip behaves exactly as it did without it.
final class TrackpadMonitor {
    private typealias DeviceRef = UnsafeMutableRawPointer
    private typealias FrameCallback = @convention(c) (DeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (DeviceRef?, FrameCallback?) -> Void
    private typealias Unregister = @convention(c) (DeviceRef?, FrameCallback?) -> Void
    private typealias Start = @convention(c) (DeviceRef?, Int32) -> Int32
    private typealias Stop = @convention(c) (DeviceRef?) -> Int32

    private static let frameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

    /// Whether the framework loads and exports what we need. Checked once; the Trigger pane hides
    /// the gesture when this is false.
    static let isSupported: Bool = TrackpadMonitor() != nil

    private let createList: CreateList
    private let register: Register
    private let unregister: Unregister
    private let startDevice: Start
    private let stopDevice: Stop
    private var devices: [DeviceRef] = []

    // The C callback cannot capture context, so the running monitor is reached through a static.
    // One monitor exists per process.
    private static var active: TrackpadMonitor?
    private var detector = TapDetector()
    private var onDoubleTap: (() -> Void)?

    init?() {
        guard let handle = dlopen(Self.frameworkPath, RTLD_NOW),
              let create = dlsym(handle, "MTDeviceCreateList"),
              let reg = dlsym(handle, "MTRegisterContactFrameCallback"),
              let unreg = dlsym(handle, "MTUnregisterContactFrameCallback"),
              let start = dlsym(handle, "MTDeviceStart"),
              let stop = dlsym(handle, "MTDeviceStop") else { return nil }
        createList = unsafeBitCast(create, to: CreateList.self)
        register = unsafeBitCast(reg, to: Register.self)
        unregister = unsafeBitCast(unreg, to: Unregister.self)
        startDevice = unsafeBitCast(start, to: Start.self)
        stopDevice = unsafeBitCast(stop, to: Stop.self)
    }

    /// The frame callback runs on the framework's own thread; the double-tap callback is delivered on main.
    func start(onDoubleTap: @escaping () -> Void) {
        guard Self.active == nil, let list = createList()?.takeRetainedValue() else { return }
        self.onDoubleTap = onDoubleTap
        Self.active = self
        for index in 0..<CFArrayGetCount(list) {
            let device = DeviceRef(mutating: CFArrayGetValueAtIndex(list, index))
            devices.append(device)
            register(device, Self.frameCallback)
            _ = startDevice(device, 0)
        }
    }

    func stop() {
        for device in devices {
            unregister(device, Self.frameCallback)
            _ = stopDevice(device)
        }
        devices.removeAll()
        if Self.active === self { Self.active = nil }
    }

    private static let frameCallback: FrameCallback = { _, _, fingerCount, timestamp, _ in
        guard let monitor = active else { return 0 }
        if monitor.detector.feed(fingerCount: Int(fingerCount), at: timestamp) {
            DispatchQueue.main.async { monitor.onDoubleTap?() }
        }
        return 0
    }
}
```

- [ ] **Step 2: Wire it in AppDelegate**

Add a property next to `engine`:

```swift
    private var trackpad: TrackpadMonitor?
```

In `applicationDidFinishLaunching`, right after `startEventTap()`:

```swift
        startTrackpadMonitor()
```

Add after `startEventTap()`:

```swift
    /// Contact frames flow whenever the private framework is available; the engine decides whether a
    /// tap opens anything, by the binding armed for the app in front.
    private func startTrackpadMonitor() {
        guard let monitor = TrackpadMonitor() else { return }
        trackpad = monitor
        monitor.start { [weak self] in self?.engine?.openLatchedSession() }
    }
```

- [ ] **Step 3: Build**

Run: `xcodegen generate && xcodebuild -project Snip.xcodeproj -scheme Snip -configuration Debug -derivedDataPath ./DerivedData build 2>&1 | rg -n "error:|BUILD"`
Expected: `** BUILD SUCCEEDED **`. xcodegen picks up the new `Snip/Trackpad/` directory automatically (`createIntermediateGroups: true`).

- [ ] **Step 4: Commit**

```bash
git add Snip/Trackpad/TrackpadMonitor.swift Snip/AppDelegate.swift
git commit -m "feat: TrackpadMonitor reads contact frames and opens a latched ring on a four-finger double tap"
```

---

### Task 5: Trigger settings and README

**Files:**
- Modify: `Snip/UI/SettingsView.swift` (`Gesture` enum ~line 25, `currentGesture`, `gestureSegments`, `triggerControl`, `footerText`, `setGesture`)
- Modify: `README.md` (the "Three trigger gestures" bullet)

**Interfaces:**
- Consumes: `TriggerBinding.fourFingerDoubleTap`, `TriggerConfig.fourFingerDoubleTapLabel` (Task 2), `TrackpadMonitor.isSupported` (Task 4).

- [ ] **Step 1: Add the gesture**

```swift
    /// The three ways to arm the trigger. A key or a mouse button can be held; only a mouse button
    /// can be double-clicked (with its second press held); the trackpad tap opens a latched ring.
    private enum Gesture: String, CaseIterable, Identifiable {
        case hold = "Hold"
        case doubleClick = "Double-click"
        case fourFingerTap = "Four-finger tap"
        var id: String { rawValue }
    }

    private var currentGesture: Gesture {
        switch model.triggerConfig.binding {
        case .doubleClickMouseButton: return .doubleClick
        case .fourFingerDoubleTap: return .fourFingerTap
        case .holdKey, .holdMouseButton: return .hold
        }
    }

    /// The trackpad gesture needs the private contact-frame API; where it is missing, don't offer it.
    private var availableGestures: [Gesture] {
        Gesture.allCases.filter { $0 != .fourFingerTap || TrackpadMonitor.isSupported }
    }
```

In `gestureSegments`, change `ForEach(Gesture.allCases)` to `ForEach(availableGestures)`.

- [ ] **Step 2: Trigger row and footer**

Replace `triggerControl`:

```swift
    @ViewBuilder private var triggerControl: some View {
        if currentGesture == .fourFingerTap {
            Text("Double tap the trackpad with four fingers")
                .font(.system(size: 12))
                .foregroundStyle(HUD.textTertiary)
        } else {
            HStack(spacing: 10) {
                Text(model.triggerConfig.label)
                    .font(.system(size: 12))
                    .foregroundStyle(HUD.textTertiary)
                Button(isRecordingShortcut ? recordingPrompt : "Record") { startRecordingShortcut() }
                    .buttonStyle(MachinedKeyButtonStyle())
                    .disabled(isRecordingShortcut)
            }
        }
    }
```

Add an arm to `footerText`:

```swift
        case .fourFingerTap:
            if TrackpadMonitor.isSupported {
                return "Double tap the trackpad with four fingers: the ring opens under the cursor and stays open. Move to a wedge and click to insert. Press Escape to cancel."
            }
            return "This Mac cannot read trackpad contacts, so the four-finger double tap never opens the ring here. Pick Hold or Double-click."
```

- [ ] **Step 3: setGesture**

Add an arm, and make the other two arms handle a current tap binding:

```swift
    private func setGesture(_ gesture: Gesture) {
        switch gesture {
        case .hold:
            switch model.triggerConfig.binding {
            case .doubleClickMouseButton(let n):
                model.triggerConfig.binding = .holdMouseButton(n)
                model.triggerConfig.label = TriggerCapture.mouseButtonLabel(for: n)
            case .fourFingerDoubleTap:
                model.triggerConfig = TriggerConfig()   // the default: hold the middle button
            case .holdKey, .holdMouseButton:
                break
            }
        case .doubleClick:
            switch model.triggerConfig.binding {
            case .holdMouseButton(let n), .doubleClickMouseButton(let n):
                model.triggerConfig.binding = .doubleClickMouseButton(n)
                model.triggerConfig.label = TriggerCapture.mouseButtonLabel(for: n)
            case .holdKey, .fourFingerDoubleTap:
                model.triggerConfig.binding = .doubleClickMouseButton(2)
                model.triggerConfig.label = TriggerCapture.mouseButtonLabel(for: 2)
            }
        case .fourFingerTap:
            model.triggerConfig.binding = .fourFingerDoubleTap
            model.triggerConfig.label = TriggerConfig.fourFingerDoubleTapLabel
        }
    }
```

- [ ] **Step 4: README**

Change the bullet to:

```markdown
- **Four trigger gestures** -- hold the middle button, hold a side/thumb button or keyboard shortcut, double-click-and-hold a mouse button, or double-tap the trackpad with four fingers (the ring stays open; click a wedge to insert, Escape to cancel)
```

- [ ] **Step 5: Build and run the suite**

Run: `xcodegen generate && xcodebuild -project Snip.xcodeproj -scheme Snip -configuration Debug -derivedDataPath ./DerivedData build 2>&1 | rg -n "error:|BUILD"` and `swift test --package-path SnipKit 2>&1 | rg "Executed .* tests" | tail -1`
Expected: build succeeds; 83 tests, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add Snip/UI/SettingsView.swift README.md
git commit -m "feat: Four-finger tap gesture in Trigger settings"
```

---

### Task 6: Manual verification with a real trackpad

**Files:** none.

Launch the debug build (`pkill -x Snip; open DerivedData/Build/Products/Debug/Snip.app`), open Settings from the menu-bar item, pick "Four-finger tap". Then in Finder:

- [ ] Double tap with four fingers: the ring blooms under the cursor and stays open.
- [ ] Move to a wedge, click: the snippet is inserted; the click does not reach Finder.
- [ ] Double tap, press Escape: the ring closes, nothing is inserted.
- [ ] Double tap, click with the pointer in the hub: the ring closes, nothing is inserted.
- [ ] Double tap while the ring is already open: nothing changes.
- [ ] In an app with a suppress rule (Arc): double tap does nothing.
- [ ] Switch the gesture back to Hold: the middle button works as before; taps do nothing.
- [ ] Record the outcome of each line in the session narrative, then commit any fix as its own commit.
