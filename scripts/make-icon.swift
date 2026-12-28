// Generates the app icon. The app ships the `indigo` variant with a look of its own for the light, dark, clear and
// tinted icon styles; the other variants are kept for comparison.
//
//   swift scripts/make-icon.swift "$PWD"                   write the icon resources
//   swift scripts/make-icon.swift "$PWD" --preview <dir>   512 px PNGs of every variant in both themes
//
// Output (in Resources/):
//   AppIcon.icon   Icon Composer format; build-app.sh compiles it with Xcode's actool
//                  (macOS applies the icon shape mask itself)
//   AppIcon.icns   fallback for builds without Xcode
//
// Previews of all variants are kept in Design/AppIcon (regenerate with --preview Design/AppIcon).
//
// Variants:
//   indigo   the shipped one: a white active window over a muted, blurred one on lilac to indigo, with soft shadows
//   cascade  a background window behind the active one, under one veil (matches the menu bar icon)
//   veil     the active window centered, background windows symmetric under one veil
//   dimmer   a dimmer knob: a scale from dim to bright around it, the bright window on its face

import AppKit
import CoreGraphics
import CoreImage

let variants = ["indigo", "cascade", "veil", "dimmer"]
let themes = ["light", "dark"]

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [
        CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, a,
    ])!
}

func roundedRect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// Rect of the given size centered at a point.
func rect(center c: CGPoint, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
}

// MARK: - Themes

struct Theme {
    var tileBase: UInt32
    var tileShadow: CGFloat
    var background: (UInt32, UInt32)          // plain background, top → bottom
    var wallpaper: (UInt32, UInt32)           // the "screen" under the veil, top → bottom
    var backWindow: UInt32
    var backTitle: UInt32
    var veil: (UInt32, CGFloat)
    var grain: (white: CGFloat, black: CGFloat)
    var windowGlow: CGFloat                   // warm glow around bright shapes
    var windowShadow: CGFloat                 // dark drop shadow under bright shapes (light theme)
    var scaleDim: (UInt32, CGFloat)           // dimmer scale, dim end
    var scaleBright: UInt32                   // dimmer scale, bright end
    var knob: (UInt32, UInt32)
}

let darkTheme = Theme(
    tileBase: 0x15171D, tileShadow: 0.35,
    background: (0x2E3340, 0x111318), wallpaper: (0x5A6478, 0x2A303C),
    backWindow: 0xC9CED8, backTitle: 0xAEB4C0, veil: (0x07080B, 0.72), grain: (0.06, 0.09),
    windowGlow: 0.5, windowShadow: 0,
    scaleDim: (0xFFF1DA, 0.18), scaleBright: 0xFFF1DA, knob: (0x434956, 0x1B1E24))

let lightTheme = Theme(
    tileBase: 0xE9EBF0, tileShadow: 0.22,
    background: (0xFBFBFD, 0xDCDFE6), wallpaper: (0xEEF0F4, 0xCDD2DB),
    backWindow: 0xFFFFFF, backTitle: 0xE2E5EB, veil: (0x3A4252, 0.30), grain: (0.10, 0.04),
    windowGlow: 0.25, windowShadow: 0.28,
    scaleDim: (0x8A909C, 0.35), scaleBright: 0xF0A03A, knob: (0xFFFFFF, 0xD3D7DF))

var T = darkTheme

// macOS icon grid: an 824×824 squircle with a 100 px inset.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = roundedRect(tile, 185)
let center = CGPoint(x: tile.midX, y: tile.midY)

// MARK: - Shared pieces

func drawTileShadow(_ ctx: CGContext) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, T.tileShadow))
    ctx.addPath(tilePath); ctx.setFillColor(color(T.tileBase)); ctx.fillPath()
    ctx.restoreGState()
}

func drawGradient(_ ctx: CGContext, _ colors: (UInt32, UInt32), in r: CGRect = tile) {
    let g = CGGradient(colorsSpace: cs, colors: [color(colors.0), color(colors.1)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: [])
}

/// Seeded random numbers (SplitMix64), so the same icon always renders to the same pixels
/// and regenerating doesn't produce noise in git.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
var grainSeed = SeededRandom(state: 1)

/// Static grain inside the current clip, a nod to the grain effect.
func drawGrain(_ ctx: CGContext, count: Int = 28000) {
    var rng = grainSeed
    defer { grainSeed = rng }
    for _ in 0..<count {
        let x = CGFloat.random(in: tile.minX..<tile.maxX, using: &rng)
        let y = CGFloat.random(in: tile.minY..<tile.maxY, using: &rng)
        ctx.setFillColor(Bool.random(using: &rng) ? color(0xFFFFFF, T.grain.white) : color(0x000000, T.grain.black))
        ctx.fill(CGRect(x: x, y: y, width: 2, height: 2))
    }
}

/// Plain background with grain.
func drawPlainTile(_ ctx: CGContext) {
    drawTileShadow(ctx)
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    drawGradient(ctx, T.background)
    drawGrain(ctx)
    ctx.restoreGState()
}

/// A background window at full brightness (the veil dims it later).
func drawBackWindow(_ ctx: CGContext, _ r: CGRect, radius: CGFloat, shadow: Bool) {
    let p = roundedRect(r, radius)
    ctx.saveGState()
    if shadow { ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 24, color: color(0x000000, 0.45)) }
    ctx.addPath(p); ctx.setFillColor(color(T.backWindow)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(p); ctx.clip()
    ctx.setFillColor(color(T.backTitle))
    ctx.fill(CGRect(x: r.minX, y: r.maxY - radius * 1.6, width: r.width, height: radius * 1.6))
    ctx.restoreGState()
}

/// The single veil with grain: the whole tile except `hole` (if any).
func drawVeil(_ ctx: CGContext, hole: CGPath?) {
    let veil = CGMutablePath()
    veil.addPath(tilePath)
    if let hole { veil.addPath(hole) }
    ctx.addPath(veil); ctx.setFillColor(color(T.veil.0, T.veil.1)); ctx.fillPath(using: .evenOdd)
    ctx.saveGState()
    ctx.addPath(veil); ctx.clip(using: .evenOdd)
    drawGrain(ctx, count: 30000)
    ctx.restoreGState()
}

/// Draws `shape` lit: a drop shadow (light theme) and a warm glow, then `fill` clipped to the shape.
func drawLit(_ ctx: CGContext, _ shape: CGPath, fill: () -> Void) {
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    if T.windowShadow > 0 {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: color(0x000000, T.windowShadow))
        ctx.addPath(shape); ctx.setFillColor(color(0xFFFFFF)); ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.setShadow(offset: .zero, blur: 100, color: color(0xFFE9C2, T.windowGlow))
    ctx.addPath(shape); ctx.setFillColor(color(0xF7F3EA)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    fill()
    ctx.restoreGState()
}

func drawWarmWhite(_ ctx: CGContext, in r: CGRect) {
    let lit = CGGradient(colorsSpace: cs, colors: [color(0xFFFFFF), color(0xEDE6D8)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(lit, start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: [])
}

/// The bright, focused window: glow, light gradient, three title bar dots.
func drawBrightWindow(_ ctx: CGContext, _ r: CGRect, radius: CGFloat) {
    drawLit(ctx, roundedRect(r, radius)) { drawWarmWhite(ctx, in: r) }
    let dot = r.height * 0.07, step = dot * 1.65
    for i in 0..<3 {
        let c = CGPoint(x: r.minX + radius * 1.25 + CGFloat(i) * step, y: r.maxY - radius * 1.1)
        ctx.addEllipse(in: CGRect(x: c.x - dot / 2, y: c.y - dot / 2, width: dot, height: dot))
    }
    ctx.setFillColor(color(0xC8C0B0)); ctx.fillPath()
}

// MARK: - Shipped icon

/// Colors of the shipped icon in one appearance.
struct IndigoColors {
    var top: UInt32, bottom: UInt32   // background gradient
    var back: UInt32, front: UInt32   // windows
    var dots: UInt32, backDots: UInt32
    var shadow: UInt32
}
let indigoLight = IndigoColors(top: 0xC9A2FF, bottom: 0x7255FE, back: 0xC3ABFF, front: 0xFFFFFF, dots: 0x5B34DE,
                               backDots: 0x8157FB, shadow: 0x281559)
let indigoDark = IndigoColors(top: 0x7D5ABF, bottom: 0x2D1F70, back: 0x9C84DA, front: 0xFFFFFF, dots: 0x3D2F8D,
                              backDots: 0x5B3FA8, shadow: 0x0B0624)

// Geometry on the tile, shared by the flat drawing and the layers of the Icon Composer icon.
let indigoBack = CGRect(x: 208, y: 406, width: 486, height: 364)
let indigoFront = CGRect(x: 330, y: 254, width: 486, height: 364)
let indigoRadius: CGFloat = 66
func titleDots(_ window: CGRect) -> [CGRect] {
    (0..<3).map { rect(center: CGPoint(x: window.minX + 74 + CGFloat($0) * 62, y: window.maxY - 72), 42, 42) }
}
let indigoShadow = (dy: CGFloat(-24), blur: CGFloat(46), back: CGFloat(0.62), front: CGFloat(0.85))

/// The back window is out of focus, as the app blurs inactive windows.
let indigoBlur: CGFloat = 4

/// Rounded rectangles in one color, blurred.
func blurred(_ shapes: [CGRect], radius: CGFloat, _ fill: UInt32, sigma: CGFloat) -> CGImage {
    let ctx = newContext(), canvas = CGRect(x: 0, y: 0, width: S, height: S)
    for r in shapes { ctx.addPath(roundedRect(r, radius)) }
    ctx.setFillColor(color(fill)); ctx.fillPath()
    let image = CIImage(cgImage: ctx.makeImage()!).applyingGaussianBlur(sigma: Double(sigma)).cropped(to: canvas)
    return CIContext(options: [.workingColorSpace: NSNull()]).createCGImage(image, from: canvas)!
}

/// The shadow of a window alone: the window casting it is drawn outside the canvas.
func drawShadow(_ ctx: CGContext, of window: CGRect, radius: CGFloat, _ fill: UInt32, opacity: CGFloat, scale: CGFloat = 1) {
    let away = 3 * S
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: away, height: indigoShadow.dy * scale), blur: indigoShadow.blur * scale, color: color(fill, opacity))
    ctx.addPath(roundedRect(window.offsetBy(dx: -away, dy: 0), radius)); ctx.setFillColor(color(0x000000)); ctx.fillPath()
    ctx.restoreGState()
}

/// A flat white active window over a muted and slightly blurred one: the depth comes from the soft shadows only.
func drawIndigo(_ ctx: CGContext, _ c: IndigoColors) {
    let canvas = CGRect(x: 0, y: 0, width: S, height: S)
    drawTileShadow(ctx)
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    drawGradient(ctx, (c.top, c.bottom))
    drawShadow(ctx, of: indigoBack, radius: indigoRadius, c.shadow, opacity: indigoShadow.back)
    ctx.draw(blurred([indigoBack], radius: indigoRadius, c.back, sigma: indigoBlur), in: canvas)
    ctx.draw(blurred(titleDots(indigoBack), radius: 21, c.backDots, sigma: indigoBlur), in: canvas)
    drawShadow(ctx, of: indigoFront, radius: indigoRadius, c.shadow, opacity: indigoShadow.front)
    ctx.addPath(roundedRect(indigoFront, indigoRadius)); ctx.setFillColor(color(c.front)); ctx.fillPath()
    for d in titleDots(indigoFront) { ctx.addEllipse(in: d) }
    ctx.setFillColor(color(c.dots)); ctx.fillPath()
    ctx.restoreGState()
}

// MARK: - Variants

/// An off-center cascade with one veil: a background window peeks out at the top left of the bright
/// active one, in the same proportions as the menu bar icon. The pair is centered in the tile.
func drawCascade(_ ctx: CGContext) {
    drawTileShadow(ctx)
    let w: CGFloat = 500, h: CGFloat = 375, step: CGFloat = 125, winR: CGFloat = 46
    let front = CGRect(x: center.x - (w + step) / 2 + step, y: center.y - (h + step) / 2, width: w, height: h)
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    drawGradient(ctx, T.wallpaper)
    drawBackWindow(ctx, front.offsetBy(dx: -step, dy: step), radius: winR, shadow: true)
    drawVeil(ctx, hole: roundedRect(front, winR))
    ctx.restoreGState()
    drawBrightWindow(ctx, front, radius: winR)
}

/// The active window centered; two background windows symmetric behind it, under one veil.
func drawVeilVariant(_ ctx: CGContext) {
    drawTileShadow(ctx)
    let winR: CGFloat = 40
    let front = rect(center: center, 500, 370)
    let off = CGPoint(x: 142, y: 153)
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    drawGradient(ctx, T.wallpaper)
    drawBackWindow(ctx, rect(center: CGPoint(x: center.x - off.x, y: center.y + off.y), 380, 290), radius: winR, shadow: false)
    drawBackWindow(ctx, rect(center: CGPoint(x: center.x + off.x, y: center.y - off.y), 380, 290), radius: winR, shadow: false)
    drawVeil(ctx, hole: roundedRect(front, winR))
    ctx.restoreGState()
    drawBrightWindow(ctx, front, radius: winR)
}

/// A rotary dimmer knob with a scale from dim to bright, and the bright window on its face.
func drawDimmer(_ ctx: CGContext) {
    drawPlainTile(ctx)

    // Scale: 9 dots on a 270° arc, from bottom left (dim, small) clockwise to bottom right (bright, large).
    let count = 9, arcR: CGFloat = 330
    let dim = color(T.scaleDim.0, T.scaleDim.1).components!, bright = color(T.scaleBright).components!
    for i in 0..<count {
        let t = CGFloat(i) / CGFloat(count - 1)
        let angle = (225 - 270 * t) * .pi / 180
        let c = CGPoint(x: center.x + cos(angle) * arcR, y: center.y + sin(angle) * arcR)
        let d = 16 + 18 * t
        ctx.saveGState()
        if t > 0.6 { ctx.setShadow(offset: .zero, blur: 30 * t, color: color(T.scaleBright, 0.7 * t)) }
        ctx.addEllipse(in: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d))
        ctx.setFillColor(CGColor(colorSpace: cs, components: (0..<4).map { dim[$0] + (bright[$0] - dim[$0]) * t })!)
        ctx.fillPath()
        ctx.restoreGState()
    }

    let knobR: CGFloat = 250
    let knob = CGRect(x: center.x - knobR, y: center.y - knobR, width: 2 * knobR, height: 2 * knobR)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 50, color: color(0x000000, T.windowShadow > 0 ? 0.25 : 0.6))
    ctx.addEllipse(in: knob); ctx.setFillColor(color(T.knob.1)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addEllipse(in: knob); ctx.clip()
    drawGradient(ctx, T.knob, in: knob)
    ctx.restoreGState()
    ctx.addEllipse(in: knob.insetBy(dx: 4, dy: 4)); ctx.setStrokeColor(color(0xFFFFFF, 0.1)); ctx.setLineWidth(4); ctx.strokePath()

    // Pointer at the bright end of the scale.
    let pAngle: CGFloat = -30 * .pi / 180
    let p = CGPoint(x: center.x + cos(pAngle) * (knobR - 40), y: center.y + sin(pAngle) * (knobR - 40))
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 20, color: color(T.scaleBright, 0.9))
    ctx.addEllipse(in: CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28)); ctx.setFillColor(color(T.scaleBright)); ctx.fillPath()
    ctx.restoreGState()
    drawBrightWindow(ctx, rect(center: CGPoint(x: center.x, y: center.y + 20), 250, 185), radius: 26)
}

func newContext() -> CGContext {
    CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
              space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func render(_ variant: String, theme: String) -> CGImage {
    T = theme == "dark" ? darkTheme : lightTheme
    grainSeed = SeededRandom(state: 1)
    let ctx = newContext()
    switch variant {
    case "indigo": drawIndigo(ctx, theme == "dark" ? indigoDark : indigoLight)
    case "veil": drawVeilVariant(ctx)
    case "dimmer": drawDimmer(ctx)
    default: drawCascade(ctx)
    }
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, px: Int, to url: URL) throws {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.draw(image, in: CGRect(x: 0, y: 0, width: px, height: px))
    try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
}

// MARK: - Main

let fm = FileManager.default
let args = Array(CommandLine.arguments.dropFirst())
let root = URL(fileURLWithPath: args.first ?? fm.currentDirectoryPath)

if args.count >= 3, args[1] == "--preview" {
    let dir = URL(fileURLWithPath: args[2])
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    for v in variants {
        for t in themes { try writePNG(render(v, theme: t), px: 512, to: dir.appendingPathComponent("\(v)-\(t).png")) }
    }
    print("Previews: \(dir.path)")
    exit(0)
}

// The resources are made for the shipped variant only (the others are for comparison, see --preview).
guard args.count <= 1 else {
    print("Usage: make-icon.swift <root>   or   make-icon.swift <root> --preview <dir>")
    print("The icon resources are made for the indigo variant only; see the other variants with --preview.")
    exit(1)
}
let resources = root.appendingPathComponent("Resources")

// Icon Composer icon: square, unmasked layers on a background fill; the system masks them to the icon shape.
//   front, dots       the active window and its title bar dots
//   back, back-dots   the same for the window behind, blurred
//   *-shadow          soft shadows of the windows. Drawn by us: the system gives a shadow only to Liquid Glass layers,
//                     with glass edges around them, and the flat look is wanted here.
// Colors are set for the dark style too, or the system would make the background black and the front window blue. In the
// clear and tinted styles only brightness is left, so the back window is made translucent there to stay dimmer.
let icon = resources.appendingPathComponent("AppIcon.icon")
try? fm.removeItem(at: icon)
let assets = icon.appendingPathComponent("Assets")
try fm.createDirectory(at: assets, withIntermediateDirectories: true)

/// From the tile to the layer canvas, which the tile fills whole.
let layerScale = S / tile.width
func onCanvas(_ r: CGRect) -> CGRect {
    CGRect(x: (r.minX - tile.minX) * layerScale, y: (r.minY - tile.minY) * layerScale,
           width: r.width * layerScale, height: r.height * layerScale)
}
func num(_ v: CGFloat) -> String { String(format: "%.2f", Double(v)) }
/// SVG path of a rounded rectangle (y grows downward there); a circle is one with the radius of half its side.
func svgPath(_ tileRect: CGRect, _ tileRadius: CGFloat) -> String {
    let c = onCanvas(tileRect), q = tileRadius * layerScale
    let l = c.minX, r = c.maxX, t = S - c.maxY, b = S - c.minY
    func arc(_ x: CGFloat, _ y: CGFloat) -> String { "A\(num(q)),\(num(q)) 0 0 1 \(num(x)),\(num(y))" }
    return "M\(num(l + q)),\(num(t)) H\(num(r - q)) \(arc(r, t + q)) V\(num(b - q)) \(arc(r - q, b)) "
        + "H\(num(l + q)) \(arc(l, b - q)) V\(num(t + q)) \(arc(l + q, t)) Z"
}
func writeSVG(_ name: String, _ path: String, fill: UInt32) throws {
    let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
      <path fill="#\(String(format: "%06X", fill))" d="\(path)"/>
    </svg>

    """
    try svg.write(to: assets.appendingPathComponent("\(name).svg"), atomically: true, encoding: .utf8)
}
func writeShadow(_ name: String, of window: CGRect, opacity: CGFloat) throws {
    let ctx = newContext()
    drawShadow(ctx, of: onCanvas(window), radius: indigoRadius * layerScale, indigoLight.shadow, opacity: opacity, scale: layerScale)
    try writePNG(ctx.makeImage()!, px: Int(S), to: assets.appendingPathComponent("\(name).png"))
}
func writeBlurred(_ name: String, _ shapes: [CGRect], radius: CGFloat, fill: UInt32) throws {
    let image = blurred(shapes.map(onCanvas), radius: radius * layerScale, fill, sigma: indigoBlur * layerScale)
    try writePNG(image, px: Int(S), to: assets.appendingPathComponent("\(name).png"))
}
try writeSVG("front", svgPath(indigoFront, indigoRadius), fill: indigoLight.front)
try writeSVG("dots", titleDots(indigoFront).map { svgPath($0, $0.width / 2) }.joined(separator: " "), fill: indigoLight.dots)
try writeBlurred("back", [indigoBack], radius: indigoRadius, fill: indigoLight.back)
try writeBlurred("back-dots", titleDots(indigoBack), radius: 21, fill: indigoLight.backDots)
try writeShadow("back-shadow", of: indigoBack, opacity: indigoShadow.back)
try writeShadow("front-shadow", of: indigoFront, opacity: indigoShadow.front)

func iconColor(_ hex: UInt32) -> String {
    let c = [16, 8, 0].map { String(format: "%.5f", Double((hex >> $0) & 0xFF) / 255) }
    return "srgb:\(c.joined(separator: ",")),1.00000"
}
func byAppearance(_ light: Any, _ dark: Any) -> [[String: Any]] {
    [["value": light], ["appearance": "dark", "value": dark]]
}
func layer(_ file: String, _ fill: KeyPath<IndigoColors, UInt32>, tintedOpacity: Double? = nil) -> [String: Any] {
    var layer: [String: Any] = [
        "name": (file as NSString).deletingPathExtension, "image-name": file, "glass": false,
        "fill-specializations": byAppearance(["solid": iconColor(indigoLight[keyPath: fill])],
                                             ["solid": iconColor(indigoDark[keyPath: fill])]),
    ]
    // "tinted" covers both the tinted and the clear styles.
    if let tintedOpacity {
        layer["opacity-specializations"] = [["value": 1], ["appearance": "tinted", "value": tintedOpacity]] as [[String: Any]]
    }
    return layer
}
func group(_ name: String, _ layers: [[String: Any]]) -> [String: Any] {
    ["name": name, "layers": layers, "shadow": ["kind": "neutral", "opacity": 0.5],
     "translucency": ["enabled": false, "value": 0.5]]
}
func gradient(_ c: IndigoColors) -> [String: Any] { ["linear-gradient": [iconColor(c.top), iconColor(c.bottom)]] }
let iconJSON: [String: Any] = [
    "fill-specializations": byAppearance(gradient(indigoLight), gradient(indigoDark)),
    "groups": [
        group("Front", [layer("dots.svg", \.dots), layer("front.svg", \.front), layer("front-shadow.png", \.shadow)]),
        group("Back", [layer("back-dots.png", \.backDots, tintedOpacity: 0.45), layer("back.png", \.back, tintedOpacity: 0.45),
                       layer("back-shadow.png", \.shadow)]),
    ],
    "supported-platforms": ["squares": ["macOS"]],
]
try JSONSerialization.data(withJSONObject: iconJSON, options: [.prettyPrinted, .sortedKeys])
    .write(to: icon.appendingPathComponent("icon.json"))

// Fallback .icns for builds without Xcode: the system's own rendering of the layered icon when actool
// is available, otherwise the flat drawing.
let tmpOut = fm.temporaryDirectory.appendingPathComponent("AppIconCompiled")
try? fm.removeItem(at: tmpOut)
try fm.createDirectory(at: tmpOut, withIntermediateDirectories: true)
let actool = Process()
actool.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
actool.arguments = ["actool", "--compile", tmpOut.path, "--platform", "macosx", "--minimum-deployment-target", "26.0",
                    "--app-icon", "AppIcon", "--output-partial-info-plist", tmpOut.appendingPathComponent("p.plist").path, icon.path]
var env = ProcessInfo.processInfo.environment
if fm.fileExists(atPath: "/Applications/Xcode.app") { env["DEVELOPER_DIR"] = "/Applications/Xcode.app/Contents/Developer" }
actool.environment = env
actool.standardOutput = FileHandle.nullDevice
actool.standardError = FileHandle.nullDevice
try? actool.run(); actool.waitUntilExit()
let compiledIcns = tmpOut.appendingPathComponent("AppIcon.icns")
let icnsOut = resources.appendingPathComponent("AppIcon.icns")
if actool.terminationStatus == 0, fm.fileExists(atPath: compiledIcns.path) {
    try? fm.removeItem(at: icnsOut)
    try fm.copyItem(at: compiledIcns, to: icnsOut)
    print("Done (layered): \(resources.path)")
    exit(0)
}
let master = render("indigo", theme: "light")
let tmpset = fm.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: tmpset)
try fm.createDirectory(at: tmpset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try writePNG(master, px: base, to: tmpset.appendingPathComponent("icon_\(base)x\(base).png"))
    try writePNG(master, px: base * 2, to: tmpset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", tmpset.path, "-o", icnsOut.path]
try p.run(); p.waitUntilExit()
guard p.terminationStatus == 0 else {
    print("iconutil failed")
    exit(1)
}
print("Done (layered; flat .icns, no actool): \(resources.path)")
