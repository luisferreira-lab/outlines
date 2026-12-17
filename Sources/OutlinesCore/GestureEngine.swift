import Foundation

/// Pure, single-threaded gesture classifier. Feed it every multitouch frame;
/// it returns the gestures recognized in that frame.
///
/// Rules:
/// - Only one-finger touches count. Two or more fingers cancel until all fingers lift.
/// - A touch must *start* inside an edge strip or corner square.
/// - Starting in a corner and moving turns into a slide/swipe along the edge the
///   movement follows; lifting quickly without moving is a tap. Two taps on the same
///   corner within `doubleTapWindow` produce `.doubleTap`.
/// - Moving away from the edge before the slide locks cancels it (normal cursor use).
public final class GestureEngine {
    public var config: EngineConfig

    /// True while the current touch belongs to Outlines: the app should hide cursor movement.
    public private(set) var capturing = false

    private enum Phase {
        case idle
        case ignored
        case cornerPending(Corner, start: Touch, t0: Double)
        case edgePending(Edge, start: Touch)
        case sliding(Edge, anchor: Double)
        case swiping(anchor: Double, fired: Bool)
    }

    private var phase: Phase = .idle
    private var trackedID: Int?
    private var lastTap: (corner: Corner, time: Double)?

    public init(config: EngineConfig = EngineConfig()) { self.config = config }

    public func reset() {
        phase = .idle; trackedID = nil; capturing = false
    }

    /// `vetoed`: the touch is not a Outlines gesture (physical click, palm, typing). Cancels
    /// the current touch until every finger lifts.
    public func process(_ touches: [Touch], time: Double, vetoed: Bool = false) -> [GestureEvent] {
        var out: [GestureEvent] = []

        if touches.isEmpty {
            if case let .cornerPending(corner, _, t0) = phase, time - t0 <= config.tapMaxDuration {
                if let last = lastTap, last.corner == corner, time - last.time <= config.doubleTapWindow {
                    out.append(.doubleTap(corner))
                    lastTap = nil
                } else {
                    lastTap = (corner, time)
                }
            }
            reset()
            return out
        }

        if vetoed {
            phase = .ignored; capturing = false; lastTap = nil
            if trackedID == nil { trackedID = -1 }
            return out
        }

        if touches.count > 1 {
            phase = .ignored; capturing = false; lastTap = nil
            if trackedID == nil { trackedID = -1 }  // stay cancelled until every finger lifts
            return out
        }

        let t = touches[0]
        if trackedID != t.id {
            // A new single touch (finger lifted and another landed in the same frame, or first frame).
            if case .ignored = phase, trackedID != nil { return out }  // still cancelled after multi-finger
            trackedID = t.id
            phase = classifyStart(t, time: time)
            capturing = isCapturingPhase
            return out
        }

        switch phase {
        case .idle, .ignored:
            break

        case let .cornerPending(corner, start, _):
            let dx = t.x - start.x, dy = t.y - start.y
            if max(abs(dx), abs(dy)) > config.tapMaxMove {
                lastTap = nil
                let edge = edgeFor(corner: corner, movingVertically: abs(dy) >= abs(dx))
                phase = .edgePending(edge, start: start)
                out += advanceEdgePending(edge, start: start, current: t)
            }

        case let .edgePending(edge, start):
            out += advanceEdgePending(edge, start: start, current: t)

        case let .sliding(edge, anchor):
            let pos = along(edge, t)
            let steps = Int((pos - anchor) / config.stepLength)
            if steps != 0 {
                out.append(.slide(edge, steps: steps))
                phase = .sliding(edge, anchor: anchor + Double(steps) * config.stepLength)
            }

        case let .swiping(anchor, fired):
            let dx = t.x - anchor
            if !fired, abs(dx) >= config.swipeDistance {
                out.append(.swipe(direction: dx > 0 ? 1 : -1))
                phase = .swiping(anchor: anchor, fired: true)
            }
        }
        capturing = isCapturingPhase
        return out
    }

    // MARK: - Helpers

    private var isCapturingPhase: Bool {
        switch phase {
        case .idle, .ignored: return false
        default: return true
        }
    }

    private func classifyStart(_ t: Touch, time: Double) -> Phase {
        let c = config.corner
        let left = t.x <= c, right = t.x >= 1 - c, bottom = t.y <= c, top = t.y >= 1 - c
        if top && left { return .cornerPending(.topLeft, start: t, t0: time) }
        if top && right { return .cornerPending(.topRight, start: t, t0: time) }
        if bottom && left { return .cornerPending(.bottomLeft, start: t, t0: time) }
        if bottom && right { return .cornerPending(.bottomRight, start: t, t0: time) }
        lastTap = nil
        if t.x <= config.sideEdge { return .edgePending(.left, start: t) }
        if t.x >= 1 - config.sideEdge { return .edgePending(.right, start: t) }
        if t.y >= 1 - config.topBottomEdge { return .edgePending(.top, start: t) }
        if t.y <= config.topBottomEdge { return .edgePending(.bottom, start: t) }
        return .ignored
    }

    private func edgeFor(corner: Corner, movingVertically: Bool) -> Edge {
        switch corner {
        case .topLeft: return movingVertically ? .left : .top
        case .topRight: return movingVertically ? .right : .top
        case .bottomLeft: return movingVertically ? .left : .bottom
        case .bottomRight: return movingVertically ? .right : .bottom
        }
    }

    /// Coordinate along the edge: y for side edges, x for top/bottom.
    private func along(_ edge: Edge, _ t: Touch) -> Double {
        (edge == .left || edge == .right) ? t.y : t.x
    }

    /// Distance moved away from the edge (toward the center).
    private func away(_ edge: Edge, start: Touch, _ t: Touch) -> Double {
        switch edge {
        case .left: return t.x - start.x
        case .right: return start.x - t.x
        case .top: return start.y - t.y
        case .bottom: return t.y - start.y
        }
    }

    private func advanceEdgePending(_ edge: Edge, start: Touch, current t: Touch) -> [GestureEvent] {
        if away(edge, start: start, t) > config.escapeDistance {
            phase = .ignored
            return []
        }
        let a0 = along(edge, start), a = along(edge, t)
        guard abs(a - a0) >= config.lockDistance else { return [] }
        if edge == .bottom {
            phase = .swiping(anchor: a0, fired: false)
        } else {
            phase = .sliding(edge, anchor: a0)
        }
        // Re-run the locked phase so a fast first frame still produces output.
        return process([t], time: 0)
    }
}
