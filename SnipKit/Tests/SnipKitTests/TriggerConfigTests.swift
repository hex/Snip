// ABOUTME: Tests for TriggerBinding, the pure matching logic behind hold, double-click and click triggers.
// ABOUTME: Covers mouse-down open gating, key matching, accessors, gesture changes, and Codable.
import XCTest
import CoreGraphics
@testable import SnipKit

final class TriggerConfigTests: XCTestCase {

    // MARK: mouseDownOpens — the hold vs. double-click gate

    func testHoldMouseButtonOpensOnSinglePress() {
        let binding = TriggerBinding.holdMouseButton(2)
        XCTAssertTrue(binding.mouseDownOpens(button: 2, clickState: 1))
    }

    func testHoldMouseButtonIgnoresOtherButtons() {
        let binding = TriggerBinding.holdMouseButton(2)
        XCTAssertFalse(binding.mouseDownOpens(button: 3, clickState: 1))
    }

    func testDoubleClickMouseButtonDoesNotOpenOnSingleClick() {
        let binding = TriggerBinding.doubleClickMouseButton(2)
        XCTAssertFalse(binding.mouseDownOpens(button: 2, clickState: 1))
    }

    func testDoubleClickMouseButtonOpensOnSecondClick() {
        let binding = TriggerBinding.doubleClickMouseButton(2)
        XCTAssertTrue(binding.mouseDownOpens(button: 2, clickState: 2))
    }

    func testDoubleClickMouseButtonOpensOnTripleClick() {   // clickState climbs; >= 2 arms it
        let binding = TriggerBinding.doubleClickMouseButton(2)
        XCTAssertTrue(binding.mouseDownOpens(button: 2, clickState: 3))
    }

    func testDoubleClickMouseButtonRespectsButtonNumber() {
        let binding = TriggerBinding.doubleClickMouseButton(3)
        XCTAssertTrue(binding.mouseDownOpens(button: 3, clickState: 2))
        XCTAssertFalse(binding.mouseDownOpens(button: 2, clickState: 2))
    }

    /// A click binding opens on any press of its button: the window server reports a press right after
    /// a commit as the 2nd click of a series, and that press must open the ring again.
    func testClickMouseButtonOpensOnAnyPressOfItsButton() {
        let binding = TriggerBinding.clickMouseButton(4)
        XCTAssertTrue(binding.mouseDownOpens(button: 4, clickState: 1))
        XCTAssertTrue(binding.mouseDownOpens(button: 4, clickState: 2))
        XCTAssertTrue(binding.mouseDownOpens(button: 4, clickState: 3))
        XCTAssertFalse(binding.mouseDownOpens(button: 2, clickState: 1))
    }

    func testKeyBindingNeverOpensOnMouseDown() {
        let binding = TriggerBinding.holdKey(code: 49, modifierRawValue: CGEventFlags.maskAlternate.rawValue)
        XCTAssertFalse(binding.mouseDownOpens(button: 2, clickState: 2))
    }

    // MARK: keyOpens — keycode plus exact watched-modifier match

    private func optionSpace() -> TriggerBinding {
        .holdKey(code: 49, modifierRawValue: CGEventFlags.maskAlternate.rawValue)
    }

    func testKeyOpensWhenKeycodeAndModifierMatch() {
        XCTAssertTrue(optionSpace().keyOpens(code: 49, flags: [.maskAlternate]))
    }

    func testKeyDoesNotOpenWithoutTheModifier() {
        XCTAssertFalse(optionSpace().keyOpens(code: 49, flags: []))
    }

    func testKeyDoesNotOpenWithAnExtraModifier() {   // ⌘⌥Space must not fire an ⌥Space binding
        XCTAssertFalse(optionSpace().keyOpens(code: 49, flags: [.maskAlternate, .maskCommand]))
    }

    func testKeyDoesNotOpenOnWrongKeycode() {
        XCTAssertFalse(optionSpace().keyOpens(code: 50, flags: [.maskAlternate]))
    }

    func testKeyOpensIgnoresUnwatchedFlags() {   // caps-lock / numeric-pad bits must not block a match
        XCTAssertTrue(optionSpace().keyOpens(code: 49, flags: [.maskAlternate, .maskAlphaShift]))
    }

    func testModifierlessKeyOpensOnlyWithNoModifiers() {
        let f13 = TriggerBinding.holdKey(code: 105, modifierRawValue: 0)
        XCTAssertTrue(f13.keyOpens(code: 105, flags: []))
        XCTAssertFalse(f13.keyOpens(code: 105, flags: [.maskShift]))
    }

    func testClickKeyOpensOnExactModifiersAndMatchesKeycodeIgnoringModifiers() {
        let binding = TriggerBinding.clickKey(code: 49, modifierRawValue: CGEventFlags.maskAlternate.rawValue)
        XCTAssertTrue(binding.keyOpens(code: 49, flags: [.maskAlternate]))
        XCTAssertFalse(binding.keyOpens(code: 49, flags: []))
        XCTAssertFalse(binding.keyOpens(code: 49, flags: [.maskAlternate, .maskCommand]))
        XCTAssertTrue(binding.isKeyCode(49))
        XCTAssertFalse(binding.isKeyCode(50))
        XCTAssertEqual(binding.keyCode, 49)
        XCTAssertNil(binding.mouseButtonNumber)
        XCTAssertFalse(binding.mouseDownOpens(button: 2, clickState: 1))
    }

    func testMouseBindingNeverOpensOnKey() {
        XCTAssertFalse(TriggerBinding.holdMouseButton(2).keyOpens(code: 49, flags: [.maskAlternate]))
    }

    func testIsKeyCodeMatchesKeycodeIgnoringModifiers() {   // keyUp/autorepeat arrive after the modifier is released
        XCTAssertTrue(optionSpace().isKeyCode(49))
        XCTAssertFalse(optionSpace().isKeyCode(50))
        XCTAssertFalse(TriggerBinding.holdMouseButton(2).isKeyCode(49))
    }

    // MARK: accessors used by the drag/up path and the watchdog

    func testIsMouseButtonMatchesForBothMouseGestures() {
        XCTAssertTrue(TriggerBinding.holdMouseButton(4).isMouseButton(4))
        XCTAssertFalse(TriggerBinding.holdMouseButton(4).isMouseButton(2))
        XCTAssertTrue(TriggerBinding.doubleClickMouseButton(2).isMouseButton(2))
        XCTAssertFalse(optionSpace().isMouseButton(2))
    }

    func testKeyCodeAccessor() {
        XCTAssertEqual(optionSpace().keyCode, 49)
        XCTAssertNil(TriggerBinding.holdMouseButton(2).keyCode)
        XCTAssertNil(TriggerBinding.doubleClickMouseButton(3).keyCode)
    }

    func testMouseButtonNumberAccessor() {
        XCTAssertEqual(TriggerBinding.holdMouseButton(2).mouseButtonNumber, 2)
        XCTAssertEqual(TriggerBinding.doubleClickMouseButton(3).mouseButtonNumber, 3)
        XCTAssertNil(optionSpace().mouseButtonNumber)
    }

    // MARK: gesture — which of the three gestures a binding is, and switching it keeps the input

    func testGestureOfEachCase() {
        XCTAssertEqual(optionSpace().gesture, .hold)
        XCTAssertEqual(TriggerBinding.holdMouseButton(2).gesture, .hold)
        XCTAssertEqual(TriggerBinding.doubleClickMouseButton(2).gesture, .doubleClick)
        XCTAssertEqual(TriggerBinding.clickKey(code: 105, modifierRawValue: 0).gesture, .click)
        XCTAssertEqual(TriggerBinding.clickMouseButton(3).gesture, .click)
    }

    func testChangingGestureKeepsTheKeyChord() {
        let alt = CGEventFlags.maskAlternate.rawValue
        XCTAssertEqual(optionSpace().changingGesture(to: .click), .clickKey(code: 49, modifierRawValue: alt))
        XCTAssertEqual(TriggerBinding.clickKey(code: 49, modifierRawValue: alt).changingGesture(to: .hold), optionSpace())
        XCTAssertEqual(optionSpace().changingGesture(to: .hold), optionSpace())
    }

    func testChangingGestureKeepsTheMouseButton() {
        XCTAssertEqual(TriggerBinding.clickMouseButton(3).changingGesture(to: .hold), .holdMouseButton(3))
        XCTAssertEqual(TriggerBinding.holdMouseButton(3).changingGesture(to: .click), .clickMouseButton(3))
        XCTAssertEqual(TriggerBinding.holdMouseButton(4).changingGesture(to: .doubleClick), .doubleClickMouseButton(4))
        XCTAssertEqual(TriggerBinding.doubleClickMouseButton(3).changingGesture(to: .click), .clickMouseButton(3))
        XCTAssertEqual(TriggerBinding.doubleClickMouseButton(3).changingGesture(to: .hold), .holdMouseButton(3))
    }

    func testAKeyAskedToDoubleClickBecomesTheMiddleButton() {   // a key can't be double-clicked
        XCTAssertEqual(optionSpace().changingGesture(to: .doubleClick), .doubleClickMouseButton(2))
        XCTAssertEqual(TriggerBinding.clickKey(code: 105, modifierRawValue: 0).changingGesture(to: .doubleClick),
                       .doubleClickMouseButton(2))
    }

    // MARK: Codable — a stale UserDefaults blob must survive a round-trip for every case

    private func roundTrip(_ binding: TriggerBinding) throws -> TriggerBinding {
        let data = try JSONEncoder().encode(binding)
        return try JSONDecoder().decode(TriggerBinding.self, from: data)
    }

    func testCodableRoundTripHoldKey() throws {
        let b = optionSpace()
        XCTAssertEqual(try roundTrip(b), b)
    }

    func testCodableRoundTripHoldMouseButton() throws {
        let b = TriggerBinding.holdMouseButton(4)
        XCTAssertEqual(try roundTrip(b), b)
    }

    func testCodableRoundTripDoubleClickMouseButton() throws {
        let b = TriggerBinding.doubleClickMouseButton(2)
        XCTAssertEqual(try roundTrip(b), b)
    }

    func testCodableRoundTripClickKey() throws {
        let b = TriggerBinding.clickKey(code: 105, modifierRawValue: CGEventFlags.maskShift.rawValue)
        XCTAssertEqual(try roundTrip(b), b)
    }

    func testCodableRoundTripClickMouseButton() throws {
        let b = TriggerBinding.clickMouseButton(3)
        XCTAssertEqual(try roundTrip(b), b)
    }

    /// A key binding stored by a shipped build (⌥Space) still decodes: adding gestures must never
    /// change how the existing cases are encoded.
    func testStoredHoldKeyBindingStillDecodes() throws {
        let stored = #"{"holdKey":{"code":49,"modifierRawValue":524288}}"#
        XCTAssertEqual(try JSONDecoder().decode(TriggerBinding.self, from: Data(stored.utf8)), optionSpace())
    }

    // MARK: TriggerConfig default — the out-of-box gesture is a middle-button hold

    func testDefaultConfigIsMiddleButtonHold() {
        let config = TriggerConfig()
        XCTAssertEqual(config.binding, .holdMouseButton(2))
        XCTAssertEqual(config.label, "Middle Button")
    }

    // MARK: trackpadDoubleTap — a switch beside the binding, not a binding

    func testTrackpadSwitchRoundTripsThroughJSON() throws {
        let config = TriggerConfig(binding: .holdMouseButton(2), label: "Middle Button", trackpadDoubleTap: true)
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(TriggerConfig.self, from: data), config)
    }

    /// A config stored before the switch existed (the shipped 2026.7.3 format) still decodes, with
    /// the tap off, so an update never resets anyone's trigger.
    func testConfigWithoutTrackpadKeyDecodesWithTapOff() throws {
        let stored = #"{"label":"Middle Button","binding":{"doubleClickMouseButton":{"_0":2}}}"#
        let config = try JSONDecoder().decode(TriggerConfig.self, from: Data(stored.utf8))
        XCTAssertEqual(config, TriggerConfig(binding: .doubleClickMouseButton(2), label: "Middle Button"))
        XCTAssertFalse(config.trackpadDoubleTap)
    }
}
