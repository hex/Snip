// ABOUTME: Owns the global CGEventTap that detects the trigger armed for the app in front (held key or
// ABOUTME: mouse button, double-click-and-hold, or click toggle) and streams the drag. Runs off-main.
import AppKit
import SnipKit

final class EventTapEngine {
    /// Stamped onto events we synthesize (paste, arrows) so our own tap passes them through.
    static let magicUserData: Int64 = 0x534E4950   // "SNIP"

    /// Per-app routing, hot-swapped on a rule edit (guarded by `frontmostLock`). Rebuilding the whole
    /// engine on an edit would reset the frontmost cache to nil while Snip's own window is frontmost,
    /// which then routes by the global trigger until the next app switch.
    private var routing: TriggerRouting
    private let permissions: PermissionsCoordinator
    private let onBloom: (CGPoint) -> Void
    private let onPointer: (RadialSelection) -> Void
    private let onCommit: (RadialSelection) -> Void
    private let onCancel: () -> Void

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapRunLoop: CFRunLoop?

    /// The dead zone matches the ring's see-through hub, so the visible hole IS the cancel target.
    private let session = RadialSession(wedgeCount: 8, deadZoneRadius: 35, hysteresisDegrees: 6)
    /// Which input currently has the ring open, so mouse and key handling never interfere: a held
    /// mouse button streams `.otherMouseDragged`; a held key streams `.mouseMoved`; a latched ring
    /// (opened by a click trigger or a trackpad tap, nothing held) streams `.mouseMoved` and waits
    /// for a second press of the click trigger, a left click, or Escape.
    private enum OpenTrigger { case mouse, key, latched }
    private var openTrigger: OpenTrigger?
    /// The release of a press Snip consumed. It must be consumed too, or the app underneath sees an up
    /// without a down. It can arrive after the ring has closed, so only its own up clears it. One
    /// slot: a second consumed press before the first one's release lets the first one's up through.
    private enum Release: Equatable {
        case leftMouse
        case otherMouse(button: Int64)
        case key(code: Int64)
    }
    private var pendingRelease: Release?
    private var isOpen: Bool { openTrigger != nil }
    /// The binding that opened the ring, captured at open so drag/commit tracking and the watchdog
    /// stay on it even if the frontmost app (and with it the armed binding) changes mid-session. Nil
    /// for a ring the trackpad tap opened.
    private var openingBinding: TriggerBinding?
    private var anchor = CGPoint.zero
    private var selection: RadialSelection = .none
    /// If the tap dies mid-hold we never see mouseUp, and the ring would hang on screen forever.
    private var watchdog: DispatchWorkItem?

    // Frontmost-app tracking for the per-app rules. NSWorkspace is main-thread AppKit, so the
    // frontmost id is cached on main and read (locked) from the tap thread on the hot path.
    private let frontmostLock = NSLock()
    private var frontmostBundleID: String?
    private let selfBundleID = Bundle.main.bundleIdentifier
    private var activateObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?

    init(routing: TriggerRouting,
         permissions: PermissionsCoordinator,
         onBloom: @escaping (CGPoint) -> Void,
         onPointer: @escaping (RadialSelection) -> Void,
         onCommit: @escaping (RadialSelection) -> Void,
         onCancel: @escaping () -> Void) {
        self.routing = routing
        self.permissions = permissions
        self.onBloom = onBloom
        self.onPointer = onPointer
        self.onCommit = onCommit
        self.onCancel = onCancel
    }

    /// Returns false when Accessibility trust is missing: tapCreate is the reliable signal,
    /// because CGEvent.post silently no-ops instead of failing.
    @discardableResult
    func start() -> Bool {
        guard permissions.isTrusted else { return false }

        observeFrontmost()

        // Left clicks are in the mask even with the trackpad switch off: routing is swapped live on a
        // config change (the tap is not rebuilt), so the mask cannot follow the switch. Outside a
        // latched ring they fall straight through `default`.
        let mask: CGEventMask =
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue) |
            (1 << CGEventType.otherMouseDragged.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let engine = Unmanaged<EventTapEngine>.fromOpaque(refcon).takeUnretainedValue()
            return engine.handle(type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                          place: .headInsertEventTap,
                                          options: .defaultTap,
                                          eventsOfInterest: mask,
                                          callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        runLoopSource = source

        // A tap on the main run loop dies of kCGEventTapDisabledByTimeout the first time the
        // main thread hitches, and we animate on main. Give it a thread of its own.
        let thread = Thread { [weak self] in
            guard let self, let source = self.runLoopSource, let tap = self.tap else { return }
            self.tapRunLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            CFRunLoopRun()
        }
        thread.name = "ai.symbiotica.Snip.eventtap"
        thread.start()
        return true
    }

    /// Swaps the per-app routing live, without tearing down the tap. A rule edit uses this instead of
    /// a full restart, so the frontmost cache (and the tap thread) survive the edit.
    func update(routing: TriggerRouting) {
        frontmostLock.lock(); self.routing = routing; frontmostLock.unlock()
    }

    /// Pauses/resumes the tap without tearing it down. Settings pauses it while recording a new
    /// binding, so the pressed key/button reaches the recorder instead of being consumed as a trigger.
    func setPaused(_ paused: Bool) {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: !paused)
    }

    /// Is the trackpad tap live for the app in front? Off by the global switch, or suppressed there.
    private var trackpadTapArmed: Bool {
        frontmostLock.lock(); defer { frontmostLock.unlock() }
        return routing.opensOnTrackpadTap(for: frontmostBundleID)
    }

    /// Opens a latched ring under the cursor, if the trackpad tap is live for the app in front.
    /// Called on main by the trackpad monitor; session state belongs to the tap thread, so the work
    /// hops there. A ring that is already open (by any trigger) ignores the tap.
    func openLatchedSession() {
        guard let tapRunLoop else { return }
        CFRunLoopPerformBlock(tapRunLoop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            guard let self, !self.isOpen, self.trackpadTapArmed,
                  let location = CGEvent(source: nil)?.location else { return }
            self.beginSession(at: location, trigger: .latched, binding: nil, swallowing: nil)
        }
        CFRunLoopWakeUp(tapRunLoop)
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let tapRunLoop { CFRunLoopStop(tapRunLoop) }
        if let activateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activateObserver)
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
        tap = nil
        runLoopSource = nil
        tapRunLoop = nil
        activateObserver = nil
        resignObserver = nil
    }

    // MARK: - Frontmost-app routing

    private func observeFrontmost() {
        // menuBarOwningApplication, not frontmostApplication: Snip is a menu-bar agent (LSUIElement)
        // that never owns the menu bar, so this returns the real regular app the user is in even when
        // Snip's own settings window is frontmost — never Snip itself.
        updateFrontmost(NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier)
        activateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.updateFrontmost(app?.bundleIdentifier)
        }
        // When its settings window is up and you click straight back to the app you were in, macOS may
        // not post didActivateApplication for that app. Snip resigning active is a reliable signal that
        // you left its window, so re-read the real menu-bar-owning app then.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.updateFrontmost(NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier)
            }
        }
    }

    /// Ignore nil (a transient or failed read only ever clobbers a good value) and Snip itself (a
    /// backstop: menuBarOwningApplication already excludes the agent, but the didActivate observer can
    /// still report Snip). The trigger is only ever used in another app.
    private func updateFrontmost(_ bundleID: String?) {
        guard let bundleID, bundleID != selfBundleID else { return }
        frontmostLock.lock(); frontmostBundleID = bundleID; frontmostLock.unlock()
    }

    /// The binding armed for the app in front; nil where a rule suppresses the ring, so every
    /// trigger event passes through (e.g. Blender orbit, browser new-tab).
    private var armedBinding: TriggerBinding? {
        frontmostLock.lock(); defer { frontmostLock.unlock() }
        return routing.config(for: frontmostBundleID)?.binding
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // The system hands these back as event types; re-enable and resync rather than die.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            if isOpen { closeAndCancel() }
            return Unmanaged.passUnretained(event)
        }

        // Never react to events we posted ourselves, or we build a feedback loop.
        if event.getIntegerValueField(.eventSourceUserData) == Self.magicUserData {
            return Unmanaged.passUnretained(event)
        }

        // Opening matches the binding armed for the app in front; a ring already open tracks the
        // binding that opened it.
        let armed = armedBinding

        switch type {
        // A bound mouse button opens the ring. A double-click binding waits for the 2nd press
        // (clickState >= 2), so the first single click still reaches the app underneath. A click
        // binding opens a latched ring that stays open after the button is let go.
        case .otherMouseDown where openTrigger == nil
            && armed?.mouseDownOpens(button: event.getIntegerValueField(.mouseEventButtonNumber),
                                     clickState: event.getIntegerValueField(.mouseEventClickState)) == true:
            guard let armed else { return Unmanaged.passUnretained(event) }
            if armed.gesture == .click {
                beginSession(at: event.location, trigger: .latched, binding: armed,
                             swallowing: .otherMouse(button: event.getIntegerValueField(.mouseEventButtonNumber)))
            } else {
                beginSession(at: event.location, trigger: .mouse, binding: armed, swallowing: nil)
            }
            return nil   // consume: the app underneath never sees the opening press

        // The second press of the button that opened a click ring inserts.
        case .otherMouseDown where openTrigger == .latched
            && openingBinding?.isMouseButton(event.getIntegerValueField(.mouseEventButtonNumber)) == true:
            pendingRelease = .otherMouse(button: event.getIntegerValueField(.mouseEventButtonNumber))
            commit()
            return nil

        case .otherMouseDragged where openTrigger == .mouse
            && openingBinding?.isMouseButton(event.getIntegerValueField(.mouseEventButtonNumber)) == true:
            updateSelection(at: event.location)
            return nil

        // A click button held down drags, not moves; the app never saw its down, so it gets no drag.
        case .otherMouseDragged
            where pendingRelease == .otherMouse(button: event.getIntegerValueField(.mouseEventButtonNumber)):
            if openTrigger == .latched { updateSelection(at: event.location) }
            return nil

        case .otherMouseUp where openTrigger == .mouse
            && openingBinding?.isMouseButton(event.getIntegerValueField(.mouseEventButtonNumber)) == true:
            commit()
            return nil

        case .otherMouseUp
            where pendingRelease == .otherMouse(button: event.getIntegerValueField(.mouseEventButtonNumber)):
            pendingRelease = nil
            return nil

        case .keyDown where openTrigger == nil
            && armed?.keyOpens(code: event.getIntegerValueField(.keyboardEventKeycode), flags: event.flags) == true
            && event.getIntegerValueField(.keyboardEventAutorepeat) == 0:
            guard let armed else { return Unmanaged.passUnretained(event) }
            if armed.gesture == .click {
                beginSession(at: event.location, trigger: .latched, binding: armed,
                             swallowing: .key(code: event.getIntegerValueField(.keyboardEventKeycode)))
            } else {
                beginSession(at: event.location, trigger: .key, binding: armed, swallowing: nil)
            }
            return nil   // consume so the key doesn't type

        case .keyDown where openTrigger == .key
            && openingBinding?.isKeyCode(event.getIntegerValueField(.keyboardEventKeycode)) == true:
            return nil   // swallow autorepeats of the held key, even if the modifier was let go first

        // The second press of the key that opened a click ring inserts, whatever modifiers are down.
        case .keyDown where openTrigger == .latched
            && openingBinding?.isKeyCode(event.getIntegerValueField(.keyboardEventKeycode)) == true
            && event.getIntegerValueField(.keyboardEventAutorepeat) == 0:
            pendingRelease = .key(code: event.getIntegerValueField(.keyboardEventKeycode))
            commit()
            return nil

        // Autorepeats of a click key held down, while the ring is open or after the second press closed
        // it: the app never saw the down, so it must not type the repeats.
        case .keyDown where pendingRelease == .key(code: event.getIntegerValueField(.keyboardEventKeycode))
            && event.getIntegerValueField(.keyboardEventAutorepeat) != 0:
            return nil

        case .keyUp where openTrigger == .key
            && openingBinding?.isKeyCode(event.getIntegerValueField(.keyboardEventKeycode)) == true:
            commit()
            return nil

        case .keyUp where pendingRelease == .key(code: event.getIntegerValueField(.keyboardEventKeycode)):
            pendingRelease = nil
            return nil

        case .mouseMoved where openTrigger == .key || openTrigger == .latched:
            updateSelection(at: event.location)
            return Unmanaged.passUnretained(event)   // never consume: swallowing this freezes the cursor

        case .leftMouseDown where openTrigger == .latched:
            pendingRelease = .leftMouse
            commit()
            return nil   // the app underneath never sees the commit click

        case .leftMouseUp where pendingRelease == .leftMouse:
            pendingRelease = nil
            return nil

        case .keyDown where openTrigger == .latched
            && event.getIntegerValueField(.keyboardEventKeycode) == Int64(TriggerCapture.escapeKeyCode):
            closeAndCancel()
            return nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// Anchors a new session under the cursor and blooms the ring. A key or button trigger passes its
    /// binding so release and second-press tracking follow it; the trackpad tap passes nil. A click
    /// trigger passes the release of its opening press, which arrives while the ring stays open.
    private func beginSession(at location: CGPoint, trigger: OpenTrigger, binding: TriggerBinding?,
                              swallowing release: Release?) {
        anchor = location
        selection = .none
        openTrigger = trigger
        openingBinding = binding
        pendingRelease = release
        // Only a held ring can lose its release; a latched ring holds nothing to poll.
        if let binding, trigger != .latched { armWatchdog(for: binding) }
        DispatchQueue.main.async { self.onBloom(self.anchor) }
    }

    /// Ends the open session and inserts the wedge under the cursor at release.
    private func commit() {
        let committed = selection
        openTrigger = nil
        openingBinding = nil
        watchdog?.cancel()
        DispatchQueue.main.async { self.onCommit(committed) }
    }

    private func updateSelection(at point: CGPoint) {
        let dx = Double(point.x - anchor.x)
        let dy = Double(point.y - anchor.y)   // Quartz: downward is positive
        let next = session.selection(dx: dx, dy: dy, previous: selection)
        guard next != selection else { return }
        selection = next
        DispatchQueue.main.async { self.onPointer(next) }
    }

    /// Ground truth beats our own bookkeeping: if the trigger is genuinely still held, keep waiting.
    /// The binding rides into the work item as a captured value: it is constant for the session, and
    /// the item runs on main while the tap thread owns the stored session state.
    private func armWatchdog(for binding: TriggerBinding) {
        watchdog?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.openTrigger != nil else { return }
            let stillHeld: Bool
            if let code = binding.keyCode {
                stillHeld = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(code))
            } else if let button = binding.mouseButtonNumber,
                      let cgButton = CGMouseButton(rawValue: UInt32(button)) {
                stillHeld = CGEventSource.buttonState(.combinedSessionState, button: cgButton)
            } else {
                // Thumb buttons (> 2) have no CGMouseButton case to poll; fall back to closing.
                stillHeld = false
            }
            guard !stillHeld else { self.armWatchdog(for: binding); return }
            self.closeAndCancel()
        }
        watchdog = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: item)
    }

    private func closeAndCancel() {
        openTrigger = nil
        openingBinding = nil
        watchdog?.cancel()
        DispatchQueue.main.async { self.onCancel() }
    }
}
