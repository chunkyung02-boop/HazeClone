import Foundation

struct Preset {
    var name: String
    var dims: [Double]
}

/// Named sets of (apps-behind dimming, background dimming), kept in UserDefaults.
enum PresetStore {
    private static let key = "hazePresets"

    static func all() -> [Preset] {
        let raw = UserDefaults.standard.array(forKey: key) as? [[String: Any]] ?? []
        return raw.compactMap {
            guard let n = $0["name"] as? String,
                  let v = $0["dims"] as? [Double], v.count >= 2 else { return nil }
            // Presets from older versions have 3 values: keep the first and the last.
            return Preset(name: n, dims: [v[0], v[v.count - 1]])
        }
    }

    private static func write(_ list: [Preset]) {
        let raw = list.map { ["name": $0.name, "dims": $0.dims] as [String: Any] }
        UserDefaults.standard.set(raw, forKey: key)
    }

    /// Saves, replacing a preset of the same name.
    static func save(_ p: Preset) {
        var list = all().filter { $0.name != p.name }
        list.append(p)
        write(list)
    }

    static func delete(named name: String) {
        write(all().filter { $0.name != name })
    }
}
