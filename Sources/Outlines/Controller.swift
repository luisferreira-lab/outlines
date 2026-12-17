import AppKit
import ApplicationServices
import OutlinesCore

/// Glue: multitouch frames → gesture engine → system actions, HUD and haptics.
@MainActor final class Controller {
    static let shared = Controller()

    private(set) var lastDebugLine = "Aguardando toques…"
    private var multitouch: Multitouch!
    private var tap: EventTap!
    private var deviceCount = 0
    private var captureStart: CGPoint?
    private var firedDuringCapture = false
    private var permissionTimer: Timer?
    private var lastCornerClick: (corner: Corner, time: TimeInterval)?
    private var swallowNextUp = false
    /// True after Bordas showed the desktop and nothing has restored the windows yet.
    private var desktopShown = false

    private init() {}

    var accessibilityTrusted: Bool { AXIsProcessTrusted() }

    func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func start() {
        multitouch = Multitouch { [weak self] events, capturing in
            MainActor.assumeIsolated { self?.handle(events, capturing: capturing) }
        }
        tap = EventTap(shouldBlock: { [weak multitouch] in multitouch?.capturing ?? false },
                       onClick: { type in MainActor.assumeIsolated { Controller.shared.click(type) } })

        applySettings()
        deviceCount = multitouch.start()
        let login = LoginItem.isEnabled ? "ativo" : "desligado"
        Log.write("start: \(deviceCount) dispositivo(s) multitouch, acessibilidade=\(accessibilityTrusted), abrir ao iniciar=\(login)")
        lastDebugLine = deviceCount > 0 ? "Trackpad conectado" : "Nenhum trackpad encontrado"

        startTapWhenTrusted()

        var lastFrames = 0
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            MainActor.assumeIsolated {
                let n = Controller.shared.multitouch.framesSeen
                if n != lastFrames { Log.write("frames recebidos: \(n)"); lastFrames = n }
            }
        }

        NotificationCenter.default.addObserver(forName: .outlinesSettingsChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Controller.shared.applySettings() }
        }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Controller.shared.restartDevices(reason: "wake") }
        }
        ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Controller.shared.restartDevices(reason: "session") }
        }
    }

    private func restartDevices(reason: String) {
        multitouch.restart()
        Log.write("restart (\(reason))")
    }

    private func applySettings() {
        let s = SettingsStore.shared.settings
        multitouch.update(config: s.engine)
        multitouch.enabled = s.enabled
    }

    /// The event tap needs Accessibility; poll until the user grants it.
    private func startTapWhenTrusted() {
        if accessibilityTrusted, tap.start() { Log.write("event tap ativo"); return }
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { t in
            MainActor.assumeIsolated {
                let c = Controller.shared
                if c.accessibilityTrusted, c.tap.start() {
                    Log.write("event tap ativo")
                    t.invalidate()
                }
            }
        }
    }

    // MARK: Physical double-click in a corner

    /// With tap-to-click off the user presses the trackpad. A double click with the finger in a
    /// corner that has an action runs it: the first click passes through as a normal single
    /// click, the second (down + up) is swallowed so nothing gets double-clicked.
    /// Corners without an action never interfere with clicks.
    fileprivate func click(_ type: CGEventType) -> Bool {
        if type == .leftMouseUp {
            if swallowNextUp { swallowNextUp = false; return true }
            return false
        }
        let s = SettingsStore.shared.settings
        guard s.enabled, let t = multitouch.singleTouch, let c = s.engine.corner(at: t),
              s.action(for: c) != .none else {
            lastCornerClick = nil
            if type == .leftMouseDown { desktopShown = false }  // any other click brings the windows back
            return false
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastCornerClick, last.corner == c, now - last.time <= s.engine.doubleTapWindow {
            lastCornerClick = nil
            swallowNextUp = true
            perform(.doubleTap(c), viaClick: true)
            return true
        }
        lastCornerClick = (c, now)
        // A lone click (no second one in time) also restores the windows if the desktop was shown.
        DispatchQueue.main.asyncAfter(deadline: .now() + s.engine.doubleTapWindow + 0.05) {
            MainActor.assumeIsolated {
                let me = Controller.shared
                if let l = me.lastCornerClick, l.time == now { me.desktopShown = false; me.lastCornerClick = nil }
            }
        }
        return false
    }

    // MARK: Gestures

    private func handle(_ events: [GestureEvent], capturing: Bool) {
        if capturing, captureStart == nil {
            captureStart = NSEvent.mouseLocation.flippedToCG
            firedDuringCapture = false
        }
        for e in events {
            if case .doubleTap = e {} else if captureStart != nil { Pointer.hide() }
            firedDuringCapture = true
            perform(e)
        }
        if !capturing, let start = captureStart {
            // Put the pointer back where the gesture began, but only for real gestures:
            // a touch that escaped toward the center was ordinary cursor movement.
            if firedDuringCapture { CGWarpMouseCursorPosition(start) }
            Pointer.show()
            captureStart = nil
        }
    }

    private func perform(_ e: GestureEvent, viaClick: Bool = false) {
        let s = SettingsStore.shared.settings
        switch e {
        case let .slide(edge, steps):
            switch EdgeRole.role(for: edge) {
            case .volume:
                let v = SystemControls.adjustVolume(steps: steps)
                HUD.show(symbol: v <= 0.001 ? "speaker.slash.fill" : (v < 0.34 ? "speaker.wave.1.fill" : (v < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")),
                         title: "Volume", level: v)
                note("volume \(steps > 0 ? "+" : "")\(steps) → \(pct(v))")
            case .screenBrightness:
                let b = SystemControls.adjustScreenBrightness(steps: steps)
                HUD.show(symbol: "sun.max.fill", title: "Brilho", level: b)
                note("brilho \(steps) → \(b.map(pct) ?? "indisponível")")
            case .keyboardBrightness:
                let b = SystemControls.adjustKeyboardBrightness(steps: steps)
                HUD.show(symbol: "light.max", title: "Luz do teclado", level: b)
                note("teclado \(steps) → \(b.map(pct) ?? "indisponível")")
            case .tracks:
                break
            }
            if s.haptics { haptic() }

        case let .swipe(direction):
            SystemControls.postMediaKey(direction > 0 ? 17 : 18)
            HUD.show(symbol: direction > 0 ? "forward.fill" : "backward.fill",
                     title: direction > 0 ? "Próxima" : "Anterior", level: nil)
            note(direction > 0 ? "próxima música" : "música anterior")
            if s.haptics { haptic() }

        case let .doubleTap(corner):
            let action = s.action(for: corner)
            note("toque duplo \(corner.rawValue): \(action.label)")
            if action != .none {
                if s.haptics { haptic() }
                if action == .preset(.showDesktop) {
                    // With a physical double click the first click lands on the wallpaper and
                    // already restores the windows; pressing F11 again would hide them anew.
                    if viaClick && desktopShown { desktopShown = false; note("janelas restauradas"); return }
                    desktopShown.toggle()
                }
                CornerRunner.run(action)
            }
        }
    }

    private func haptic() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func note(_ line: String) {
        lastDebugLine = line
        Log.write(line)
    }

    private func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
}

private extension CGPoint {
    /// AppKit (origin bottom-left of main screen) → Quartz (origin top-left).
    var flippedToCG: CGPoint {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: x, y: h - y)
    }
}

/// Small append-only log at ~/Library/Logs/Outlines.log (rotated at 512 KB).
enum Log {
    private static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Outlines.log")
    private static let fmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"; return f
    }()

    static func write(_ line: String) {
        let text = "\(fmt.string(from: Date())) \(line)\n"
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           (attrs[.size] as? Int ?? 0) > 512 * 1024 {
            try? FileManager.default.removeItem(at: url)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(text.data(using: .utf8)!); try? h.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
