import Foundation
import OutlinesCore

// Autoverificação do GestureEngine. Sem XCTest: é um executável (make check).

var failures = 0
var passes = 0

func check(_ cond: Bool, _ name: String, _ events: [GestureEvent] = []) {
    if cond {
        passes += 1
        print("ok      \(name)")
    } else {
        failures += 1
        print("FALHOU  \(name)")
        print("        eventos: \(events)")
    }
}

/// Resultado de tocar uma sequência de frames.
struct Play {
    var events: [GestureEvent] = []
    /// `capturing` após cada frame; o último item é o frame de levantar o dedo.
    var caps: [Bool] = []
    /// `capturing` no último frame com toque (antes de levantar o dedo).
    var lastTouchCapturing: Bool { caps.count >= 2 ? caps[caps.count - 2] : false }
}

/// Toca os frames com passo de 0.01 s a partir de t0 e termina com frame vazio (dedo levantado).
func play(_ engine: GestureEngine, _ frames: [[Touch]], t0: Double = 0) -> Play {
    var r = Play()
    var t = t0
    for f in frames {
        r.events += engine.process(f, time: t)
        r.caps.append(engine.capturing)
        t += 0.01
    }
    r.events += engine.process([], time: t)
    r.caps.append(engine.capturing)
    return r
}

/// Um dedo indo de `a` até `b` em `steps` intervalos (steps + 1 frames, incluindo as pontas).
func line(id: Int = 1, from a: (x: Double, y: Double), to b: (x: Double, y: Double), steps n: Int) -> [[Touch]] {
    (0...n).map { i in
        let f = Double(i) / Double(n)
        return [Touch(id: id, x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)]
    }
}

/// Toque parado de 3 frames em (x, y).
func tap(id: Int, x: Double, y: Double) -> [[Touch]] {
    Array(repeating: [Touch(id: id, x: x, y: y)], count: 3)
}

func slideSum(_ evs: [GestureEvent], _ edge: Edge) -> Int {
    var s = 0
    for e in evs {
        if case let .slide(ed, steps) = e, ed == edge { s += steps }
    }
    return s
}

/// True se todos os eventos são .slide nesta borda (e há pelo menos um não exigido: vazio também passa).
func onlySlide(_ evs: [GestureEvent], _ edge: Edge) -> Bool {
    evs.allSatisfy { e in
        if case let .slide(ed, _) = e { return ed == edge }
        return false
    }
}

// a) Borda direita, dedo sobe de 0.40 para 0.60 em 20 frames.
do {
    let e = GestureEngine()
    let r = play(e, line(from: (0.98, 0.40), to: (0.98, 0.60), steps: 20))
    let s = slideSum(r.events, .right)
    check(s > 0 && onlySlide(r.events, .right), "a) borda direita sobe: slide(.right) soma \(s) > 0, sem outros eventos", r.events)
}

// b) Borda esquerda, dedo desce de 0.60 para 0.40.
do {
    let e = GestureEngine()
    let r = play(e, line(from: (0.02, 0.60), to: (0.02, 0.40), steps: 20))
    let s = slideSum(r.events, .left)
    check(s < 0 && onlySlide(r.events, .left), "b) borda esquerda desce: slide(.left) soma \(s) < 0, sem outros eventos", r.events)
}

// c) Topo, dedo vai da esquerda para a direita (x 0.3 -> 0.6).
do {
    let e = GestureEngine()
    let r = play(e, line(from: (0.3, 0.97), to: (0.6, 0.97), steps: 30))
    let s = slideSum(r.events, .top)
    check(s > 0 && onlySlide(r.events, .top), "c) topo: slide(.top) soma \(s) > 0, sem outros eventos", r.events)
}

// d1) Base, x 0.3 -> 0.6: exatamente um swipe(+1).
do {
    let e = GestureEngine()
    let r = play(e, line(from: (0.3, 0.03), to: (0.6, 0.03), steps: 30))
    check(r.events == [.swipe(direction: 1)], "d1) base x 0.3->0.6: exatamente um swipe(direction: 1)", r.events)
}

// d2) Base, x 0.7 -> 0.4: exatamente um swipe(-1).
do {
    let e = GestureEngine()
    let r = play(e, line(from: (0.7, 0.03), to: (0.4, 0.03), steps: 30))
    check(r.events == [.swipe(direction: -1)], "d2) base x 0.7->0.4: exatamente um swipe(direction: -1)", r.events)
}

// e) Meio do trackpad: nenhum evento e capturing sempre false.
do {
    let e = GestureEngine()
    let r = play(e, line(from: (0.5, 0.5), to: (0.6, 0.6), steps: 10))
    let neverCaptured = r.caps.allSatisfy { !$0 }
    check(r.events.isEmpty && neverCaptured, "e) meio do trackpad: nenhum evento, capturing sempre false", r.events)
}

// f) Borda direita mas o dedo entra para dentro (x 0.98 -> 0.80): nenhum evento, capturing termina false.
do {
    let e = GestureEngine()
    let r = play(e, line(from: (0.98, 0.5), to: (0.80, 0.5), steps: 18))
    check(r.events.isEmpty && r.lastTouchCapturing == false, "f) borda direita com escape para dentro: nenhum evento, capturing false ao fim", r.events)
}

// g) Toque duplo no canto superior esquerdo: dois toques de 3 frames separados por 0.15 s.
do {
    let e = GestureEngine()
    let first = play(e, tap(id: 1, x: 0.03, y: 0.97), t0: 0)
    // O primeiro toque termina em 0.03 s; o segundo começa 0.15 s depois, em 0.18 s.
    let second = play(e, tap(id: 2, x: 0.03, y: 0.97), t0: 0.18)
    check(first.events.isEmpty && second.events == [.doubleTap(.topLeft)],
          "g) toque duplo no canto superior esquerdo: exatamente um doubleTap(.topLeft) no segundo levantamento",
          first.events + second.events)
}

// h) Dois toques no mesmo canto separados por 0.8 s: nenhum doubleTap.
do {
    let e = GestureEngine()
    let first = play(e, tap(id: 1, x: 0.03, y: 0.97), t0: 0)
    let second = play(e, tap(id: 2, x: 0.03, y: 0.97), t0: 0.8)
    let all = first.events + second.events
    let hasDouble = all.contains { if case .doubleTap = $0 { return true } else { return false } }
    check(!hasDouble, "h) toques separados por 0.8 s: nenhum doubleTap", all)
}

// i) Dois dedos simultâneos na borda direita subindo: nenhum evento.
do {
    let e = GestureEngine()
    var frames: [[Touch]] = []
    for i in 0...20 {
        let y = 0.40 + Double(i) * 0.01
        frames.append([Touch(id: 1, x: 0.98, y: y), Touch(id: 2, x: 0.98, y: y)])
    }
    let r = play(e, frames)
    check(r.events.isEmpty, "i) dois dedos simultâneos na borda direita: nenhum evento", r.events)
}

// j) Canto inferior direito subindo verticalmente até y 0.3: vira slide(.right).
do {
    let e = GestureEngine()
    let r = play(e, line(from: (0.97, 0.03), to: (0.97, 0.30), steps: 27))
    let s = slideSum(r.events, .right)
    check(s > 0 && onlySlide(r.events, .right), "j) canto inferior direito sobe: vira slide(.right) soma \(s) > 0", r.events)
}

// k) capturing == true no meio de um slide na borda direita.
do {
    let e = GestureEngine()
    let r = play(e, line(from: (0.98, 0.40), to: (0.98, 0.60), steps: 20))
    check(r.caps[10] == true, "k) capturing true no meio do slide na borda direita", r.events)
}

// l) Clique físico no meio de um slide: nada depois do veto, capturing false.
do {
    let e = GestureEngine()
    let frames = line(from: (0.98, 0.40), to: (0.98, 0.60), steps: 20)
    var evs: [GestureEvent] = []
    for (i, f) in frames.enumerated() { evs += e.process(f, time: Double(i) * 0.01, vetoed: i >= 3) }
    evs += e.process([], time: 0.3)
    check(evs.isEmpty && !e.capturing, "l) veto (clique) cancela o slide", evs)
}

// m) Duplo clique físico no canto: segundo toque vetado → nenhum doubleTap.
do {
    let e = GestureEngine()
    var evs = play(e, tap(id: 1, x: 0.97, y: 0.03)).events
    for i in 0..<3 { evs += e.process([Touch(id: 2, x: 0.97, y: 0.03)], time: 0.2 + Double(i) * 0.01, vetoed: i >= 1) }
    evs += e.process([], time: 0.25)
    check(evs.isEmpty, "m) toque vetado no canto não gera doubleTap", evs)
}

// n) Cantos para o duplo clique físico.
do {
    let c = EngineConfig()
    check(c.corner(at: Touch(id: 1, x: 0.02, y: 0.95)) == .topLeft && c.corner(at: Touch(id: 1, x: 0.95, y: 0.05)) == .bottomRight
          && c.corner(at: Touch(id: 1, x: 0.97, y: 0.94)) == .topRight
          && c.corner(at: Touch(id: 1, x: 0.5, y: 0.95)) == nil, "n) corner(at:) classifica cantos")
}

print("---")
print("\(passes) ok, \(failures) falha(s)")
if failures > 0 { exit(1) }
