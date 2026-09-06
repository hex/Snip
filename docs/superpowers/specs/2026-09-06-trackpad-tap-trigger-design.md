# Trackpad trigger: four-finger double tap

**Date:** 2026-09-06
**Status:** approved design, pending implementation plan

## Goal

Open the ring with a four-finger double tap on the trackpad, so Snip is usable on a
MacBook without a mouse. Everything else about the ring (wedges, insertion, per-app
rules) stays the same.

## What the spike established

- A finger tap with no click produces no `CGEvent` at any tap location. The only source
  of raw contacts is the private `MultitouchSupport.framework`.
- Loaded with `dlopen` from a plain process, `MTDeviceCreateList`,
  `MTRegisterContactFrameCallback`, and `MTDeviceStart` work on macOS 26 and deliver
  contact frames with a finger count at roughly 125 Hz.
- A four-finger double tap is unmistakable in the finger-count stream: fingers ramp up
  (1, 3, 4) and down (3, 1, 0); each tap holds four fingers for 50 to 90 ms; the two
  taps land about 300 ms apart. Five out of five taps were detected with the thresholds
  below.
- Public gesture events (`magnify`, `rotate`, `pressure`) were not pursued: rotate and
  pressure never reached the tap, and a tap is what Alex asked for.

## Interaction

A tap cannot be held, so this trigger opens a **latched** ring:

1. Double tap with four fingers. The ring blooms under the cursor and stays open.
2. Move the pointer to a wedge. Selection tracks the pointer exactly as it does for the
   keyboard trigger today (`mouseMoved`, never consumed).
3. Left click to insert the lit wedge. The click, and its matching mouse-up, are consumed
   so the app underneath never sees them.
4. Escape cancels (consumed). A click while no wedge is lit (pointer inside the hub) also
   cancels, through the existing "commit `.none`" path.

There is no timeout. The tap-disabled path that already exists (`tapDisabledByTimeout`,
`tapDisabledByUserInput`) still closes a stranded ring.

## Components

### 1. `TapDetector` (SnipKit, pure, tested)

```swift
public struct TapDetector {
    public init(fingers: Int = 4, maxTapDuration: TimeInterval = 0.25,
                maxInterval: TimeInterval = 0.45)
    /// Feed one contact frame. Returns true on the frame that completes a double tap.
    public mutating func feed(fingerCount: Int, at time: TimeInterval) -> Bool
}
```

Rules:

- A **tap** is: the count reaches `fingers` (or more), then returns to zero within
  `maxTapDuration` of first reaching it. Intermediate ramp values are ignored.
- Four fingers held longer than `maxTapDuration` is not a tap (it is a rest or a swipe);
  the pending first tap, if any, is discarded.
- A lift to zero that never reached `fingers` (a one-finger tap between the two) discards
  the pending first tap.
- Two taps completing within `maxInterval` of each other fire; the detector then resets,
  so a triple tap fires once.

Tests use the real timestamps recorded by the spike as fixtures (one clean double tap,
a rest-then-lift that must not fire, a triple tap that fires once).

### 2. `TrackpadMonitor` (app, `Snip/Trackpad/TrackpadMonitor.swift`)

The only file that knows the private API.

- `init()` performs `dlopen` and `dlsym` for `MTDeviceCreateList`,
  `MTRegisterContactFrameCallback`, `MTUnregisterContactFrameCallback`, `MTDeviceStart`,
  `MTDeviceStop`. Any failure sets `isAvailable = false`; nothing else changes.
- `start(onDoubleTap: @escaping () -> Void)` registers the frame callback on every
  device, feeds `TapDetector` on the callback's thread, and dispatches `onDoubleTap` to
  main. `stop()` unregisters and stops the devices.
- Started once at launch when available, regardless of the current binding. Frames are
  cheap and the engine decides whether a tap means anything.
- Contact frames do not need the Accessibility grant. Opening and consuming events does,
  and the engine already guards that.

### 3. `TriggerBinding.fourFingerDoubleTap` (SnipKit)

A new case with no payload. `mouseDownOpens`, `keyOpens`, `isKeyCode`, `isMouseButton`
return false; `keyCode` and `mouseButtonNumber` return nil. Codable round-trip is tested.
The label is "Four-Finger Double Tap".

Per-app routing needs no change: `routing.config(for:)` returns whichever binding is
armed for the frontmost app, and the engine opens a latched ring only when that binding
is `.fourFingerDoubleTap`. Suppression rules therefore silence the tap in an app just as
they silence a button.

### 4. Latched session in `EventTapEngine`

- `OpenTrigger` gains `.latched`.
- `func openLatchedSession()` is called on main by the monitor callback. Engine state is
  owned by the tap thread, so the call hops onto `tapRunLoop` with
  `CFRunLoopPerformBlock` + `CFRunLoopWakeUp`. On the tap thread it checks
  `armedBinding == .fourFingerDoubleTap` and `!isOpen`, reads the cursor with
  `CGEvent(source: nil)?.location`, sets `openTrigger = .latched`, and blooms. No
  watchdog is armed (nothing is held).
- `handle` gains three cases:
  - `.mouseMoved where openTrigger == .latched`: update selection, pass through.
  - `.leftMouseDown where openTrigger == .latched`: `commit()`, set
    `swallowNextLeftUp = true`, consume.
  - `.leftMouseUp where swallowNextLeftUp`: clear the flag, consume.
  - `.keyDown where openTrigger == .latched` and keycode 53 (Escape): `closeAndCancel()`,
    consume.
- The event mask adds `leftMouseDown` and `leftMouseUp`. Outside a latched session they
  fall through to `default` and pass untouched.

### 5. Trigger settings

- `Gesture` gains `.fourFingerTap` ("Four-finger tap"). Choosing it sets the binding and
  label directly; the Trigger row shows the static text "Double tap the trackpad with four
  fingers" instead of a Record button.
- The segment is offered only when `TrackpadMonitor.isAvailable`. If a stored config
  already uses the binding on a machine where it is unavailable, the footer says so and
  the ring simply never opens from the trackpad.
- Footer text for the gesture: "Double tap the trackpad with four fingers: the ring opens
  under the cursor and stays open. Move to a wedge and click to insert. Press Escape to
  cancel."
- The per-app rule editor (Apps pane) keeps its hold / double-click menu and Record flow
  unchanged: a per-app custom trigger stays a key or a button in this version. Suppression
  rules still silence the tap in that app.

## Risks and how they are contained

- **Private API.** Isolated in one file, loaded at runtime, and every failure degrades to
  today's behavior. Snip ships outside the App Store and is notarized; other shipping
  utilities take the same route.
- **Accidental taps.** Four fingers is not a default system gesture, and the tap must be
  brief and repeated, so resting a hand or a four-finger swipe does not fire. The
  thresholds are constants in `TapDetector`, tuned from the spike.
- **Consumed clicks.** Only the commit click and its mouse-up are consumed, only during a
  latched session.

## Testing

- SnipKit: `TapDetectorTests` (spike fixtures), `TriggerConfigTests` (Codable),
  `TriggerRoutingTests` (the new binding routes and suppresses like any other).
- App: `xcodebuild` builds clean. Manual run with a real trackpad: open, move, click to
  insert; open, Escape; open, click on hub; tap in a suppressed app does nothing; tap
  while the ring is already open does nothing.
- README gains the gesture in the trigger bullet.

## Revision 2026-09-06 (after first build)

Alex: the tap and the mouse/key trigger are not exclusive. Changes from the design above:

- No `TriggerBinding.fourFingerDoubleTap`. `TriggerConfig` gains `trackpadDoubleTap: Bool`
  (default off; a stored config without the key decodes as off, so an update never resets a
  trigger).
- `TriggerRouting.opensOnTrackpadTap(for:)` is `global.trackpadDoubleTap && config(for:) != nil`:
  the switch is global, a per-app custom trigger keeps it, a suppress rule silences it.
- The engine's latched open checks that predicate; `heldBinding` stays nil for a latched ring.
- Settings: the Gesture segments stay Hold / Double-click; a "Four-finger double tap" switch row
  sits under Trigger, shown only where `TrackpadMonitor.isSupported`. The footer appends a
  sentence about the tap while the switch is on.
