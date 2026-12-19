// Draws Hams' app icon and writes build/AppIcon.iconset (+ a 1024px preview).
// Run: swift Tools/make_icon.swift . && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
//
// The mark: a speech bubble whispering a soft waveform (همس = "whisper").
import AppKit

let S: CGFloat = 1024
func draw(_ ctx: CGContext) {
    ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)   // top-left origin
    let cs = CGColorSpaceCreateDeviceRGB()
    func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, a])! }

    // Squircle body on Apple's icon grid (824pt with 100pt margins).
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: rgb(0, 0, 0, 0.45))
    ctx.addPath(squircle); ctx.setFillColor(rgb(0.04, 0.06, 0.09)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(squircle); ctx.clip()
    let bg = CGGradient(colorsSpace: cs, colors: [rgb(0.07, 0.16, 0.22), rgb(0.03, 0.04, 0.08)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 300, y: 100), end: CGPoint(x: 724, y: 924),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    // Soft teal glow behind the bubble.
    let glow = CGGradient(colorsSpace: cs, colors: [rgb(0.25, 0.85, 0.80, 0.35), rgb(0.25, 0.85, 0.80, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 470), startRadius: 0,
                           endCenter: CGPoint(x: 512, y: 470), endRadius: 420, options: [])

    // Speech bubble: rounded rectangle with a small tail at the bottom left.
    let bubble = CGMutablePath()
    let b = CGRect(x: 230, y: 270, width: 564, height: 400)
    let r: CGFloat = 150
    bubble.addRoundedRect(in: b, cornerWidth: r, cornerHeight: r)
    let tail = CGMutablePath()
    // Tail starts inside the bubble's bottom edge so it joins the outline cleanly.
    tail.move(to: CGPoint(x: 318, y: 655))
    tail.addQuadCurve(to: CGPoint(x: 286, y: 760), control: CGPoint(x: 322, y: 720))
    tail.addQuadCurve(to: CGPoint(x: 420, y: 657), control: CGPoint(x: 360, y: 735))
    tail.closeSubpath()

    let stroke = bubble.copy(strokingWithWidth: 26, lineCap: .round, lineJoin: .round, miterLimit: 10)
    let tailFill = tail
    let lineGrad = CGGradient(colorsSpace: cs,
                              colors: [rgb(0.30, 0.92, 0.80), rgb(0.35, 0.70, 1.0), rgb(0.62, 0.50, 1.0)] as CFArray,
                              locations: [0, 0.55, 1])!

    // Glass fill inside the bubble.
    ctx.saveGState()
    ctx.addPath(bubble); ctx.addPath(tail); ctx.setFillColor(rgb(1, 1, 1, 0.06)); ctx.fillPath()
    ctx.restoreGState()

    // Glowing gradient outline + tail.
    for (blur, alpha) in [(50.0, 0.8), (18.0, 1.0)] {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: blur, color: rgb(0.30, 0.80, 0.95, alpha))
        ctx.addPath(stroke); ctx.addPath(tailFill); ctx.setFillColor(rgb(0.35, 0.75, 1.0)); ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.addPath(stroke); ctx.addPath(tailFill); ctx.clip()
    ctx.drawLinearGradient(lineGrad, start: CGPoint(x: 230, y: 270), end: CGPoint(x: 794, y: 770),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()

    // The whisper: five rounded waveform bars, quiet at the edges.
    let heights: [CGFloat] = [70, 150, 220, 150, 70]
    let barW: CGFloat = 46, gap: CGFloat = 34
    let total = CGFloat(heights.count) * barW + CGFloat(heights.count - 1) * gap
    let x0 = 512 - total / 2, cy: CGFloat = 470
    let barGrad = CGGradient(colorsSpace: cs, colors: [rgb(0.40, 0.98, 0.85), rgb(0.45, 0.70, 1.0)] as CFArray, locations: [0, 1])!
    for (i, h) in heights.enumerated() {
        let rect = CGRect(x: x0 + CGFloat(i) * (barW + gap), y: cy - h / 2, width: barW, height: h)
        let path = CGPath(roundedRect: rect, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 24, color: rgb(0.35, 0.95, 0.85, 0.9))
        ctx.addPath(path); ctx.setFillColor(rgb(0.4, 0.9, 0.9)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        ctx.drawLinearGradient(barGrad, start: CGPoint(x: 0, y: cy - 110), end: CGPoint(x: 0, y: cy + 110), options: [])
        ctx.restoreGState()
    }
    ctx.restoreGState()
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    ctx.scaleBy(x: CGFloat(px) / S, y: CGFloat(px) / S)
    draw(ctx)
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! png(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! png(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! png(1024).write(to: root.appendingPathComponent("build/AppIcon-preview.png"))
print("iconset written")
