import Foundation

/// Trackpad coordinates are normalized: x 0 = left, 1 = right; y 0 = bottom, 1 = top.
public struct Touch: Equatable, Sendable {
    public var id: Int
    public var x: Double
    public var y: Double
    public init(id: Int, x: Double, y: Double) { self.id = id; self.x = x; self.y = y }
}

public enum Edge: String, CaseIterable, Codable, Sendable {
    case left, right, top, bottom
}

public enum Corner: String, CaseIterable, Codable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight

    public var label: String {
        switch self {
        case .topLeft: return "Canto superior esquerdo"
        case .topRight: return "Canto superior direito"
        case .bottomLeft: return "Canto inferior esquerdo"
        case .bottomRight: return "Canto inferior direito"
        }
    }
}

/// What the engine reports to the app.
public enum GestureEvent: Equatable, Sendable {
    /// Slide along an edge. `steps` > 0 means up (left/right edges) or right (top edge).
    case slide(Edge, steps: Int)
    /// Bottom edge swipe: +1 next track, -1 previous track.
    case swipe(direction: Int)
    case doubleTap(Corner)
}

/// What each edge controls. Fixed by design; kept as data so the menu can show it.
public enum EdgeRole: String, Codable, Sendable {
    case volume, screenBrightness, keyboardBrightness, tracks

    public static func role(for edge: Edge) -> EdgeRole {
        switch edge {
        case .right: return .volume
        case .left: return .screenBrightness
        case .top: return .keyboardBrightness
        case .bottom: return .tracks
        }
    }

    public var label: String {
        switch self {
        case .volume: return "Volume"
        case .screenBrightness: return "Brilho da tela"
        case .keyboardBrightness: return "Luz do teclado"
        case .tracks: return "Próxima / anterior música"
        }
    }
}

/// Action bound to a corner double-tap.
public enum CornerAction: Codable, Equatable, Sendable {
    case none
    case preset(Preset)
    /// Runs a shortcut from the Shortcuts app by name.
    case shortcut(name: String)
    /// Opens an app (absolute path to the .app bundle).
    case openApp(path: String)
    /// Key combination: virtual key code + modifier flags (CGEventFlags raw value).
    case keys(keyCode: UInt16, modifiers: UInt64, display: String)
    /// Shell command run with /bin/zsh -lc.
    case shell(command: String)

    public enum Preset: String, Codable, CaseIterable, Sendable {
        case missionControl, showDesktop, launchpad, lockScreen, screenshot, playPause, mute, sleepDisplay

        public var label: String {
            switch self {
            case .missionControl: return "Mission Control"
            case .showDesktop: return "Mostrar área de trabalho"
            case .launchpad: return "Apps (Launchpad)"
            case .lockScreen: return "Bloquear tela"
            case .screenshot: return "Captura de tela (seleção)"
            case .playPause: return "Tocar / pausar música"
            case .mute: return "Silenciar"
            case .sleepDisplay: return "Desligar a tela"
            }
        }
    }

    public var label: String {
        switch self {
        case .none: return "Nada"
        case .preset(let p): return p.label
        case .shortcut(let n): return "Atalho: \(n)"
        case .openApp(let p): return "Abrir \((p as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: ""))"
        case .keys(_, _, let d): return "Teclas: \(d)"
        case .shell(let c): return "Comando: \(c.prefix(30))"
        }
    }
}

/// Tunables for the gesture engine. All lengths are fractions of the trackpad (0...1).
public struct EngineConfig: Codable, Equatable, Sendable {
    /// Width of the left/right edge strips.
    public var sideEdge: Double = 0.07
    /// Height of the top/bottom edge strips.
    public var topBottomEdge: Double = 0.09
    /// Size of the corner squares (both axes).
    public var corner: Double = 0.20
    /// Distance along the edge per volume/brightness step.
    public var stepLength: Double = 0.045
    /// Movement along the edge before the slide locks in.
    public var lockDistance: Double = 0.02
    /// Movement away from the edge (perpendicular) that cancels a pending slide.
    public var escapeDistance: Double = 0.08
    /// Horizontal distance for a bottom swipe to change tracks.
    public var swipeDistance: Double = 0.18
    /// Max duration and movement of a tap.
    public var tapMaxDuration: Double = 0.30
    public var tapMaxMove: Double = 0.06
    /// Max gap between the two taps of a double tap.
    public var doubleTapWindow: Double = 0.40

    public init() {}

    /// Corner square containing the touch, if any.
    public func corner(at t: Touch) -> Corner? {
        let left = t.x <= corner, right = t.x >= 1 - corner, bottom = t.y <= corner, top = t.y >= 1 - corner
        if top && left { return .topLeft }
        if top && right { return .topRight }
        if bottom && left { return .bottomLeft }
        if bottom && right { return .bottomRight }
        return nil
    }
}

/// Everything the user can configure. Persisted as JSON in UserDefaults by the app.
public struct Settings: Codable, Equatable, Sendable {
    public var enabled: Bool = true
    public var engine = EngineConfig()
    public var cornerActions: [Corner: CornerAction] = [:]
    public var showHUD: Bool = true
    public var haptics: Bool = true

    public init() {}

    public func action(for corner: Corner) -> CornerAction { cornerActions[corner] ?? .none }
}
