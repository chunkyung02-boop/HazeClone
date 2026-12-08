import Cocoa

/// "Thermal camera" view of button usage: a replica of the menu where each row is
/// tinted blue (rarely used) -> red (used a lot), plus a ranking list on the right.
final class HeatView: NSView {
    override var isFlipped: Bool { true }

    private let rowH: CGFloat = 30
    private let menuX: CGFloat = 20
    private let menuW: CGFloat = 270

    private func heat(_ ratio: CGFloat, used: Bool) -> NSColor {
        guard used else { return NSColor(white: 0.5, alpha: 0.18) }
        // blue (0.62) -> cyan -> green -> yellow -> red (0.0)
        return NSColor(hue: 0.62 * (1 - ratio), saturation: 0.85, brightness: 0.95, alpha: 0.9)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        let t = UsageTracker.shared
        let maxCount = max(1, Feature.allCases.map { t.count($0) }.max() ?? 1)
        let font = NSFont.systemFont(ofSize: 13)
        let bold = NSFont.boldSystemFont(ofSize: 13)

        func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ f: NSFont = font,
                  _ c: NSColor = .labelColor) {
            (s as NSString).draw(at: NSPoint(x: x, y: y),
                                 withAttributes: [.font: f, .foregroundColor: c])
        }

        text("🔥 버튼별 클릭 열화상", menuX, 12, NSFont.boldSystemFont(ofSize: 16))
        text("빨강 = 많이 누름   파랑 = 적게 누름   회색 = 한 번도 안 누름",
             menuX, 36, NSFont.systemFont(ofSize: 11), .secondaryLabelColor)

        // Menu replica
        var y: CGFloat = 66
        for f in Feature.allCases {
            let c = t.count(f)
            let r = NSRect(x: menuX, y: y, width: menuW, height: rowH - 4)
            heat(CGFloat(c) / CGFloat(maxCount), used: c > 0).setFill()
            NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill()
            text(f.title, r.minX + 10, r.minY + 6, font,
                 c > 0 ? .black : .secondaryLabelColor)
            let n = "\(c)" as NSString
            let w = n.size(withAttributes: [.font: bold]).width
            n.draw(at: NSPoint(x: r.maxX - w - 10, y: r.minY + 6),
                   withAttributes: [.font: bold,
                                    .foregroundColor: c > 0 ? NSColor.black : NSColor.secondaryLabelColor])
            y += rowH
        }

        // Ranking
        let rx = menuX + menuW + 40
        text("🏆 순위", rx, 66, NSFont.boldSystemFont(ofSize: 14))
        let ranked = Feature.allCases.filter { t.count($0) > 0 }
            .sorted { t.count($0) > t.count($1) }
        var ry: CGFloat = 94
        if ranked.isEmpty {
            text("아직 기록이 없어요. 메뉴를 사용해 보세요.", rx, ry, font, .secondaryLabelColor)
        }
        let medals = ["🥇", "🥈", "🥉"]
        for (i, f) in ranked.enumerated() {
            let c = t.count(f)
            text(i < 3 ? medals[i] : "\(i + 1).", rx, ry)
            text(f.title, rx + 30, ry)
            let barW = 200 * CGFloat(c) / CGFloat(maxCount)
            let bar = NSRect(x: rx + 30, y: ry + 20, width: max(barW, 3), height: 6)
            heat(CGFloat(c) / CGFloat(maxCount), used: true).setFill()
            NSBezierPath(roundedRect: bar, xRadius: 3, yRadius: 3).fill()
            text("\(c)", rx + 240, ry, bold)
            ry += 36
        }
    }
}

final class UsageWindowController: NSObject {
    private var window: NSWindow?
    private var view: HeatView?

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 490),
                             styleMask: [.titled, .closable],
                             backing: .buffered, defer: false)
            w.title = "HazeClone — 사용 현황"
            w.isReleasedWhenClosed = false
            let content = NSView(frame: w.contentRect(forFrameRect: w.frame))
            let v = HeatView(frame: NSRect(x: 0, y: 40, width: 640, height: 450))
            content.addSubview(v)
            let reset = NSButton(title: "기록 지우기", target: self, action: #selector(resetTapped))
            reset.frame = NSRect(x: 520, y: 8, width: 110, height: 28)
            content.addSubview(reset)
            w.contentView = content
            w.center()
            window = w
            view = v
        }
        view?.needsDisplay = true
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func resetTapped() {
        UsageTracker.shared.reset()
        view?.needsDisplay = true
    }
}
