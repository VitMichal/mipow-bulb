// Renders the app icon: a multicolor light bulb glowing on a night-blue background.
// Usage: swift Support/make_icon.swift <output.png>
// Drawn with plain paths (no SF Symbols, which may not be used in app icons).
import AppKit
import CoreGraphics

let size = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

let c = CGFloat(size) / 2
let glassCenter = CGPoint(x: c, y: 590)
let glassRadius: CGFloat = 225

// Background: deep night gradient.
ctx.drawRadialGradient(gradient([rgb(0x2E1D63), rgb(0x0A0720)], [0, 1]),
                       startCenter: CGPoint(x: c, y: 560), startRadius: 0,
                       endCenter: CGPoint(x: c, y: 560), endRadius: 620, options: .drawsAfterEndLocation)

// Warm glow around the glass.
ctx.drawRadialGradient(gradient([rgb(0xFFB347, 0.75), rgb(0xFF5FA2, 0.30), rgb(0xFF5FA2, 0)], [0, 0.5, 1]),
                       startCenter: glassCenter, startRadius: glassRadius * 0.6,
                       endCenter: glassCenter, endRadius: 470, options: [])

// Glass: circle + tapered neck.
let neckTop: CGFloat = 430, neckBottom: CGFloat = 335, neckHalf: CGFloat = 92
let glass = CGMutablePath()
let startAngle = CGFloat.pi + asin((glassCenter.y - neckTop) / glassRadius) // left side where the neck begins
let endAngle = -asin((glassCenter.y - neckTop) / glassRadius)              // right side
glass.addArc(center: glassCenter, radius: glassRadius, startAngle: endAngle, endAngle: startAngle, clockwise: false)
let leftX = glassCenter.x - glassRadius * cos(asin((glassCenter.y - neckTop) / glassRadius))
glass.addCurve(to: CGPoint(x: c - neckHalf, y: neckBottom),
               control1: CGPoint(x: leftX + 40, y: neckTop - 40), control2: CGPoint(x: c - neckHalf, y: neckBottom + 50))
glass.addLine(to: CGPoint(x: c + neckHalf, y: neckBottom))
let rightX = 2 * c - leftX
glass.addCurve(to: CGPoint(x: rightX, y: neckTop),
               control1: CGPoint(x: c + neckHalf, y: neckBottom + 50), control2: CGPoint(x: rightX - 40, y: neckTop - 40))
glass.closeSubpath()

ctx.saveGState()
ctx.addPath(glass)
ctx.clip()
ctx.drawLinearGradient(gradient([rgb(0xFF4FD8), rgb(0xFF8A3D), rgb(0xFFE14D), rgb(0x3DE8FF)], [0, 0.35, 0.65, 1]),
                       start: CGPoint(x: c - 230, y: 820), end: CGPoint(x: c + 230, y: 340), options: [])
// Soft inner light.
ctx.drawRadialGradient(gradient([rgb(0xFFFFFF, 0.55), rgb(0xFFFFFF, 0)], [0, 1]),
                       startCenter: CGPoint(x: c, y: 600), startRadius: 0,
                       endCenter: CGPoint(x: c, y: 600), endRadius: 200, options: [])
ctx.restoreGState()

// Highlight on the glass.
ctx.saveGState()
ctx.translateBy(x: c - 105, y: 700)
ctx.rotate(by: 0.6)
ctx.setFillColor(rgb(0xFFFFFF, 0.45))
ctx.fillEllipse(in: CGRect(x: -38, y: -70, width: 76, height: 140))
ctx.restoreGState()

// Screw base.
let bands: [(y: CGFloat, w: CGFloat, color: UInt32)] = [
    (290, 190, 0xE3E7EE), (240, 182, 0xC3C9D3), (190, 170, 0xE3E7EE),
]
for band in bands {
    let rect = CGRect(x: c - band.w / 2, y: band.y, width: band.w, height: 40)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 20, cornerHeight: 20, transform: nil))
    ctx.setFillColor(rgb(band.color))
    ctx.fillPath()
}
// Contact tip.
ctx.addPath(CGPath(roundedRect: CGRect(x: c - 55, y: 140, width: 110, height: 60),
                   cornerWidth: 30, cornerHeight: 30, transform: nil))
ctx.setFillColor(rgb(0x7B8494))
ctx.fillPath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
