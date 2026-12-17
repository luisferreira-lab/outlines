import Foundation

/// Launch at login via a per-user LaunchAgent (~/Library/LaunchAgents).
/// SMAppService.mainApp reports `.notFound` for this self-signed app, so it can't be used.
enum LoginItem {
    static let label = "local.luis.outlines.login"
    private static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool { FileManager.default.fileExists(atPath: url.path) }

    static func set(_ on: Bool) throws {
        if on {
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": ["/usr/bin/open", "-a", "/Applications/Outlines.app"],
                "RunAtLoad": true,
                "LimitLoadToSessionType": "Aqua",
            ]
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: url, options: .atomic)
        } else if isEnabled {
            try FileManager.default.removeItem(at: url)
        }
    }
}
