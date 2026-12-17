import Foundation
import CoreGraphics
import OutlinesCore

/// Raw trackpad contacts through the private MultitouchSupport framework (loaded at runtime).
///
/// Contact record layout (96 bytes, verified on macOS 26.6 with a probe):
///   0 Int32 frame | 8 Double timestamp | 16 Int32 identifier | 20 Int32 state
///   32 Float x | 36 Float y  (normalized: x 0 left→1 right, y 0 bottom→1 top)
/// state 3 = touch begins, 4 = touching; 1-2 hover, 5-7 lifting.
final class Multitouch {
    typealias Handler = (_ events: [GestureEvent], _ capturing: Bool) -> Void

    private typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (UnsafeMutableRawPointer, Callback) -> Void
    private typealias StartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
    private typealias StopFn = @convention(c) (UnsafeMutableRawPointer) -> Int32

    private static let stride = 96
    static let palmSize: Float = 2.0
    static let typingQuiet: Double = 0.5
    /// The C callback cannot capture context, so it goes through this.
    fileprivate static var current: Multitouch?

    private let lock = NSLock()
    private let engine = GestureEngine()
    private var newConfig: EngineConfig?
    private var _enabled = true
    private var _capturing = false
    private var devices: [UnsafeMutableRawPointer] = []
    private var deviceList: CFArray?
    private var handler: Handler
    private var frameCount = 0
    private var touchStart: (x: Double, y: Double, t: Double)?
    private var touchMove = 0.0
    private var lastVetoed = false
    private var _singleTouch: Touch?
    /// The only finger on the trackpad right now, if exactly one (read from the event tap).
    var singleTouch: Touch? { lock.lock(); defer { lock.unlock() }; return _singleTouch }
    var framesSeen: Int { lock.lock(); defer { lock.unlock() }; return frameCount }

    private let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)

    init(handler: @escaping Handler) { self.handler = handler }

    /// Read from any thread (event tap).
    var capturing: Bool { lock.lock(); defer { lock.unlock() }; return _capturing }

    var enabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _enabled }
        set { lock.lock(); _enabled = newValue; if !newValue { _capturing = false }; lock.unlock() }
    }

    func update(config: EngineConfig) { lock.lock(); newConfig = config; lock.unlock() }

    @discardableResult
    func start() -> Int {
        guard let lib,
              let c = dlsym(lib, "MTDeviceCreateList"),
              let r = dlsym(lib, "MTRegisterContactFrameCallback"),
              let s = dlsym(lib, "MTDeviceStart") else { return 0 }
        let createList = unsafeBitCast(c, to: CreateList.self)
        let register = unsafeBitCast(r, to: Register.self)
        let startDevice = unsafeBitCast(s, to: StartFn.self)

        Multitouch.current = self
        guard let list = createList()?.takeRetainedValue() else { return 0 }
        deviceList = list  // keep the devices alive
        devices = (0..<CFArrayGetCount(list)).compactMap {
            UnsafeMutableRawPointer(mutating: CFArrayGetValueAtIndex(list, $0))
        }
        for d in devices {
            register(d, contactCallback)
            _ = startDevice(d, 0)
        }
        return devices.count
    }

    func stop() {
        if let lib, let s = dlsym(lib, "MTDeviceStop") {
            let stopDevice = unsafeBitCast(s, to: StopFn.self)
            for d in devices { _ = stopDevice(d) }
        }
        if let lib, let u = dlsym(lib, "MTUnregisterContactFrameCallback") {
            let unregister = unsafeBitCast(u, to: Register.self)
            for d in devices { unregister(d, contactCallback) }
        }
        devices = []; deviceList = nil
        lock.lock(); _capturing = false; lock.unlock()
        engine.reset()
    }

    func restart() { stop(); start() }

    /// Runs on the MultitouchSupport thread.
    fileprivate func frame(_ data: UnsafeRawPointer?, count: Int32) {
        lock.lock()
        if let c = newConfig { engine.config = c; newConfig = nil }
        let on = _enabled
        frameCount += 1
        lock.unlock()
        guard on else { return }

        var touches: [Touch] = []
        var palm = false
        if let data, count > 0 {
            for i in 0..<Int(count) {
                let base = i * Multitouch.stride
                let state = data.load(fromByteOffset: base + 20, as: Int32.self)
                guard state == 3 || state == 4 else { continue }
                // contact size @48: fingers measured 1.1-1.3; palms are much larger.
                if data.load(fromByteOffset: base + 48, as: Float.self) > Multitouch.palmSize { palm = true }
                touches.append(Touch(
                    id: Int(data.load(fromByteOffset: base + 16, as: Int32.self)),
                    x: Double(data.load(fromByteOffset: base + 32, as: Float.self)),
                    y: Double(data.load(fromByteOffset: base + 36, as: Float.self))))
            }
        }
        // Diagnostics: log every short touch (possible tap) with where it landed.
        let now = ProcessInfo.processInfo.systemUptime
        if touches.count == 1 {
            if touchStart == nil { touchStart = (touches[0].x, touches[0].y, now); touchMove = 0 }
            else if let st = touchStart { touchMove = max(touchMove, abs(touches[0].x - st.x), abs(touches[0].y - st.y)) }
        }
        if touches.isEmpty, let st = touchStart {
            touchStart = nil
        }
        if touches.count > 1 { touchStart = (-1, -1, -10) }
        let wasCapturing = engine.capturing
        // Not ours: a physical click (button down), a palm, or a touch right after typing.
        let clicking = CGEventSource.buttonState(.combinedSessionState, button: .left)
        let typing = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < Multitouch.typingQuiet
        let vetoed = !touches.isEmpty && (clicking || palm || (typing && !engine.capturing))
        let events = engine.process(touches, time: ProcessInfo.processInfo.systemUptime, vetoed: vetoed)
        let nowCapturing = engine.capturing
        lock.lock(); _capturing = nowCapturing; _singleTouch = touches.count == 1 ? touches[0] : nil; lock.unlock()

        if !events.isEmpty || wasCapturing != nowCapturing {
            let h = handler
            DispatchQueue.main.async { h(events, nowCapturing) }
        }
    }
}

private let contactCallback: @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32 = { _, data, count, _, _ in
    Multitouch.current?.frame(data, count: count)
    return 0
}
