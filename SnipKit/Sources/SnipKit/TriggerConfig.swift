// ABOUTME: The user's single trigger for opening the ring: a held key chord or mouse button, a
// ABOUTME: double-click-and-hold of a mouse button, or a click toggle. Pure matching logic; no event tap.
import CoreGraphics
import Foundation

/// The three ways a trigger opens the ring. Hold: the ring is open while the input is held.
/// Double-click: a mouse button's second press opens it and is held. Click: one press opens the ring
/// and it stays open until a second press (or a click) inserts.
public enum TriggerGesture: String, CaseIterable {
    case hold, doubleClick, click
}

/// How the ring is opened: a gesture applied to a key chord or a mouse button. Modelling each
/// legal pair as one case makes the illegal combination "double-click a keyboard key"
/// unrepresentable, and keeps stored bindings decoding as they always have.
public enum TriggerBinding: Codable, Equatable {
    case holdKey(code: Int, modifierRawValue: UInt64)
    case clickKey(code: Int, modifierRawValue: UInt64)
    case holdMouseButton(Int)
    case doubleClickMouseButton(Int)
    case clickMouseButton(Int)

    /// Does a mouse-button press open the ring? A hold or a click opens on any press of its button;
    /// a double-click opens only once the window server reports the click is the 2nd (or later) in
    /// a series, so the first single click passes through to the app underneath.
    public func mouseDownOpens(button: Int64, clickState: Int64) -> Bool {
        switch self {
        case .holdMouseButton(let n), .clickMouseButton(let n):
            return button == Int64(n)
        case .doubleClickMouseButton(let n):
            return button == Int64(n) && clickState >= 2
        case .holdKey, .clickKey:
            return false
        }
    }

    /// The modifier bits we compare; caps-lock, fn, and numeric-pad bits are ignored so they can't
    /// silently block a match.
    private static let watchedModifiers: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]

    /// Does a key press open the ring? The keycode must match and the watched modifiers must match
    /// exactly, so ⌘⌥Space never fires an ⌥Space binding.
    public func keyOpens(code: Int64, flags: CGEventFlags) -> Bool {
        switch self {
        case .holdKey(let c, let raw), .clickKey(let c, let raw):
            guard code == Int64(c) else { return false }
            let watched = Self.watchedModifiers
            return flags.intersection(watched) == CGEventFlags(rawValue: raw).intersection(watched)
        case .holdMouseButton, .doubleClickMouseButton, .clickMouseButton:
            return false
        }
    }

    /// Is this the bound key's keycode, regardless of modifiers? Used to swallow autorepeats, to commit
    /// on key-up, where the user may have released the modifier while still holding the key, and to
    /// commit a click ring on the second press.
    public func isKeyCode(_ code: Int64) -> Bool {
        guard let c = keyCode else { return false }
        return code == Int64(c)
    }

    /// Is this the bound mouse button? Used to track drag and commit on release (or on the second
    /// press of a click) once the ring is open, where the double-click gate no longer applies.
    public func isMouseButton(_ button: Int64) -> Bool {
        guard let n = mouseButtonNumber else { return false }
        return button == Int64(n)
    }

    /// The bound keycode, for polling `keyState` in the watchdog. Nil for mouse bindings.
    public var keyCode: Int? {
        switch self {
        case .holdKey(let c, _), .clickKey(let c, _): return c
        case .holdMouseButton, .doubleClickMouseButton, .clickMouseButton: return nil
        }
    }

    /// The bound mouse-button number, for polling `buttonState` in the watchdog. Nil for a key binding.
    public var mouseButtonNumber: Int? {
        switch self {
        case .holdMouseButton(let n), .doubleClickMouseButton(let n), .clickMouseButton(let n): return n
        case .holdKey, .clickKey: return nil
        }
    }

    public var gesture: TriggerGesture {
        switch self {
        case .holdKey, .holdMouseButton: return .hold
        case .doubleClickMouseButton: return .doubleClick
        case .clickKey, .clickMouseButton: return .click
        }
    }

    /// The same key chord or mouse button under another gesture. A key can't be double-clicked, so
    /// a key asked to become a double-click becomes the middle button.
    public func changingGesture(to gesture: TriggerGesture) -> TriggerBinding {
        switch self {
        case .holdKey(let c, let raw), .clickKey(let c, let raw):
            switch gesture {
            case .hold: return .holdKey(code: c, modifierRawValue: raw)
            case .doubleClick: return .doubleClickMouseButton(2)
            case .click: return .clickKey(code: c, modifierRawValue: raw)
            }
        case .holdMouseButton(let n), .doubleClickMouseButton(let n), .clickMouseButton(let n):
            switch gesture {
            case .hold: return .holdMouseButton(n)
            case .doubleClick: return .doubleClickMouseButton(n)
            case .click: return .clickMouseButton(n)
            }
        }
    }
}

/// The user's single trigger plus a human label for it (e.g. "Middle Button", "⌥Space"). The label
/// is display-only; matching runs off `binding`. The trackpad tap is a separate switch, not a
/// binding: it opens a latched ring alongside whatever key or button is bound, never instead of it.
public struct TriggerConfig: Codable, Equatable {
    public var binding: TriggerBinding
    public var label: String
    /// Also open the ring on a four-finger double tap of the trackpad.
    public var trackpadDoubleTap: Bool

    public init(binding: TriggerBinding = .holdMouseButton(2), label: String = "Middle Button",
                trackpadDoubleTap: Bool = false) {
        self.binding = binding
        self.label = label
        self.trackpadDoubleTap = trackpadDoubleTap
    }

    /// Configs stored before the trackpad switch existed have no such key; they mean "off".
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        binding = try container.decode(TriggerBinding.self, forKey: .binding)
        label = try container.decode(String.self, forKey: .label)
        trackpadDoubleTap = try container.decodeIfPresent(Bool.self, forKey: .trackpadDoubleTap) ?? false
    }
}
