import Foundation
import ServiceManagement

/// Login-item control via SMAppService (macOS 13+).
/// Registration requires the app to live at a stable path (e.g. /Applications)
/// and to be signed; ad-hoc signed builds can register once moved there.
enum LoginItem {

    static var isAvailable: Bool {
        if #available(macOS 13.0, *) { return true }
        return false
    }

    static var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    /// Returns true on success.
    @discardableResult
    static func set(_ on: Bool) -> Bool {
        guard #available(macOS 13.0, *) else { return false }
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            NSLog("[HazeClone] LoginItem \(on ? "register" : "unregister") failed: \(error)")
            return false
        }
    }
}
