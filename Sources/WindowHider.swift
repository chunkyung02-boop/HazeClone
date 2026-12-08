import Cocoa

/// "Show desktop" like Windows: hides every app, and the next call brings the
/// same apps back. Uses app hiding, so it needs no extra permission.
final class WindowHider {

    private var hidden: [NSRunningApplication] = []   // back-to-front
    private var previousFront: NSRunningApplication?

    /// True when the next toggle() restores instead of hiding: we hid something
    /// and no window has come back since. (A full-screen app refuses to hide but
    /// lives in another Space, so it must not block restoring.)
    var canRestore: Bool {
        hidden.contains { !$0.isTerminated && $0.isHidden } && !anyWindowOnScreen()
    }

    private func anyWindowOnScreen() -> Bool {
        let ours = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                              kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  info[kCGWindowOwnerPID as String] as? pid_t != ours,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) >= 0.05,
                  let b = info[kCGWindowBounds as String] as? [String: Any],
                  let w = b["Width"] as? Double, let h = b["Height"] as? Double
            else { return false }
            return min(w, h) >= 80
        }
    }

    func toggle() {
        if canRestore { restore() } else { hideAll() }
    }

    private func hideAll() {
        let ours = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ours && !$0.isHidden
        }
        guard !apps.isEmpty else { NSSound.beep(); return }

        // Remember the stacking order so that restoring keeps it.
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                              kCGNullWindowID) as? [[String: Any]] ?? []
        var rank: [pid_t: Int] = [:]
        for (i, info) in list.enumerated() {
            if let pid = info[kCGWindowOwnerPID as String] as? pid_t, rank[pid] == nil {
                rank[pid] = i
            }
        }
        let backToFront = apps.sorted {
            (rank[$0.processIdentifier] ?? Int.max) > (rank[$1.processIdentifier] ?? Int.max)
        }

        // Apps hidden by an earlier press stay on the restore list.
        let earlier = hidden.filter { !$0.isTerminated && $0.isHidden }
        hidden = earlier + backToFront
        previousFront = NSWorkspace.shared.frontmostApplication
        backToFront.forEach { _ = $0.hide() }
    }

    private func restore() {
        hidden.filter { !$0.isTerminated }.forEach { _ = $0.unhide() }
        hidden = []
        if let app = previousFront, !app.isTerminated {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }
}
