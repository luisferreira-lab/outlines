import CoreGraphics
import Foundation

/// Hides the mouse pointer while an edge gesture runs.
/// A background (menu bar) app can only hide the cursor after setting the private
/// "SetsCursorInBackground" property on its window-server connection.
enum Pointer {
    private static var hidden = false

    private static let allowInBackground: Void = {
        typealias DefaultConnection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        let any = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        guard let c = dlsym(any, "_CGSDefaultConnection"),
              let p = dlsym(any, "CGSSetConnectionProperty") else { Log.write("pointer: CGS indisponível"); return }
        let cid = unsafeBitCast(c, to: DefaultConnection.self)()
        _ = unsafeBitCast(p, to: SetProperty.self)(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }()

    static func hide() {
        guard !hidden else { return }
        _ = allowInBackground
        CGDisplayHideCursor(CGMainDisplayID())
        hidden = true
    }

    static func show() {
        guard hidden else { return }
        CGDisplayShowCursor(CGMainDisplayID())
        hidden = false
    }
}
