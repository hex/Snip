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
    private typealias Start = @convention(c) (DeviceRef?, Int32) -> Int32

    private static let frameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

    /// Whether the framework loads and exports what we need. Checked once; the Trigger pane hides
    /// the gesture when this is false.
    static let isSupported: Bool = TrackpadMonitor() != nil

    private let createList: CreateList
    private let register: Register
    private let startDevice: Start

    // The C callback cannot capture context, so the running monitor is reached through a static,
    // which is also what keeps it alive. One monitor exists per process; it runs for the app's life.
    private static var active: TrackpadMonitor?
    private var detector = TapDetector()
    private var onDoubleTap: (() -> Void)?

    init?() {
        guard let handle = dlopen(Self.frameworkPath, RTLD_NOW),
              let create = dlsym(handle, "MTDeviceCreateList"),
              let reg = dlsym(handle, "MTRegisterContactFrameCallback"),
              let start = dlsym(handle, "MTDeviceStart") else { return nil }
        createList = unsafeBitCast(create, to: CreateList.self)
        register = unsafeBitCast(reg, to: Register.self)
        startDevice = unsafeBitCast(start, to: Start.self)
    }

    /// The frame callback runs on the framework's own thread; the double-tap callback is delivered on main.
    func start(onDoubleTap: @escaping () -> Void) {
        guard Self.active == nil, let list = createList()?.takeRetainedValue() else { return }
        self.onDoubleTap = onDoubleTap
        Self.active = self
        for index in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = DeviceRef(mutating: raw)
            register(device, Self.frameCallback)
            _ = startDevice(device, 0)
        }
    }

    private static let frameCallback: FrameCallback = { _, _, fingerCount, timestamp, _ in
        guard let monitor = active else { return 0 }
        if monitor.detector.feed(fingerCount: Int(fingerCount), at: timestamp) {
            DispatchQueue.main.async { monitor.onDoubleTap?() }
        }
        return 0
    }
}
