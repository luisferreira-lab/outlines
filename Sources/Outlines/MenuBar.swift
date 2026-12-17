import AppKit
import ServiceManagement
import OutlinesCore

@MainActor final class MenuBar: NSObject, NSMenuDelegate {
    static let shared = MenuBar()

    private var statusItem: NSStatusItem?
    private var shortcutNames: [String]?
    private var shortcutsLoading = false

    private final class ActionItem: NSMenuItem {
        var handler: (() -> Void)?
    }

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "hand.point.up.left", accessibilityDescription: "Outlines")
            img?.isTemplate = true
            button.image = img
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        item.autosaveName = "OutlinesStatusItem"
        item.isVisible = true
        statusItem = item
        loadShortcuts()
    }

    /// Fallback when the icon is hidden (notch / full menu bar): reopening the app shows the menu at the cursor.
    func showMenuAtMouse() {
        guard let menu = statusItem?.menu else { return }
        NSApp.activate(ignoringOtherApps: true)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    // MARK: - Helpers

    private var store: SettingsStore { SettingsStore.shared }

    private func mutate(_ change: (inout Settings) -> Void) {
        var s = store.settings
        change(&s)
        store.settings = s
    }

    private func item(_ title: String, checked: Bool = false, enabled: Bool = true,
                      _ handler: (() -> Void)? = nil) -> NSMenuItem {
        let it = ActionItem(title: title, action: handler == nil ? nil : #selector(fire(_:)), keyEquivalent: "")
        it.handler = handler
        it.target = self
        it.state = checked ? .on : .off
        if handler == nil { it.isEnabled = enabled && false }
        else { it.isEnabled = enabled }
        return it
    }

    @objc private func fire(_ sender: NSMenuItem) {
        (sender as? ActionItem)?.handler?()
    }

    private func loadShortcuts() {
        guard !shortcutsLoading else { return }
        shortcutsLoading = true
        DispatchQueue.global(qos: .utility).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            proc.arguments = ["list"]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            var names: [String] = []
            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                names = (String(data: data, encoding: .utf8) ?? "")
                    .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            } catch {
                NSLog("Outlines: shortcuts list falhou: \(error)")
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    MenuBar.shared.shortcutNames = names
                    MenuBar.shared.shortcutsLoading = false
                }
            }
        }
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = store.settings

        menu.addItem(item("Outlines ativado", checked: s.enabled) { [unowned self] in
            self.mutate { $0.enabled.toggle() }
        })

        if !Controller.shared.accessibilityTrusted {
            menu.addItem(item("⚠︎ Permitir Acessibilidade…") {
                Controller.shared.requestAccessibility()
            })
        }

        menu.addItem(.separator())
        let header = NSMenuItem(title: "Bordas", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let edges: [(Edge, String)] = [(.right, "Direita"), (.left, "Esquerda"), (.top, "Topo"), (.bottom, "Base")]
        for (edge, name) in edges {
            let it = NSMenuItem(title: "\(name) — \(EdgeRole.role(for: edge).label)", action: nil, keyEquivalent: "")
            it.isEnabled = false
            menu.addItem(it)
        }

        menu.addItem(.separator())
        let cornersHeader = NSMenuItem(title: "Cantos (toque duplo)", action: nil, keyEquivalent: "")
        cornersHeader.isEnabled = false
        menu.addItem(cornersHeader)
        for corner in Corner.allCases {
            menu.addItem(cornerMenuItem(corner, current: s.action(for: corner)))
        }

        menu.addItem(.separator())
        let sens = NSMenuItem(title: "Sensibilidade das bordas", action: nil, keyEquivalent: "")
        let sensMenu = NSMenu()
        let levels: [(String, Double, Double, Double)] = [
            ("Estreita", 0.05, 0.07, 0.16), ("Normal", 0.07, 0.09, 0.20), ("Larga", 0.10, 0.12, 0.24),
        ]
        for (name, side, tb, corner) in levels {
            sensMenu.addItem(item(name, checked: abs(s.engine.sideEdge - side) < 0.0001) { [unowned self] in
                self.mutate {
                    $0.engine.sideEdge = side
                    $0.engine.topBottomEdge = tb
                    $0.engine.corner = corner
                }
            })
        }
        sens.submenu = sensMenu
        menu.addItem(sens)

        menu.addItem(item("Mostrar indicador na tela", checked: s.showHUD) { [unowned self] in
            self.mutate { $0.showHUD.toggle() }
        })
        menu.addItem(item("Vibração no trackpad", checked: s.haptics) { [unowned self] in
            self.mutate { $0.haptics.toggle() }
        })

        let loginOn = LoginItem.isEnabled
        menu.addItem(item("Abrir ao iniciar o Mac", checked: loginOn) { [unowned self] in
            self.toggleLogin()
        })

        menu.addItem(.separator())
        let debug = NSMenuItem(title: Controller.shared.lastDebugLine, action: nil, keyEquivalent: "")
        debug.isEnabled = false
        debug.attributedTitle = NSAttributedString(
            string: Controller.shared.lastDebugLine,
            attributes: [.font: NSFont.menuFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor])
        menu.addItem(debug)
        menu.addItem(item("Sair do Outlines") { NSApp.terminate(nil) })
    }

    private func cornerMenuItem(_ corner: Corner, current: CornerAction) -> NSMenuItem {
        let top = NSMenuItem(title: "\(corner.label): \(current.label)", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        let set: (CornerAction) -> Void = { [unowned self] a in
            self.mutate { $0.cornerActions[corner] = a }
        }

        sub.addItem(item("Nada", checked: current == .none) { set(.none) })
        for p in CornerAction.Preset.allCases {
            sub.addItem(item(p.label, checked: current == .preset(p)) { set(.preset(p)) })
        }
        sub.addItem(.separator())

        let shortcutsItem = NSMenuItem(title: "Atalho do app Atalhos", action: nil, keyEquivalent: "")
        let shortcutsMenu = NSMenu()
        if let names = shortcutNames, !names.isEmpty {
            for n in names {
                shortcutsMenu.addItem(item(n, checked: current == .shortcut(name: n)) { set(.shortcut(name: n)) })
            }
        } else {
            shortcutsMenu.addItem(item("Nenhum atalho encontrado", enabled: false))
        }
        shortcutsItem.submenu = shortcutsMenu
        sub.addItem(shortcutsItem)

        sub.addItem(item("Abrir app…") { [unowned self] in
            if let path = self.chooseApp() { set(.openApp(path: path)) }
        })
        sub.addItem(item("Combinação de teclas…") { [unowned self] in
            if let k = self.captureKeys(for: corner) { set(.keys(keyCode: k.0, modifiers: k.1, display: k.2)) }
        })
        sub.addItem(item("Comando de terminal…") { [unowned self] in
            if let c = self.askCommand(for: corner, current: current) { set(.shell(command: c)) }
        })
        top.submenu = sub
        return top
    }

    // MARK: - Dialogs

    private func chooseApp() -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Escolha o app a abrir"
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private func askCommand(for corner: Corner, current: CornerAction) -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Comando de terminal"
        alert.informativeText = "Executado com zsh ao tocar duas vezes: \(corner.label)."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        if case .shell(let c) = current { field.stringValue = c }
        field.placeholderString = "ex.: open -a Safari"
        alert.accessoryView = field
        alert.addButton(withTitle: "Salvar")
        alert.addButton(withTitle: "Cancelar")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let c = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return c.isEmpty ? nil : c
    }

    private func captureKeys(for corner: Corner) -> (UInt16, UInt64, String)? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Combinação de teclas"
        alert.informativeText = "Pressione a combinação desejada para: \(corner.label)."
        let label = NSTextField(labelWithString: "Aguardando tecla…")
        label.alignment = .center
        label.font = .systemFont(ofSize: 20, weight: .medium)
        label.frame = NSRect(x: 0, y: 0, width: 320, height: 30)
        alert.accessoryView = label
        alert.addButton(withTitle: "Salvar")
        alert.addButton(withTitle: "Cancelar")
        alert.buttons[0].isEnabled = false

        var captured: (UInt16, UInt64, String)?
        let saveButton = alert.buttons[0]
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            var raw: UInt64 = 0
            var shown = ""
            if flags.contains(.control) { raw |= CGEventFlags.maskControl.rawValue; shown += "⌃" }
            if flags.contains(.option) { raw |= CGEventFlags.maskAlternate.rawValue; shown += "⌥" }
            if flags.contains(.shift) { raw |= CGEventFlags.maskShift.rawValue; shown += "⇧" }
            if flags.contains(.command) { raw |= CGEventFlags.maskCommand.rawValue; shown += "⌘" }
            shown += MenuBar.keyName(event)
            captured = (event.keyCode, raw, shown)
            label.stringValue = shown
            saveButton.isEnabled = true
            return nil
        }
        defer { if let monitor { NSEvent.removeMonitor(monitor) } }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return captured
    }

    nonisolated private static func keyName(_ e: NSEvent) -> String {
        switch e.keyCode {
        case 36: return "↩"
        case 48: return "⇥"
        case 49: return "Espaço"
        case 51: return "⌫"
        case 53: return "⎋"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            if let c = e.charactersIgnoringModifiers?.uppercased(), !c.isEmpty,
               c.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value < 0xF700 }) { return c }
            return "tecla \(e.keyCode)"
        }
    }

    private func toggleLogin() {
        do {
            try LoginItem.set(!LoginItem.isEnabled)
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Não foi possível alterar a abertura ao iniciar"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
