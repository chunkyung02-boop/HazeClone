import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!
    private var overlay: OverlayController!
    private var hotKey: HotKeyManager!
    private var sliders: [NSSlider] = []
    private var presetsItem: NSMenuItem?
    private let usageWindow = UsageWindowController()
    private let hider = WindowHider()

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
        // ⌃⌥⌘D hides all windows; pressing it again brings them back.
        hotKey.onShowDesktop = { [weak self] in self?.showDesktop() }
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

        let desktop = NSMenuItem(title: "Hide / Restore All Windows (⌃⌥⌘D)",
                                 action: #selector(showDesktop), keyEquivalent: "")
        desktop.target = self
        menu.addItem(desktop)

        menu.addItem(.separator())

        // Two dimming sliders: apps behind the active window, and the desktop background.
        // The background is never brighter than the apps (no inversion).
        let titles = ["Dim — Apps behind", "Dim — Background"]
        for i in 0..<2 {
            let (item, sl) = makeSlider(title: titles[i], value: overlay.dims[i],
                                        max: 0.95, tag: i)
            sliders.append(sl)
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

        // Presets
        let presets = NSMenuItem(title: "Presets", action: nil, keyEquivalent: "")
        presets.submenu = NSMenu()
        menu.addItem(presets)
        presetsItem = presets
        rebuildPresetMenu()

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

    // MARK: - Presets

    private func rebuildPresetMenu() {
        guard let sub = presetsItem?.submenu else { return }
        sub.removeAllItems()
        let list = PresetStore.all()
        for p in list {
            let item = NSMenuItem(title: p.name,
                                  action: #selector(applyPreset(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = p.name
            sub.addItem(item)
        }
        if !list.isEmpty { sub.addItem(.separator()) }
        let save = NSMenuItem(title: "Save Current as Preset…",
                              action: #selector(savePreset), keyEquivalent: "")
        save.target = self
        sub.addItem(save)
        if !list.isEmpty {
            let del = NSMenuItem(title: "Delete Preset", action: nil, keyEquivalent: "")
            let delMenu = NSMenu()
            for p in list {
                let d = NSMenuItem(title: p.name, action: #selector(deletePreset(_:)), keyEquivalent: "")
                d.target = self
                d.representedObject = p.name
                delMenu.addItem(d)
            }
            del.submenu = delMenu
            sub.addItem(del)
        }
    }

    private func syncControls() {
        for (i, sl) in sliders.enumerated() { sl.doubleValue = Double(overlay.dims[i]) }
    }

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String,
              let p = PresetStore.all().first(where: { $0.name == name }) else { return }
        UsageTracker.shared.record(.preset)
        overlay.apply(p)
        syncControls()
    }

    @objc private func savePreset() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Save current settings as preset"
        alert.informativeText = "Saves both dimming values (apps behind, background). Same name overwrites."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "e.g. Night"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        UsageTracker.shared.record(.preset)
        PresetStore.save(Preset(name: name, dims: overlay.dims.map { Double($0) }))
        rebuildPresetMenu()
    }

    @objc private func deletePreset(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        PresetStore.delete(named: name)
        rebuildPresetMenu()
    }

    // MARK: - Actions

    private func performToggle() {
        overlay.setEnabled(!overlay.isEnabled)
        toggleItem?.state = overlay.isEnabled ? .on : .off
        toggleItem?.title = overlay.isEnabled ? "Dimming On" : "Dimming Off"
    }

    @objc private func showDesktop() {
        UsageTracker.shared.record(.desktop)
        hider.toggle()
    }

    @objc private func toggleDimming(_ sender: NSMenuItem) {
        UsageTracker.shared.record(.toggle)
        performToggle()
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        // Count one use per drag (on release), not per tiny movement.
        if NSApp.currentEvent?.type == .leftMouseUp,
           let f = [Feature.opacity0, .opacity1][safe: sender.tag] {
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
