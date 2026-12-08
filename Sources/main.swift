import Cocoa

// Entry point. Accessory policy = menu-bar-only app (no Dock icon).
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
