import AppKit
import CoreAudio
import AudioToolbox

/// Volume (CoreAudio), screen brightness (DisplayServices), keyboard backlight
/// (CoreBrightness) and synthetic key / media-key events.
/// Private frameworks are loaded at runtime with dlopen: there are no link stubs for them.
enum SystemControls {
    static let stepSize: Double = 1.0 / 16.0

    // MARK: Volume

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let st = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return st == noErr && id != 0 ? id : nil
    }

    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    static func volume() -> Double? {
        guard let dev = defaultOutputDevice() else { return nil }
        var v = Float32(0); var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(dev, &volumeAddress, 0, nil, &size, &v) == noErr else { return nil }
        return Double(v)
    }

    private static func setMute(_ on: Bool, device dev: AudioDeviceID) {
        var m = UInt32(on ? 1 : 0)
        AudioObjectSetPropertyData(dev, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
    }

    static func isMuted() -> Bool {
        guard let dev = defaultOutputDevice() else { return false }
        var m = UInt32(0); var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(dev, &muteAddress, 0, nil, &size, &m)
        return m != 0
    }

    @discardableResult
    static func adjustVolume(steps: Int) -> Double {
        guard let dev = defaultOutputDevice(), let cur = volume() else { return 0 }
        var v = Float32(quantize(cur + Double(steps) * stepSize))
        AudioObjectSetPropertyData(dev, &volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        setMute(v <= 0.001, device: dev)
        return Double(v)
    }

    @discardableResult
    static func toggleMute() -> Bool {
        guard let dev = defaultOutputDevice() else { return false }
        let now = !isMuted()
        setMute(now, device: dev)
        return now
    }

    // MARK: Screen brightness

    private typealias DSGet = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias DSSet = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let dsGet: DSGet? = displayServices.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: DSGet.self) }
    private static let dsSet: DSSet? = displayServices.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: DSSet.self) }

    /// The built-in panel if present, else the main display.
    private static func targetDisplay() -> CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8); var n = UInt32(0)
        CGGetOnlineDisplayList(8, &ids, &n)
        return ids.prefix(Int(n)).first(where: { CGDisplayIsBuiltin($0) != 0 }) ?? CGMainDisplayID()
    }

    static func adjustScreenBrightness(steps: Int) -> Double? {
        guard let get = dsGet, let set = dsSet else { return nil }
        let d = targetDisplay()
        var b: Float = 0
        guard get(d, &b) == 0 else { return nil }
        let nb = quantize(Double(b) + Double(steps) * stepSize)
        _ = set(d, Float(nb))
        return nb
    }

    // MARK: Keyboard backlight

    private static let keyboardClient: NSObject? = {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        guard let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        return cls.init()
    }()

    private static func keyboardID() -> UInt64? {
        guard let k = keyboardClient else { return nil }
        let sel = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard k.responds(to: sel), let ids = k.perform(sel)?.takeRetainedValue() as? [NSNumber] else { return nil }
        let builtIn = NSSelectorFromString("isKeyboardBuiltIn:")
        typealias IsBuiltIn = @convention(c) (AnyObject, Selector, UInt64) -> Bool
        if k.responds(to: builtIn) {
            let f = unsafeBitCast(k.method(for: builtIn), to: IsBuiltIn.self)
            if let id = ids.first(where: { f(k, builtIn, $0.uint64Value) }) { return id.uint64Value }
        }
        return ids.first?.uint64Value
    }

    static func adjustKeyboardBrightness(steps: Int) -> Double? {
        guard let k = keyboardClient, let id = keyboardID() else { return nil }
        let getSel = NSSelectorFromString("brightnessForKeyboard:")
        let setSel = NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:")
        guard k.responds(to: getSel), k.responds(to: setSel) else { return nil }
        typealias Get = @convention(c) (AnyObject, Selector, UInt64) -> Float
        typealias Set = @convention(c) (AnyObject, Selector, Float, Int32, Bool, UInt64) -> Bool
        let get = unsafeBitCast(k.method(for: getSel), to: Get.self)
        let set = unsafeBitCast(k.method(for: setSel), to: Set.self)
        let nb = quantize(Double(get(k, getSel, id)) + Double(steps) * stepSize)
        _ = set(k, setSel, Float(nb), 0, true, id)  // plain setBrightness:forKeyboard: does not stick
        return nb
    }

    // MARK: Synthetic keys

    static func postKey(_ keyCode: UInt16, flags: CGEventFlags = []) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    /// NX_KEYTYPE_*: 16 play/pause, 17 next, 18 previous, 7 mute.
    static func postMediaKey(_ nxKey: Int32) {
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((nxKey << 16) | ((down ? 0xa : 0xb) << 8))
            let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                        timestamp: 0, windowNumber: 0, context: nil,
                                        subtype: 8, data1: data1, data2: -1)
            ev?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    // MARK: Helpers

    /// Clamp to 0...1 and snap to the 1/16 grid so repeated steps stay tidy.
    private static func quantize(_ v: Double) -> Double {
        let snapped = (v / stepSize).rounded() * stepSize
        return min(1, max(0, snapped))
    }
}
