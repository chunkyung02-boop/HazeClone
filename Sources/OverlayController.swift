import Cocoa

/// Manages the dimming overlay(s).
///
/// Mechanism (reverse-engineered behaviour of HazeOver):
///  - Borderless, click-through, black windows spanning all screens sit at the
///    normal window level.
///  - The overlay is re-ordered to sit *directly below the active window*, so
///    the active window stays bright and everything behind it is dimmed.
///  - Two overlays are stacked: overlay 0 sits directly below the active window
///    (dims every app behind it), overlay 1 sits below the backmost window
///    (additionally dims only the desktop background).
///  - Windows are found via CGWindowListCopyWindowInfo. We only read identity
///    and geometry, never contents, so no Screen Recording / Accessibility
///    permission is needed.
final class OverlayController {

    private struct WinInfo {
        let id: CGWindowID
        let pid: pid_t
    }

    /// windows[0] = apps behind the active window, windows[1] = desktop background.
    private var windows: [NSWindow] = []
    private var timer: Timer?
    private var lastSignature: [CGWindowID] = []
    /// True while the desktop itself is focused (Finder frontmost, no window): the
    /// background overlay is dropped so the wallpaper is only as dim as the apps.
    private var desktopFocus = false
    private var tick = 0

    private(set) var isEnabled: Bool = true

    /// Darkness of [apps behind the active window, desktop background].
    /// Invariant: dims[0] <= dims[1] (the background is never brighter than the apps).
    private(set) var dims: [CGFloat] = [0.5, 0.8]

    /// Set one level and keep the order: levels never invert.
    func setDim(_ index: Int, _ value: CGFloat) {
        guard dims.indices.contains(index) else { return }
        dims[index] = min(max(value, 0), 0.95)
        for i in 0..<index where dims[i] > dims[index] { dims[i] = dims[index] }
        for i in (index + 1)..<dims.count where dims[i] < dims[index] { dims[i] = dims[index] }
        applyIntensity()
        UserDefaults.standard.set(dims.map { Double($0) }, forKey: "hazeDims")
    }

    /// Apply a saved preset (both dimming values) at once.
    func apply(_ p: Preset) {
        dims = p.dims.map { CGFloat($0) }
        if dims[1] < dims[0] { dims[1] = dims[0] }
        UserDefaults.standard.set(dims.map { Double($0) }, forKey: "hazeDims")
        applyIntensity()
    }

    /// When true, keep *all* windows of the active app bright (not just the top one).
    var multiWindowMode: Bool {
        didSet {
            UserDefaults.standard.set(multiWindowMode, forKey: "hazeMultiWindow")
            lastSignature = []
            reposition()
        }
    }

    init() {
        let d = UserDefaults.standard
        if let saved = d.array(forKey: "hazeDims") as? [Double], saved.count >= 2 {
            // Older versions stored 3 depth values: keep the first and the last.
            dims = [CGFloat(saved[0]), CGFloat(saved[saved.count - 1])]
            if dims[1] < dims[0] { dims[1] = dims[0] }
        }
        multiWindowMode = d.bool(forKey: "hazeMultiWindow")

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

    /// Alpha of overlay k so that the cumulative darkness after k+1 stacked
    /// overlays equals dims[k].
    private func levelAlpha(_ k: Int) -> CGFloat {
        let prev: CGFloat = k == 0 ? 0 : dims[k - 1]
        return 1 - (1 - dims[k]) / (1 - prev)
    }

    private func rebuildWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()

        var union = CGRect.null
        for screen in NSScreen.screens { union = union.union(screen.frame) }
        guard !union.isNull else { return }

        for k in 0..<2 {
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
        // full-screen windows above the Dock level (the auto-hidden Dock itself uses layers 18-20 full-screen windows, which must be ignored). Dimming there would darken
        // the window thumbnails, so the caller hides the overlay meanwhile.
        let dockPID = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.dock")
            .first?.processIdentifier
        let screen = NSScreen.main?.frame.size ?? CGSize(width: 1, height: 1)
        var systemUI = false
        // Screens in CoreGraphics coordinates (origin top-left of the primary screen).
        let primaryH = NSScreen.screens.first?.frame.height ?? 0
        let screenRects = NSScreen.screens.map {
            CGRect(x: $0.frame.minX, y: primaryH - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height)
        }

        var result: [WinInfo] = []
        var candidates = 0, fullyVisible = 0
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        for info in list {
            // Native full screen (e.g. YouTube in Safari): the front app's window
            // covers a whole screen, menu bar included. It lives in its own Space,
            // so there is nothing to dim; hide the overlay instead of darkening it.
            if let fp = frontPID, info[kCGWindowOwnerPID as String] as? pid_t == fp,
               let l = info[kCGWindowLayer as String] as? Int, l <= 0,
               let b = info[kCGWindowBounds as String] as? [String: Any],
               let x = b["X"] as? Double, let y = b["Y"] as? Double,
               let w = b["Width"] as? Double, let h = b["Height"] as? Double,
               screenRects.contains(where: { abs($0.minX - x) < 2 && abs($0.width - w) < 2
                                             && abs($0.maxY - (y + h)) < 2
                                             && y - $0.minY <= 40 }) {   // Safari video full screen starts ~34px down (notch area)
                systemUI = true
            }
            // Mission Control: the Dock process adds small "appicon" label windows at
            // layer 17 (seen in a live capture). The auto-hidden Dock never does.
            if let dockPID = dockPID,
               info[kCGWindowOwnerPID as String] as? pid_t == dockPID,
               info[kCGWindowLayer as String] as? Int == 17 {
                systemUI = true
            }
            if let dockPID = dockPID,
               info[kCGWindowOwnerPID as String] as? pid_t == dockPID,
               let layer = info[kCGWindowLayer as String] as? Int, layer > 20,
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
               let x = b["X"] as? Double, let y = b["Y"] as? Double {
                if min(w, h) < 80 { continue }
                // Ignore windows that are not actually visible on any screen
                // (parked off-screen helpers of Electron apps etc.). If one of
                // those were picked as "the active window", the overlay would
                // sit below it and cover the real window -> everything dark.
                // "Reveal desktop" (clicking the wallpaper) slides windows almost fully
                // off-screen but leaves a thin sliver; require a real visible part.
                let r = CGRect(x: x, y: y, width: w, height: h)
                var best: CGFloat = 0
                for sr in screenRects {
                    let i = sr.intersection(r)
                    if !i.isNull { best = max(best, i.width * i.height / (r.width * r.height)) }
                }
                candidates += 1
                if best >= 0.9 { fullyVisible += 1 }
                let visible = screenRects.contains { sr in
                    let i = sr.intersection(r)
                    return !i.isNull && i.width >= 80 && i.height >= 80
                }
                if !visible { continue }
            }
            result.append(WinInfo(id: number, pid: pid))
        }
        // "Reveal desktop": every window is being slid off to the sides. Hide the
        // overlay during the animation, otherwise a dark band stays behind.
        if candidates > 0 && fullyVisible == 0 { systemUI = true }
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
        let desktop = mine.isEmpty && front.bundleIdentifier == "com.apple.finder"
        if let first = mine.first, let last = mine.last {
            // Single mode: below the topmost window of the active app.
            // Multi mode: below its backmost window, so all of its windows stay bright.
            t = multiWindowMode ? last : first
        } else if !list.isEmpty {
            // The front app has no regular window: its last window was just
            // closed, Finder was clicked on the desktop, or it is a helper like
            // Screenshot. Keep the topmost window on screen bright instead of
            // switching the dimming off (that looked like an on/off flicker).
            t = 0
        } else {
            // No windows anywhere: nothing to keep bright, so show no dimming.
            if !lastSignature.isEmpty || windows.contains(where: { $0.isVisible }) {
                windows.forEach { $0.orderOut(nil) }
                lastSignature = []
            }
            return
        }

        // [below the active window, below the backmost window]
        let sig: [CGWindowID] = [list[t].id, list[list.count - 1].id]

        if sig != lastSignature || reassert || desktop != desktopFocus {
            desktopFocus = desktop
            for (k, w) in windows.enumerated() {
                if k == 1 && desktop {
                    w.orderOut(nil)   // desktop focused: wallpaper not dimmed extra
                } else if k < sig.count {
                    w.order(.below, relativeTo: Int(sig[k]))
                } else {
                    w.orderOut(nil)
                }
            }
            lastSignature = sig
        }
    }
}
