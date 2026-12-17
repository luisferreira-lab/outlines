import AppKit

@MainActor enum HUD {
    private static var panel: NSPanel?
    private static var symbolView: NSImageView?
    private static var titleLabel: NSTextField?
    private static var levelView: LevelBar?
    private static var hideTimer: Timer?

    private final class LevelBar: NSView {
        var level: Double = 0 { didSet { needsDisplay = true } }
        override func draw(_ dirtyRect: NSRect) {
            let n = 16
            let gap: CGFloat = 2
            let w = (bounds.width - gap * CGFloat(n - 1)) / CGFloat(n)
            let filled = Int((level.clamped01 * Double(n)).rounded())
            for i in 0..<n {
                let r = NSRect(x: CGFloat(i) * (w + gap), y: 0, width: w, height: bounds.height)
                (i < filled ? NSColor.white : NSColor.white.withAlphaComponent(0.25)).setFill()
                NSBezierPath(roundedRect: r, xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
    }

    private static func build() -> NSPanel {
        let size = NSSize(width: 200, height: 200)
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let fx = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        fx.material = .hudWindow
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 18
        fx.layer?.masksToBounds = true
        p.contentView = fx

        let img = NSImageView(frame: NSRect(x: 50, y: 85, width: 100, height: 90))
        img.imageScaling = .scaleProportionallyUpOrDown
        img.contentTintColor = .white
        fx.addSubview(img)

        let label = NSTextField(labelWithString: "")
        label.frame = NSRect(x: 10, y: 52, width: 180, height: 22)
        label.alignment = .center
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        fx.addSubview(label)

        let bar = LevelBar(frame: NSRect(x: 20, y: 28, width: 160, height: 8))
        fx.addSubview(bar)

        symbolView = img; titleLabel = label; levelView = bar
        return p
    }

    static func show(symbol: String, title: String, level: Double?) {
        guard SettingsStore.shared.settings.showHUD else { return }
        let p = panel ?? build()
        panel = p

        let cfg = NSImage.SymbolConfiguration(pointSize: 60, weight: .regular)
        symbolView?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(cfg)
        titleLabel?.stringValue = title
        if let level {
            levelView?.level = level
            levelView?.isHidden = false
        } else {
            levelView?.isHidden = true
        }

        if let screen = NSScreen.main {
            let f = screen.frame
            let origin = NSPoint(x: f.midX - 100, y: f.minY + f.height / 3 - 100)
            p.setFrameOrigin(origin)
        }

        hideTimer?.invalidate()
        p.alphaValue = 1
        p.orderFrontRegardless()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { _ in
            MainActor.assumeIsolated {
                guard let p = HUD.panel else { return }
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.3
                    p.animator().alphaValue = 0
                }, completionHandler: {
                    MainActor.assumeIsolated {
                        if p.alphaValue == 0 { p.orderOut(nil) }
                    }
                })
            }
        }
    }
}

private extension Double {
    var clamped01: Double { Swift.min(1, Swift.max(0, self)) }
}
