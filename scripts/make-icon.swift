// Draws Orbit's app icon and writes Resources/AppIcon.icns.
// Run: swift scripts/make-icon.swift   (needs iconutil, which ships with macOS)
//
// The design: a macOS-style rounded square with a deep blue-to-teal gradient,
// a pie of six slices (one highlighted) and a small planet orbiting the hub.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let cg = NSGraphicsContext.current!.cgContext

    // Apple's icon grid: the shape is ~80% of the canvas, centred, with a soft shadow.
    let inset = s * 0.1
    let tile = CGRect(x: inset, y: inset + s * 0.01, width: s - 2 * inset, height: s - 2 * inset)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: tile.width * 0.225, cornerHeight: tile.width * 0.225, transform: nil)

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03,
                 color: NSColor.black.withAlphaComponent(0.35).cgColor)
    cg.addPath(tilePath)
    cg.setFillColor(NSColor.black.cgColor)
    cg.fillPath()
    cg.restoreGState()

    cg.saveGState()
    cg.addPath(tilePath)
    cg.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        NSColor(srgbRed: 0.17, green: 0.20, blue: 0.55, alpha: 1).cgColor,
        NSColor(srgbRed: 0.10, green: 0.55, blue: 0.75, alpha: 1).cgColor,
        NSColor(srgbRed: 0.20, green: 0.80, blue: 0.75, alpha: 1).cgColor,
    ] as CFArray, locations: [0, 0.6, 1])!
    cg.drawLinearGradient(gradient, start: CGPoint(x: tile.minX, y: tile.maxY),
                          end: CGPoint(x: tile.maxX, y: tile.minY), options: [])

    // Pie: six slices with gaps, the top-right one highlighted.
    let c = CGPoint(x: tile.midX, y: tile.midY)
    let R = tile.width * 0.34, r = tile.width * 0.13
    let n = 6, gap: CGFloat = 0.07
    for i in 0..<n {
        let mid = CGFloat.pi / 2 - CGFloat(i) * 2 * .pi / CGFloat(n) - .pi / CGFloat(n)
        let half = .pi / CGFloat(n) - gap
        let p = CGMutablePath()
        p.addArc(center: c, radius: R, startAngle: mid + half, endAngle: mid - half, clockwise: true)
        p.addArc(center: c, radius: r + tile.width * 0.03, startAngle: mid - half * 0.7, endAngle: mid + half * 0.7, clockwise: false)
        p.closeSubpath()
        cg.addPath(p)
        let alpha: CGFloat = i == 0 ? 1 : 0.28
        cg.setFillColor(NSColor.white.withAlphaComponent(alpha).cgColor)
        cg.fillPath()
    }

    // Hub.
    cg.setFillColor(NSColor.white.cgColor)
    cg.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))

    // Orbit ring and planet, outside the pie.
    let orbitR = tile.width * 0.43
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
    cg.setLineWidth(max(1, tile.width * 0.012))
    cg.strokeEllipse(in: CGRect(x: c.x - orbitR, y: c.y - orbitR, width: 2 * orbitR, height: 2 * orbitR))
    let a = CGFloat.pi * 1.22
    let planet = CGPoint(x: c.x + orbitR * cos(a), y: c.y + orbitR * sin(a))
    let pr = tile.width * 0.045
    cg.setFillColor(NSColor(srgbRed: 1.0, green: 0.78, blue: 0.30, alpha: 1).cgColor)
    cg.fillEllipse(in: CGRect(x: planet.x - pr, y: planet.y - pr, width: 2 * pr, height: 2 * pr))
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try draw(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try draw(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}

let out = root.appendingPathComponent("Resources/AppIcon.icns")
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try task.run()
task.waitUntilExit()
guard task.terminationStatus == 0 else { fatalError("iconutil failed") }
print("Wrote \(out.path)")
