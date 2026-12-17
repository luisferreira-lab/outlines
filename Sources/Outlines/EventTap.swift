import AppKit

/// Holds the cursor still while a Outlines gesture owns the touch.
///
/// Two layers:
/// 1. An active CGEventTap that drops mouse-moved events while `shouldBlock()` is true
///    (needs the Accessibility permission).
/// 2. On gesture end, the Controller warps the cursor back to where it started, so even
///    if some movement leaked through, the pointer ends where the user left it.
final class EventTap {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let shouldBlock: () -> Bool
    /// Called on mouse down/up; return true to swallow the event.
    private let onClick: (CGEventType) -> Bool

    init(shouldBlock: @escaping () -> Bool, onClick: @escaping (CGEventType) -> Bool) {
        self.shouldBlock = shouldBlock; self.onClick = onClick
    }

    var isActive: Bool { tap != nil }

    /// Returns false if the tap could not be created (usually: no Accessibility permission yet).
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask = (1 << CGEventType.mouseMoved.rawValue) | (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask), callback: eventTapCallback, userInfo: refcon) else { return false }
        tap = t
        source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }

    func stop() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil; source = nil
    }

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if type == .mouseMoved && shouldBlock() { return nil }
        if (type == .leftMouseDown || type == .leftMouseUp) && onClick(type) { return nil }
        return Unmanaged.passUnretained(event)
    }
}

private func eventTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    return Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
}
