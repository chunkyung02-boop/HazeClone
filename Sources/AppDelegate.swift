import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!
    private var overlay: OverlayController!
    private var hotKey: HotKeyManager!
    private var slider: NSSlider!
    private var deepSlider: NSSlider!

    private var toggleItem: NSMenuItem?
    private var multiItem: NSMenuItem?
    private var loginItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        overlay = OverlayController()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            if #available(macOS 11.0, *),
               let image = NSImage(systemSymbolName: "moon.fill",
                                   accessibilityDescription: "HazeClone") {
                button.image = image
            } else {
                button.title = "🌙"
            }
        }
        buildMenu()

        // Global hotkey: ⌃⌥⌘H toggles dimming.
        hotKey = HotKeyManager()
        hotKey.onTrigger = { [weak self] in self?.performToggle() }
    }

    private func buildMenu() {
        let menu = NSMenu()

        let toggle = NSMenuItem(title: "Dimming On",
                                action: #selector(toggleDimming(_:)),
                                keyEquivalent: "")
        toggle.state = overlay.isEnabled ? .on : .off
        toggle.target = self
        menu.addItem(toggle)
        toggleItem = toggle

        // Hotkey hint (disabled info row)
        let hint = NSMenuItem(title: "Shortcut: ⌃⌥⌘H", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)

        menu.addItem(.separator())

        // Opacity sliders: level 1 (window just behind) and level 2 (deeper)
        let (c1, s1) = makeSlider(title: "Opacity — Level 1", value: overlay.intensity,
                                  max: 0.9, action: #selector(sliderChanged(_:)))
        slider = s1
        menu.addItem(c1)
        let (c2, s2) = makeSlider(title: "Opacity — Level 2", value: overlay.deepIntensity,
                                  max: 0.95, action: #selector(deepSliderChanged(_:)))
        deepSlider = s2
        deepSlider.isEnabled = overlay.depthLevels >= 2
        menu.addItem(c2)

        menu.addItem(.separator())

        // Multi-window mode
        let multi = NSMenuItem(title: "Highlight All Windows of Active App",
                               action: #selector(toggleMultiWindow(_:)),
                               keyEquivalent: "")
        multi.state = overlay.multiWindowMode ? .on : .off
        multi.target = self
        menu.addItem(multi)
        multiItem = multi

        // Depth levels: 1 = only the active window is bright, everything else
        // equally dim. 2...5 = windows get progressively darker the deeper they are.
        let depth = NSMenuItem(title: "Depth Levels", action: nil, keyEquivalent: "")
        let depthMenu = NSMenu()
        for n in 1...OverlayController.maxDepth {
            let title = n == 1 ? "1  (active window only)" : "2  (two-step depth)"
            let item = NSMenuItem(title: title, action: #selector(setDepth(_:)), keyEquivalent: "")
            item.tag = n
            item.target = self
            item.state = (overlay.depthLevels == n) ? .on : .off
            depthMenu.addItem(item)
        }
        depth.submenu = depthMenu
        menu.addItem(depth)

        // Launch at login
        let login = NSMenuItem(title: "Launch at Login",
                               action: #selector(toggleLogin(_:)),
                               keyEquivalent: "")
        login.target = self
        if LoginItem.isAvailable {
            login.state = LoginItem.isEnabled ? .on : .off
        } else {
            login.isEnabled = false
            login.title = "Launch at Login (needs macOS 13+)"
        }
        menu.addItem(login)
        loginItem = login

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit HazeClone",
                              action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
    }

    private func makeSlider(title: String, value: CGFloat, max: Double,
                            action: Selector) -> (NSMenuItem, NSSlider) {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 50))
        let label = NSTextField(labelWithString: title)
        label.frame = NSRect(x: 14, y: 28, width: 192, height: 16)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        container.addSubview(label)
        let s = NSSlider(value: Double(value), minValue: 0.0, maxValue: max,
                         target: self, action: action)
        s.frame = NSRect(x: 14, y: 6, width: 192, height: 20)
        s.isContinuous = true
        container.addSubview(s)
        let item = NSMenuItem()
        item.view = container
        return (item, s)
    }

    // MARK: - Actions

    private func performToggle() {
        overlay.setEnabled(!overlay.isEnabled)
        toggleItem?.state = overlay.isEnabled ? .on : .off
        toggleItem?.title = overlay.isEnabled ? "Dimming On" : "Dimming Off"
    }

    @objc private func toggleDimming(_ sender: NSMenuItem) {
        performToggle()
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        overlay.intensity = CGFloat(sender.doubleValue)
        if overlay.deepIntensity < overlay.intensity {
            overlay.deepIntensity = overlay.intensity
            deepSlider.doubleValue = Double(overlay.intensity)
        }
    }

    @objc private func deepSliderChanged(_ sender: NSSlider) {
        overlay.deepIntensity = max(CGFloat(sender.doubleValue), overlay.intensity)
        sender.doubleValue = Double(overlay.deepIntensity)
    }

    @objc private func toggleMultiWindow(_ sender: NSMenuItem) {
        overlay.multiWindowMode.toggle()
        sender.state = overlay.multiWindowMode ? .on : .off
    }

    @objc private func setDepth(_ sender: NSMenuItem) {
        overlay.depthLevels = sender.tag
        deepSlider.isEnabled = sender.tag >= 2
        sender.menu?.items.forEach { $0.state = ($0.tag == sender.tag) ? .on : .off }
    }

    @objc private func toggleLogin(_ sender: NSMenuItem) {
        let want = (sender.state != .on)
        if LoginItem.set(want) {
            sender.state = want ? .on : .off
        } else {
            // Reflect actual status if the system rejected the change.
            sender.state = LoginItem.isEnabled ? .on : .off
            NSSound.beep()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
