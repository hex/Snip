// ABOUTME: Converts a captured NSEvent (key chord or mouse-button press) into a TriggerBinding for a
// ABOUTME: gesture plus its human label. Shared by the global trigger recorder and the per-app recorder.
import AppKit
import CoreGraphics
import SnipKit

enum TriggerCapture {
    /// Escape cancels a recording instead of becoming the trigger: a hold-Escape binding would eat
    /// the key in every app it's armed for.
    static let escapeKeyCode: UInt16 = 53

    static func isEscape(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.keyCode == Self.escapeKeyCode
    }

    /// The presses a recorder accepts: double-click can only bind a mouse button; hold and click can
    /// bind a key chord or a mouse button.
    static func recordingMask(for gesture: TriggerGesture) -> NSEvent.EventTypeMask {
        switch gesture {
        case .doubleClick: return [.otherMouseDown]
        case .hold, .click: return [.keyDown, .otherMouseDown]
        }
    }

    static func recordingPrompt(for gesture: TriggerGesture) -> String {
        recordingMask(for: gesture).contains(.keyDown) ? "Press a key or mouse button…" : "Click a mouse button…"
    }

    /// The binding and label for a captured press under a gesture: a key chord or a mouse button. Nil
    /// for a press the gesture can't bind.
    static func binding(from event: NSEvent, as gesture: TriggerGesture) -> (binding: TriggerBinding, label: String)? {
        guard recordingMask(for: gesture).contains(NSEvent.EventTypeMask(type: event.type)) else { return nil }
        let held: TriggerBinding
        let label: String
        switch event.type {
        case .keyDown:
            let modifiers = cgEventFlags(from: event.modifierFlags)
            held = .holdKey(code: Int(event.keyCode), modifierRawValue: modifiers.rawValue)
            label = modifierSymbols(for: modifiers)
                + keyLabel(for: event.keyCode, characters: event.charactersIgnoringModifiers)
        case .otherMouseDown:
            held = .holdMouseButton(event.buttonNumber)
            label = mouseButtonLabel(for: event.buttonNumber)
        default:
            return nil
        }
        return (held.changingGesture(to: gesture), label)
    }

    /// The config under another gesture. A key keeps its label; a mouse button is relabelled from its
    /// number, since a key asked to double-click becomes the middle button.
    static func changingGesture(of config: TriggerConfig, to gesture: TriggerGesture) -> TriggerConfig {
        var next = config
        next.binding = config.binding.changingGesture(to: gesture)
        if let button = next.binding.mouseButtonNumber { next.label = mouseButtonLabel(for: button) }
        return next
    }

    static func mouseButtonLabel(for button: Int) -> String {
        switch button {
        case 2: return "Middle Button"
        default: return "Button \(button + 1)"   // buttonNumber is 0-indexed; people count from 1
        }
    }

    static func modifierSymbols(for flags: CGEventFlags) -> String {
        var symbols = ""
        if flags.contains(.maskControl) { symbols += "⌃" }
        if flags.contains(.maskAlternate) { symbols += "⌥" }
        if flags.contains(.maskShift) { symbols += "⇧" }
        if flags.contains(.maskCommand) { symbols += "⌘" }
        return symbols
    }

    /// Virtual key codes of F1 through F20, in order.
    static let functionKeyCodes: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
                                             103, 111, 105, 107, 113, 106, 64, 79, 80, 90]

    static func keyLabel(for keyCode: UInt16, characters: String?) -> String {
        if let index = functionKeyCodes.firstIndex(of: keyCode) { return "F\(index + 1)" }
        switch keyCode {
        case 49: return "Space"
        case 36: return "Return"
        case 48: return "Tab"
        case Self.escapeKeyCode: return "Escape"
        case 51: return "Delete"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            // AppKit reports other non-printing keys (Home, Page Up, Help) as private-use
            // characters in U+F700...U+F8FF, which render as nothing.
            guard let characters, let scalar = characters.unicodeScalars.first,
                  !(0xF700...0xF8FF).contains(scalar.value) else { return "Key \(keyCode)" }
            return characters.uppercased()
        }
    }

    static func cgEventFlags(from modifiers: NSEvent.ModifierFlags) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        return flags
    }
}
