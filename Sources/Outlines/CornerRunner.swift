import AppKit
import OutlinesCore

enum CornerRunner {
    static func run(_ action: CornerAction) {
        switch action {
        case .none:
            break
        case .shortcut(let name):
            spawn("/usr/bin/shortcuts", ["run", name])
        case .openApp(let path):
            let url = URL(fileURLWithPath: path)
            DispatchQueue.main.async {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, err in
                    if let err { NSLog("Outlines: abrir app falhou: \(err)") }
                }
            }
        case .keys(let keyCode, let modifiers, _):
            SystemControls.postKey(keyCode, flags: CGEventFlags(rawValue: modifiers))
        case .shell(let cmd):
            spawn("/bin/zsh", ["-lc", cmd])
        case .preset(let p):
            runPreset(p)
        }
    }

    private static func runPreset(_ p: CornerAction.Preset) {
        switch p {
        case .missionControl:
            // Running the binary directly is killed on macOS 26 (exit 137); open the app bundle instead.
            spawn("/usr/bin/open", ["-b", "com.apple.exposelauncher"])
        case .showDesktop:
            // System shortcut "Mostrar mesa" = F11 (kVK_F11 = 103; function keys carry the Fn flag).
            SystemControls.postKey(103, flags: .maskSecondaryFn)
        case .launchpad:
            DispatchQueue.main.async {
                let ws = NSWorkspace.shared
                for id in ["com.apple.apps.launcher", "com.apple.launchpad.launcher"] {
                    if let url = ws.urlForApplication(withBundleIdentifier: id) {
                        ws.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, err in
                            if let err { NSLog("Outlines: launchpad falhou: \(err)") }
                        }
                        return
                    }
                }
                NSLog("Outlines: Launchpad não encontrado")
            }
        case .lockScreen:
            SystemControls.postKey(12, flags: [.maskCommand, .maskControl])
        case .screenshot:
            SystemControls.postKey(21, flags: [.maskCommand, .maskShift])
        case .playPause:
            SystemControls.postMediaKey(16)
        case .mute:
            _ = SystemControls.toggleMute()
        case .sleepDisplay:
            spawn("/usr/bin/pmset", ["displaysleepnow"])
        }
    }

    private static func spawn(_ path: String, _ args: [String]) {
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: path)
            proc.arguments = args
            proc.standardOutput = FileHandle.nullDevice
            let errPipe = Pipe()
            proc.standardError = errPipe
            do {
                try proc.run()
                let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                if proc.terminationStatus != 0 {
                    let msg = String(data: data, encoding: .utf8) ?? ""
                    NSLog("Outlines: \(path) saiu com \(proc.terminationStatus): \(msg)")
                }
            } catch {
                NSLog("Outlines: falha ao executar \(path): \(error)")
            }
        }
    }
}
