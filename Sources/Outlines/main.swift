import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Opening Outlines again (Spotlight, Finder) pops the menu: works even if the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { MenuBar.shared.showMenuAtMouse() }
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            MenuBar.shared.install()
            Controller.shared.start()
            if !Controller.shared.accessibilityTrusted {
                // Edge gestures already work without it; this only hides the cursor during slides.
                Controller.shared.requestAccessibility()
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
