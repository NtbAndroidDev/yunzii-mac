// Draws the app icon (keyboard with a small LCD) into an .iconset folder.
// usage: swift tools/make-icon.swift <out.iconset>   then: iconutil -c icns <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.removeItem(at: out)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: srgb, components: [r, g, b, a])! }
func gradient(_ c: [CGColor]) -> CGGradient { CGGradient(colorsSpace: srgb, colors: c as CFArray, locations: nil)! }

/// Everything is drawn on a 1024 canvas and scaled.
func draw(_ ctx: CGContext) {
    // Background tile (macOS icon grid: 824 box inset 100, corner ~185).
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.35))
    ctx.addPath(tilePath); ctx.setFillColor(rgb(0.12, 0.13, 0.18)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    ctx.drawLinearGradient(gradient([rgb(0.22, 0.24, 0.33), rgb(0.08, 0.09, 0.13)]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Keyboard body.
    let body = CGRect(x: 170, y: 250, width: 684, height: 400)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 56, cornerHeight: 56, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0, 0, 0.5))
    ctx.addPath(bodyPath); ctx.setFillColor(rgb(0.86, 0.87, 0.90)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(bodyPath); ctx.clip()
    ctx.drawLinearGradient(gradient([rgb(0.95, 0.95, 0.97), rgb(0.76, 0.77, 0.81)]),
                           start: CGPoint(x: 512, y: 650), end: CGPoint(x: 512, y: 250), options: [])
    ctx.restoreGState()

    // Keys: 4 rows, leaving the top-right corner for the screen.
    let key: CGFloat = 70, gap: CGFloat = 14, x0: CGFloat = 206
    for row in 0..<4 {
        let y = 286 + CGFloat(row) * (key + gap)
        for c in 0..<7 {
            if row >= 2 && c >= 5 { continue } // screen area
            let r = CGRect(x: x0 + CGFloat(c) * (key + gap), y: y, width: key, height: key)
            let p = CGPath(roundedRect: r, cornerWidth: 14, cornerHeight: 14, transform: nil)
            ctx.addPath(p); ctx.setFillColor(rgb(0.30, 0.32, 0.38)); ctx.fillPath()
            let top = CGPath(roundedRect: r.insetBy(dx: 6, dy: 6).offsetBy(dx: 0, dy: 3), cornerWidth: 10, cornerHeight: 10, transform: nil)
            ctx.addPath(top); ctx.setFillColor(rgb(0.40, 0.42, 0.49)); ctx.fillPath()
        }
    }
    // Space bar replaces the bottom row's middle keys.
    let space = CGRect(x: x0 + 2 * (key + gap), y: 286, width: 3 * key + 2 * gap, height: key)
    ctx.addPath(CGPath(roundedRect: space.insetBy(dx: -2, dy: 0), cornerWidth: 14, cornerHeight: 14, transform: nil))
    ctx.setFillColor(rgb(0.30, 0.32, 0.38)); ctx.fillPath()

    // LCD screen, glowing.
    let screen = CGRect(x: x0 + 5 * (key + gap), y: 286 + 2 * (key + gap), width: 2 * key + gap, height: 2 * key + gap)
    let bezel = CGPath(roundedRect: screen, cornerWidth: 16, cornerHeight: 16, transform: nil)
    ctx.addPath(bezel); ctx.setFillColor(rgb(0.05, 0.05, 0.07)); ctx.fillPath()
    let glass = screen.insetBy(dx: 10, dy: 10)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 30, color: rgb(0.35, 0.75, 1, 0.9))
    ctx.addPath(CGPath(roundedRect: glass, cornerWidth: 8, cornerHeight: 8, transform: nil)); ctx.clip()
    ctx.drawLinearGradient(gradient([rgb(1.0, 0.36, 0.62), rgb(0.55, 0.36, 1.0), rgb(0.20, 0.78, 1.0)]),
                           start: CGPoint(x: glass.minX, y: glass.maxY), end: CGPoint(x: glass.maxX, y: glass.minY), options: [])
    // A small "picture" on the LCD: sun + hill.
    ctx.setFillColor(rgb(1, 0.95, 0.6, 0.95))
    ctx.fillEllipse(in: CGRect(x: glass.minX + 20, y: glass.maxY - 52, width: 34, height: 34))
    ctx.move(to: CGPoint(x: glass.minX, y: glass.minY))
    ctx.addQuadCurve(to: CGPoint(x: glass.maxX, y: glass.minY + 36), control: CGPoint(x: glass.midX, y: glass.minY + 90))
    ctx.addLine(to: CGPoint(x: glass.maxX, y: glass.minY)); ctx.closePath()
    ctx.setFillColor(rgb(0.08, 0.10, 0.22, 0.85)); ctx.fillPath()
    ctx.restoreGState()

    ctx.restoreGState()
}

let sizes: [(Int, String)] = [
    (16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"),
    (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x"),
]
for (px, name) in sizes {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    draw(ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(name).png"))
}
print("Wrote \(out.path)")
