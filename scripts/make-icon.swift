// make-icon.swift: draws the DevMarkdown app icon with CoreGraphics and writes the macOS icon set.
//
//   swift scripts/make-icon.swift mdview/mdview/Assets.xcassets/AppIcon.appiconset
//
// Design (same family as DevNotes, DevTex, DevPDF, DevSticky): orange tile with a faint grid, circuit traces, a glowing page outline with a folded corner, a neon "#" heading mark over Markdown text lines, and a glowing eye for "view".
// macOS gets the rounded tile inside the 1024 grid, with a shadow. `s` is pixels per design unit: CoreGraphics shadows ignore the transform, so they scale by hand.
// Drawing code, run by hand and never shipped: short geometry names match the maths, and a failed force unwrap should stop the script.
// swiftlint:disable identifier_name force_unwrapping function_parameter_count large_tuple
import AppKit

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: swift make-icon.swift <AppIcon.appiconset>\n".utf8))
    exit(1)
}
let iconSet = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
let main: UInt32 = 0xFFF1E2, deep: UInt32 = 0xFFC48A, top: UInt32 = 0xFF9526,
    bottom: UInt32 = 0x9A3F00, fill: UInt32 = 0x8F3A00, glow: UInt32 = 0xFFC27A

func neon(
    _ ctx: CGContext, _ path: CGPath, _ c: UInt32, _ w: CGFloat, _ blur: CGFloat, _ s: CGFloat
) {
    ctx.saveGState(); ctx.setShadow(offset: .zero, blur: blur * s, color: color(glow, 0.95))
    ctx.addPath(path); ctx.setStrokeColor(color(c)); ctx.setLineWidth(w); ctx.strokePath()
    ctx.restoreGState()
}
func line(_ ctx: CGContext, _ a: CGPoint, _ b: CGPoint, _ c: CGColor, _ w: CGFloat) {
    ctx.addLines(between: [a, b]); ctx.setStrokeColor(c); ctx.setLineWidth(w); ctx.strokePath()
}

func draw(_ ctx: CGContext, _ s: CGFloat) {
    ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    // Tile, gradient, halo, grid
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * s), blur: 28 * s, color: color(0, 0.45))
    ctx.addPath(path); ctx.setFillColor(color(bottom)); ctx.fillPath(); ctx.restoreGState()
    ctx.addPath(path); ctx.clip()
    ctx.drawLinearGradient(
        CGGradient(
            colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: [0, 1])!,
        start: pt(0, tile.minY), end: pt(0, tile.maxY), options: [])
    ctx.drawRadialGradient(
        CGGradient(
            colorsSpace: space, colors: [color(main, 0.16), color(main, 0)] as CFArray,
            locations: [0, 1])!, startCenter: pt(512, 500), startRadius: 0, endCenter: pt(512, 500),
        endRadius: 450, options: [])
    ctx.setStrokeColor(color(main, 0.07)); ctx.setLineWidth(2)
    for g in stride(from: tile.minX, through: tile.maxX, by: 64) {
        ctx.move(to: pt(g, tile.minY)); ctx.addLine(to: pt(g, tile.maxY))
        ctx.move(to: pt(tile.minX, g)); ctx.addLine(to: pt(tile.maxX, g))
    }
    ctx.strokePath()
    // Circuit traces with end nodes
    for t in [
        [pt(330, 380), pt(250, 380), pt(210, 340)], [pt(330, 540), pt(230, 540)],
        [pt(330, 690), pt(270, 690), pt(230, 730)], [pt(450, 795), pt(450, 860)],
        [pt(710, 330), pt(800, 330)], [pt(710, 450), pt(770, 450), pt(810, 410)],
    ] {
        ctx.addLines(between: t); ctx.setStrokeColor(color(deep, 0.9)); ctx.setLineWidth(11)
        ctx.strokePath()
        let n = CGRect(x: t.last!.x - 18, y: t.last!.y - 18, width: 36, height: 36)
        ctx.setFillColor(color(bottom)); ctx.fillEllipse(in: n)
        ctx.setStrokeColor(color(main)); ctx.setLineWidth(9); ctx.strokeEllipse(in: n)
    }
    // Page with folded corner
    let g = CGRect(x: 330, y: 230, width: 380, height: 565), f: CGFloat = 95
    let o = CGMutablePath(); o.move(to: pt(g.maxX - f, g.minY))
    o.addLine(to: pt(g.maxX, g.minY + f))
    o.addArc(tangent1End: pt(g.maxX, g.maxY), tangent2End: pt(g.minX, g.maxY), radius: 28)
    o.addArc(tangent1End: pt(g.minX, g.maxY), tangent2End: pt(g.minX, g.minY), radius: 28)
    o.addArc(tangent1End: pt(g.minX, g.minY), tangent2End: pt(g.maxX, g.minY), radius: 28)
    o.closeSubpath()
    ctx.addPath(o); ctx.setFillColor(color(fill, 0.92)); ctx.fillPath()
    neon(ctx, o, main, 13, 28, s)
    ctx.addLines(between: [
        pt(g.maxX - f, g.minY), pt(g.maxX - f, g.minY + f), pt(g.maxX, g.minY + f),
    ]); ctx.setStrokeColor(color(main)); ctx.setLineWidth(10); ctx.strokePath()
    // Neon "#" heading mark and heading bar
    let h = CGMutablePath()
    h.move(to: pt(408, 400)); h.addLine(to: pt(428, 290)); h.move(to: pt(458, 400))
    h.addLine(to: pt(478, 290))
    h.move(to: pt(392, 322)); h.addLine(to: pt(496, 322)); h.move(to: pt(384, 370))
    h.addLine(to: pt(488, 370))
    neon(ctx, h, 0xFFFFFF, 17, 26, s)
    line(ctx, pt(530, 346), pt(600, 346), color(main, 0.95), 22)
    // Body text lines
    for (y, x, a) in [
        (460, 640, 0.55), (520, 600, 0.35), (580, 630, 0.35), (640, 520, 0.35), (700, 480, 0.35),
    ] as [(CGFloat, CGFloat, CGFloat)] { line(ctx, pt(385, y), pt(x, y), color(main, a), 18) }
    // Eye ("view") overlapping the lower right of the page
    let c = pt(640, 680), w: CGFloat = 150, ht: CGFloat = 92
    let e = CGMutablePath(); e.move(to: pt(c.x - w, c.y))
    e.addQuadCurve(to: pt(c.x + w, c.y), control: pt(c.x, c.y - ht * 2))
    e.addQuadCurve(to: pt(c.x - w, c.y), control: pt(c.x, c.y + ht * 2)); e.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8 * s), blur: 22 * s, color: color(0, 0.5))
    ctx.addPath(e); ctx.setFillColor(color(fill)); ctx.fillPath(); ctx.restoreGState()
    neon(ctx, e, 0xFFFFFF, 20, 32, s)
    let iris = CGRect(x: c.x - 58, y: c.y - 58, width: 116, height: 116)
    ctx.saveGState(); ctx.addEllipse(in: iris); ctx.clip()
    ctx.drawRadialGradient(
        CGGradient(
            colorsSpace: space, colors: [color(0xFFFFFF), color(0xFFB860)] as CFArray,
            locations: [0, 1])!, startCenter: c, startRadius: 0, endCenter: c, endRadius: 58,
        options: [])
    ctx.restoreGState()
    ctx.setFillColor(color(fill))
    ctx.fillEllipse(in: CGRect(x: c.x - 26, y: c.y - 26, width: 52, height: 52))
    ctx.setFillColor(color(0xFFFFFF))
    ctx.fillEllipse(in: CGRect(x: c.x + 6, y: c.y - 24, width: 18, height: 18))
}

func render(_ size: Int) -> Data {
    let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(size) / 1024
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: s, y: s)
    draw(ctx, s)
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

// Keep the file names the existing Contents.json already uses.
try FileManager.default.createDirectory(at: iconSet, withIntermediateDirectories: true)
for px in [16, 32, 64, 128, 256, 512, 1024] {
    try render(px).write(to: iconSet.appendingPathComponent("icon_\(px).png"))
}
print("Wrote 7 icon images to \(iconSet.path)")
// swiftlint:enable identifier_name force_unwrapping function_parameter_count large_tuple
