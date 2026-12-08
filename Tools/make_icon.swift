import Cocoa

// Usage: swift make_icon.swift <output.png>   (draws a 1024x1024 app icon)
// Concept: a dark "dimmed" desktop with one bright window in focus.

let size: CGFloat = 1024
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }

// Squircle-ish background (macOS icon grid: ~824pt body inside 1024 canvas)
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bgPath = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

// Soft drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28,
              color: NSColor.black.withAlphaComponent(0.35).cgColor)
NSColor.black.setFill()
bgPath.fill()
ctx.restoreGState()

// Dark gradient background
bgPath.addClip()
let bg = NSGradient(colors: [NSColor(red: 0.16, green: 0.17, blue: 0.24, alpha: 1),
                             NSColor(red: 0.05, green: 0.05, blue: 0.09, alpha: 1)])!
bg.draw(in: body, angle: -90)

// Dimmed background windows (left/behind)
func windowRect(_ r: CGRect, fill: NSColor, radius: CGFloat = 36) {
    let p = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
    fill.setFill(); p.fill()
}
windowRect(CGRect(x: 170, y: 560, width: 380, height: 270),
           fill: NSColor.white.withAlphaComponent(0.10))
windowRect(CGRect(x: 520, y: 640, width: 330, height: 200),
           fill: NSColor.white.withAlphaComponent(0.08))
windowRect(CGRect(x: 170, y: 190, width: 300, height: 230),
           fill: NSColor.white.withAlphaComponent(0.08))

// Bright focused window with glow
let hero = CGRect(x: 330, y: 250, width: 520, height: 400)
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 90,
              color: NSColor(red: 1.0, green: 0.85, blue: 0.5, alpha: 0.75).cgColor)
let heroPath = NSBezierPath(roundedRect: hero, xRadius: 48, yRadius: 48)
NSColor(red: 0.99, green: 0.97, blue: 0.92, alpha: 1).setFill()
heroPath.fill()
ctx.restoreGState()

// Title bar of hero window
let titleBar = CGRect(x: hero.minX, y: hero.maxY - 78, width: hero.width, height: 78)
ctx.saveGState()
heroPath.addClip()
NSColor(red: 0.93, green: 0.89, blue: 0.80, alpha: 1).setFill()
NSBezierPath(rect: titleBar).fill()
ctx.restoreGState()

// Traffic-light dots
let dotColors: [NSColor] = [
    NSColor(red: 1.0, green: 0.37, blue: 0.34, alpha: 1),
    NSColor(red: 1.0, green: 0.75, blue: 0.18, alpha: 1),
    NSColor(red: 0.16, green: 0.80, blue: 0.25, alpha: 1)]
for (i, c) in dotColors.enumerated() {
    c.setFill()
    NSBezierPath(ovalIn: CGRect(x: hero.minX + 38 + CGFloat(i) * 46,
                                y: hero.maxY - 54, width: 28, height: 28)).fill()
}

// Crescent moon inside hero window
let moonC = CGPoint(x: hero.midX, y: hero.minY + 150)
let r: CGFloat = 105
let moon = NSBezierPath()
moon.appendOval(in: CGRect(x: moonC.x - r, y: moonC.y - r, width: r * 2, height: r * 2))
NSColor(red: 0.18, green: 0.20, blue: 0.32, alpha: 1).setFill()
moon.fill()
// Cut-out circle to make a crescent (same color as window body)
NSColor(red: 0.99, green: 0.97, blue: 0.92, alpha: 1).setFill()
NSBezierPath(ovalIn: CGRect(x: moonC.x - r + 62, y: moonC.y - r + 34,
                            width: r * 2 - 10, height: r * 2 - 10)).fill()

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try! png.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
