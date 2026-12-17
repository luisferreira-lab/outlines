import Foundation
import OutlinesCore

extension Notification.Name {
    static let outlinesSettingsChanged = Notification.Name("outlinesSettingsChanged")
}

@MainActor final class SettingsStore {
    static let shared = SettingsStore()
    private static let key = "settings.v1"

    var settings: Settings {
        didSet {
            if let data = try? JSONEncoder().encode(settings) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
            NotificationCenter.default.post(name: .outlinesSettingsChanged, object: nil)
        }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let s = try? JSONDecoder().decode(Settings.self, from: data) {
            settings = s
        } else {
            settings = Settings()
        }
    }
}
