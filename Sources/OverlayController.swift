import Cocoa

/// Manages the dimming overlay(s).
///
/// Mechanism (reverse-engineered behaviour of HazeOver):
///  - Borderless, click-through, black windows spanning all screens sit at the
///    normal window level.
///  - The overlay is re-ordered to sit *directly below the active window*, so
///    the active window stays bright and everything behind it is dimmed.
///  - Depth mode: N overlays are stacked. Overlay k sits below the k-th window
///    behind the active one, so windows get progressively darker the deeper
///    they are in the z-order (1 level = classic "only the active window").
///  - Windows are found via CGWindowListCopyWindowInfo. We only read identity
///    and geometry, never contents, so no Screen Recording / Accessibility
///    permission is needed.
final class OverlayController {

    private struct WinInfo {
        let id: CGWindowID
        let pid: pid_t
    }

    /// windows[k] = overlay for depth level k.
    private var windows: [NSWindow] = []
    private var timer: Timer?
    private var lastSignature: [CGWindowID] = []
    private var tick = 0

    private(set) var isEnabled: Bool = true

    var intensity: CGFloat {
        didSet {
            applyIntensity()
            UserDefaults.standard.set(Double(intensity), forKey: "hazeIntensity")
        }
    }

    /// Total darkness reached at depth level 2 (>= intensity). Only used when depthLevels == 2.
    var deepIntensity: CGFloat {
        didSet {
            applyIntensity()
            UserDefaults.standard.set(Double(deepIntensity), forKey: "hazeDeepIntensity")
        }
    }

    /// When true, keep *all* windows of the active app bright (not just the top one).
    var multiWindowMode: Bool {
        didSet {
            UserDefaults.standard.set(multiWindowMode, forKey: "hazeMultiWindow")
            lastSignature = []
            reposition()
        }
    }

    /// Number of dimming levels (1...2).
    var depthLevels: Int {
        didSet {
            UserDefaults.standard.set(depthLevels, forKey: "hazeDepthLevels")
            rebuildWindows()
        }
    }

    static let maxDepth = 2

    init() {
        let d = UserDefaults.standard
        intensity = CGFloat((d.object(forKey: "hazeIntensity") as? Double) ?? 0.55)
        let deep = (d.object(forKey: "hazeDeepIntensity") as? Double) ?? 0.85
        deepIntensity = CGFloat(max(deep, Double(intensity)))
        multiWindowMode = d.bool(forKey: "hazeMultiWindow")
        let saved = (d.object(forKey: "hazeDepthLevels") as? Int) ?? 1
        depthLevels = min(max(saved, 1), OverlayController.maxDepth)

        rebuildWindows()

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(appActivated(_:)),
                       name: NSWorkspace.didActivateApplicationNotification, object: nil)
        // Also follow Space switches and un-hiding of apps.
        ws.addObserver(self, selector: #selector(appActivated(_:)),
                       name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        ws.addObserver(self, selector: #selector(appActivated(_:)),
                       name: NSWorkspace.didUnhideApplicationNotification, object: nil)

        startTimer()
    }

    // MARK: - Notifications

    @objc private func screensChanged() { rebuildWindows() }

    /// Cmd+Tab etc.: the system updates its window list a few ms *after* the
    /// activation notification, so re-check several times in quick succession.
    @objc private func appActivated(_ note: Notification) {
        lastSignature = []
        reposition()
        for delay in [0.03, 0.08, 0.15, 0.3, 0.6] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.reposition()
            }
        }
    }

    private func startTimer() {
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.reposition()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: - Window lifecycle

    /// Alpha of overlay k. Level 1 darkens by `intensity`; level 2 stacks on top so
    /// the cumulative darkness there equals `deepIntensity`.
    private func levelAlpha(_ k: Int) -> CGFloat {
        if k == 0 { return intensity }
        let deep = max(deepIntensity, intensity)
        return 1 - (1 - deep) / (1 - intensity)
    }

    private func rebuildWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()

        var union = CGRect.null
        for screen in NSScreen.screens { union = union.union(screen.frame) }
        guard !union.isNull else { return }

        for k in 0..<depthLevels {
            let w = NSWindow(contentRect: union, styleMask: .borderless,
                             backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .black
            w.alphaValue = isEnabled ? levelAlpha(k) : 0
            w.ignoresMouseEvents = true          // click-through
            w.level = .normal
            w.collectionBehavior = [.canJoinAllSpaces, .stationary,
                                    .ignoresCycle, .fullScreenAuxiliary]
            w.hasShadow = false
            w.isReleasedWhenClosed = false
            w.setFrame(union, display: true)
            w.orderFront(nil)
            windows.append(w)
        }

        lastSignature = []
        reposition()
    }

    // MARK: - Public controls

    func setEnabled(_ on: Bool) {
        isEnabled = on
        applyIntensity()
        if on {
            lastSignature = []
            reposition()
        }
    }

    private func applyIntensity() {
        for (k, w) in windows.enumerated() {
            let target: CGFloat = isEnabled ? levelAlpha(k) : 0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                w.animator().alphaValue = target
            }
        }
    }

    // MARK: - Core: order the overlay(s) just below the active window

    /// All regular on-screen windows, front to back, excluding our own and tiny
    /// helper strips (e.g. Finder has a 52px-high toolbar window above its main
    /// window; sitting below *that* would leave the main window dimmed).
    private func zOrderedWindows() -> (windows: [WinInfo], systemUIActive: Bool) {
        let ours = ProcessInfo.processInfo.processIdentifier
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
                as? [[String: Any]] else { return ([], false) }

        // Mission Control / Launchpad / App Exposé: the Dock process shows
        // full-screen windows at a positive layer. Dimming there would darken
        // the window thumbnails, so the caller hides the overlay meanwhile.
        let dockPID = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.dock")
            .first?.processIdentifier
        let screen = NSScreen.main?.frame.size ?? CGSize(width: 1, height: 1)
        var systemUI = false

        var result: [WinInfo] = []
        for info in list {
            if let dockPID = dockPID,
               info[kCGWindowOwnerPID as String] as? pid_t == dockPID,
               let layer = info[kCGWindowLayer as String] as? Int, layer > 0,
               let b = info[kCGWindowBounds as String] as? [String: Any],
               let w = b["Width"] as? Double, let h = b["Height"] as? Double,
               w >= Double(screen.width) * 0.9, h >= Double(screen.height) * 0.9 {
                systemUI = true
            }
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ours,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let number = info[kCGWindowNumber as String] as? CGWindowID
            else { continue }
            if let a = info[kCGWindowAlpha as String] as? Double, a < 0.05 { continue }
            if let b = info[kCGWindowBounds as String] as? [String: Any],
               let w = b["Width"] as? Double, let h = b["Height"] as? Double,
               min(w, h) < 80 { continue }
            result.append(WinInfo(id: number, pid: pid))
        }
        return (result, systemUI)
    }

    private func reposition() {
        guard isEnabled, !windows.isEmpty else { return }
        guard let front = NSWorkspace.shared.frontmostApplication else { return }
        // Ignore our own app (e.g. while its menu is open) to avoid flicker.
        if front.processIdentifier == ProcessInfo.processInfo.processIdentifier { return }

        let (list, systemUIActive) = zOrderedWindows()
        if systemUIActive {
            // Hide while Mission Control etc. is showing; the next normal tick
            // re-orders the overlays (signature is reset).
            if !lastSignature.isEmpty || windows.contains(where: { $0.isVisible }) {
                windows.forEach { $0.orderOut(nil) }
                lastSignature = []
            }
            return
        }
        let mine = list.indices.filter { list[$0].pid == front.processIdentifier }
        tick += 1
        let reassert = tick % 10 == 0   // periodic safety net

        let t: Int
        if let first = mine.first, let last = mine.last {
            // Single mode: below the topmost window of the active app.
            // Multi mode: below its backmost window, so all of its windows stay bright.
            t = multiWindowMode ? last : first
        } else if !list.isEmpty {
            // The front app has no regular window: its last window was just
            // closed, or it is Finder showing only the desktop, or a helper like
            // Screenshot. Highlight the next window, i.e. the topmost one on screen.
            t = 0
        } else {
            // No windows anywhere: nothing to keep bright, so show no dimming.
            if !lastSignature.isEmpty || windows.contains(where: { $0.isVisible }) {
                windows.forEach { $0.orderOut(nil) }
                lastSignature = []
            }
            return
        }

        var sig: [CGWindowID] = []
        for k in 0..<windows.count where t + k < list.count {
            sig.append(list[t + k].id)
        }

        if sig != lastSignature || reassert {
            for (k, w) in windows.enumerated() {
                if k < sig.count {
                    w.order(.below, relativeTo: Int(sig[k]))
                } else {
                    w.orderOut(nil)   // fewer windows than depth levels
                }
            }
            lastSignature = sig
        }
    }
}
