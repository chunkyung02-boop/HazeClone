import Foundation

/// Every button/control in the menu that we count. Order = order in the menu.
enum Feature: String, CaseIterable {
    case toggle, hotkey, desktop, opacity0, opacity1, multi, preset, login, quit

    var title: String {
        switch self {
        case .toggle:   return "Dimming On/Off (menu)"
        case .hotkey:   return "Shortcut ⌃⌥⌘H"
        case .desktop:  return "Hide / Restore All Windows"
        case .opacity0: return "Dim — Apps behind"
        case .opacity1: return "Dim — Background"
        case .multi:    return "Highlight All Windows"
        case .preset:   return "Presets"
        case .login:    return "Launch at Login"
        case .quit:     return "Quit"
        }
    }
}

/// Local-only usage counter. Stores only "how many times each button was used"
/// in this Mac's UserDefaults. Nothing is sent over the network.
final class UsageTracker {
    static let shared = UsageTracker()
    private let key = "hazeUsageCounts"

    private(set) var counts: [String: Int]

    private init() {
        counts = (UserDefaults.standard.dictionary(forKey: key) as? [String: Int]) ?? [:]
    }

    func record(_ f: Feature) {
        counts[f.rawValue, default: 0] += 1
        UserDefaults.standard.set(counts, forKey: key)
    }

    func count(_ f: Feature) -> Int { counts[f.rawValue] ?? 0 }

    func reset() {
        counts = [:]
        UserDefaults.standard.removeObject(forKey: key)
    }
}
