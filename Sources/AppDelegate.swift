import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!
    private var overlay: OverlayController!
    private var hotKey: HotKeyManager!
    private var sliders: [NSSlider] = []
    private let usageWindow = UsageWindowController()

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
        hotKey.onTrigger = { [weak self] in
            UsageTracker.shared.record(.hotkey)
            self?.performToggle()
        }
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

        // Opacity sliders, one per depth: 0 = brightest ... 2 = darkest (never inverted)
        for i in 0..<3 {
            let (item, sl) = makeSlider(title: "Opacity — Depth \(i)", value: overlay.dims[i],
                                        max: 0.95, tag: i)
            sliders.append(sl)
            sl.isEnabled = i < overlay.depthLevels
            menu.addItem(item)
        }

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
            let title = n == 1 ? "1  (active window only)" : "\(n)  (\(n)-step depth)"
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

        let usage = NSMenuItem(title: "Usage Heatmap…",
                               action: #selector(showUsage), keyEquivalent: "")
        usage.target = self
        menu.addItem(usage)

        let quit = NSMenuItem(title: "Quit HazeClone",
                              action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
    }

    private func makeSlider(title: String, value: CGFloat, max: Double,
                            tag: Int) -> (NSMenuItem, NSSlider) {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 50))
        let label = NSTextField(labelWithString: title)
        label.frame = NSRect(x: 14, y: 28, width: 192, height: 16)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        container.addSubview(label)
        let s = NSSlider(value: Double(value), minValue: 0.0, maxValue: max,
                         target: self, action: #selector(sliderChanged(_:)))
        s.tag = tag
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
        UsageTracker.shared.record(.toggle)
        performToggle()
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        // Count one use per drag (on release), not per tiny movement.
        if NSApp.currentEvent?.type == .leftMouseUp,
           let f = [Feature.opacity0, .opacity1, .opacity2][safe: sender.tag] {
            UsageTracker.shared.record(f)
        }
        overlay.setDim(sender.tag, CGFloat(sender.doubleValue))
        // Reflect any neighbours that were pushed to keep the order.
        for (i, sl) in sliders.enumerated() { sl.doubleValue = Double(overlay.dims[i]) }
    }

    @objc private func toggleMultiWindow(_ sender: NSMenuItem) {
        UsageTracker.shared.record(.multi)
        overlay.multiWindowMode.toggle()
        sender.state = overlay.multiWindowMode ? .on : .off
    }

    @objc private func setDepth(_ sender: NSMenuItem) {
        overlay.depthLevels = sender.tag
        UsageTracker.shared.record([Feature.depth1, .depth2, .depth3][sender.tag - 1])
        for (i, sl) in sliders.enumerated() { sl.isEnabled = i < sender.tag }
        sender.menu?.items.forEach { $0.state = ($0.tag == sender.tag) ? .on : .off }
    }

    @objc private func toggleLogin(_ sender: NSMenuItem) {
        UsageTracker.shared.record(.login)
        let want = (sender.state != .on)
        if LoginItem.set(want) {
            sender.state = want ? .on : .off
        } else {
            // Reflect actual status if the system rejected the change.
            sender.state = LoginItem.isEnabled ? .on : .off
            NSSound.beep()
        }
    }

    @objc private func showUsage() { usageWindow.show() }

    @objc private func quit() {
        UsageTracker.shared.record(.quit)
        NSApp.terminate(nil)
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
