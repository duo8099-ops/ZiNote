import AppKit
import CoreGraphics
import Foundation

// Usage: swift generate-dmg-bg.swift <output-png-path> <version-string>
let args = CommandLine.arguments
let outPath = args.count > 1 ? args[1] : "/tmp/dmg-bg.png"
let version = args.count > 2 ? args[2] : "1.0.0"

let ptW: CGFloat = 660
let ptH: CGFloat = 420
let scale: CGFloat = 2
let pxW = Int(ptW * scale)
let pxH = Int(ptH * scale)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: pxW,
    pixelsHigh: pxH,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to create bitmap rep\n", stderr)
    exit(1)
}
// Set physical size to 660x420 pt so Finder interprets this as 144 DPI (@2x Retina)!
rep.size = NSSize(width: ptW, height: ptH)

NSGraphicsContext.saveGraphicsState()
guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Failed to create graphics context\n", stderr)
    exit(1)
}
NSGraphicsContext.current = nsCtx
let cg = nsCtx.cgContext
cg.setAllowsAntialiasing(true)
cg.setShouldAntialias(true)
cg.setAllowsFontSmoothing(true)
cg.setShouldSmoothFonts(true)

// Coordinate system: NSGraphicsContext is bottom-left origin in points (0..660, 0..420)
let bounds = CGRect(x: 0, y: 0, width: ptW, height: ptH)

// 1. Base Quiet Editorial Cool-Mist Gradient
let cs = CGColorSpaceCreateDeviceRGB()
let bgGrad = CGGradient(
    colorsSpace: cs,
    colors: [
        NSColor(calibratedRed: 0.965, green: 0.976, blue: 0.996, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.925, green: 0.945, blue: 0.980, alpha: 1).cgColor
    ] as CFArray,
    locations: [0.0, 1.0]
)!
cg.drawLinearGradient(bgGrad, start: CGPoint(x: 0, y: ptH), end: CGPoint(x: ptW, y: 0), options: [])

// 2. Subtle Cobalt Ambient Glow at top center
let glowGrad = CGGradient(
    colorsSpace: cs,
    colors: [
        NSColor(calibratedRed: 0.180, green: 0.357, blue: 1.0, alpha: 0.11).cgColor,
        NSColor(calibratedRed: 0.180, green: 0.357, blue: 1.0, alpha: 0.0).cgColor
    ] as CFArray,
    locations: [0.0, 1.0]
)!
cg.drawRadialGradient(
    glowGrad,
    startCenter: CGPoint(x: ptW / 2, y: ptH - 40),
    startRadius: 0,
    endCenter: CGPoint(x: ptW / 2, y: ptH - 40),
    endRadius: 340,
    options: [.drawsAfterEndLocation]
)

// 3. Subtle Whiteboard-style Dot Grid
cg.setFillColor(NSColor(calibratedRed: 0.12, green: 0.18, blue: 0.32, alpha: 0.075).cgColor)
let step: CGFloat = 22
var gx: CGFloat = 18
while gx < ptW - 10 {
    var gy: CGFloat = 18
    while gy < ptH - 10 {
        cg.fillEllipse(in: CGRect(x: gx - 0.85, y: gy - 0.85, width: 1.7, height: 1.7))
        gy += step
    }
    gx += step
}

// Helper for flipping top-down Y -> bottom-up Y
func yTop(_ topY: CGFloat, height: CGFloat = 0) -> CGFloat {
    ptH - topY - height
}

// 4. Header: "ZiNote" + version pill + quiet install cue
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont(name: "PingFangSC-Semibold", size: 26) ?? NSFont.systemFont(ofSize: 26, weight: .bold),
    .foregroundColor: NSColor(calibratedRed: 0.078, green: 0.090, blue: 0.122, alpha: 1),
    .kern: -0.4
]
let titleStr = NSAttributedString(string: "ZiNote", attributes: titleAttrs)
let titleSize = titleStr.size()

let badgeText = "v\(version)"
let badgeAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold),
    .foregroundColor: NSColor(calibratedRed: 0.180, green: 0.357, blue: 1.0, alpha: 1)
]
let badgeStr = NSAttributedString(string: badgeText, attributes: badgeAttrs)
let badgeSize = badgeStr.size()
let badgePadX: CGFloat = 9
let badgeW = badgeSize.width + badgePadX * 2
let badgeH: CGFloat = 22

let headerTotalW = titleSize.width + 10 + badgeW
let headerX = (ptW - headerTotalW) / 2
let headerTopY: CGFloat = 38

titleStr.draw(at: CGPoint(x: headerX, y: yTop(headerTopY, height: titleSize.height)))

let badgeRect = CGRect(
    x: headerX + titleSize.width + 10,
    y: yTop(headerTopY + (titleSize.height - badgeH) / 2 + 1, height: badgeH),
    width: badgeW,
    height: badgeH
)
let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: 11, yRadius: 11)
NSColor(calibratedRed: 0.180, green: 0.357, blue: 1.0, alpha: 0.10).setFill()
badgePath.fill()
NSColor(calibratedRed: 0.180, green: 0.357, blue: 1.0, alpha: 0.22).setStroke()
badgePath.lineWidth = 1
badgePath.stroke()
badgeStr.draw(at: CGPoint(
    x: badgeRect.minX + badgePadX,
    y: badgeRect.minY + (badgeH - badgeSize.height) / 2 - 0.5
))

let subAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont(name: "PingFangSC-Regular", size: 13.5) ?? NSFont.systemFont(ofSize: 13.5, weight: .regular),
    .foregroundColor: NSColor(calibratedRed: 0.306, green: 0.337, blue: 0.408, alpha: 1)
]
let subStr = NSAttributedString(string: "将 ZiNote 拖入右侧 Applications 文件夹即可完成安装", attributes: subAttrs)
let subSize = subStr.size()
subStr.draw(at: CGPoint(x: (ptW - subSize.width) / 2, y: yTop(82, height: subSize.height)))

// 5. Two Clean Elevated Drop Cards centered at x=185 and x=475, icon center y_top=222
let cardW: CGFloat = 178
let cardH: CGFloat = 186
let cardTopY: CGFloat = 136
let leftCenterX: CGFloat = 185
let rightCenterX: CGFloat = 475

let leftCardRect = CGRect(x: leftCenterX - cardW / 2, y: yTop(cardTopY, height: cardH), width: cardW, height: cardH)
let rightCardRect = CGRect(x: rightCenterX - cardW / 2, y: yTop(cardTopY, height: cardH), width: cardW, height: cardH)

// Left Card (ZiNote App Showcase Card)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -8), blur: 22, color: NSColor(calibratedRed: 0.08, green: 0.12, blue: 0.24, alpha: 0.08).cgColor)
let leftPath = NSBezierPath(roundedRect: leftCardRect, xRadius: 22, yRadius: 22)
NSColor(calibratedWhite: 1.0, alpha: 0.92).setFill()
leftPath.fill()
cg.restoreGState()
NSColor(calibratedRed: 0.82, green: 0.86, blue: 0.93, alpha: 0.95).setStroke()
leftPath.lineWidth = 1.1
leftPath.stroke()

// Right Card (Applications Drop Target Card with subtle dashed Cobalt outline)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: NSColor(calibratedRed: 0.18, green: 0.35, blue: 1.0, alpha: 0.06).cgColor)
let rightPath = NSBezierPath(roundedRect: rightCardRect, xRadius: 22, yRadius: 22)
NSColor(calibratedRed: 0.945, green: 0.965, blue: 1.0, alpha: 0.78).setFill()
rightPath.fill()
cg.restoreGState()
NSColor(calibratedRed: 0.180, green: 0.357, blue: 1.0, alpha: 0.42).setStroke()
rightPath.lineWidth = 1.5
let dash: [CGFloat] = [6, 5]
rightPath.setLineDash(dash, count: 2, phase: 0)
rightPath.stroke()

// 6. Center Directional Cobalt Pill + Crisp Arrow (between x=274 and x=386)
let arrowCenterY = yTop(222)
let pillW: CGFloat = 56
let pillH: CGFloat = 34
let pillRect = CGRect(x: ptW / 2 - pillW / 2, y: arrowCenterY - pillH / 2, width: pillW, height: pillH)

cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -4), blur: 14, color: NSColor(calibratedRed: 0.18, green: 0.357, blue: 1.0, alpha: 0.20).cgColor)
let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 17, yRadius: 17)
NSColor(calibratedWhite: 1.0, alpha: 0.96).setFill()
pillPath.fill()
cg.restoreGState()
NSColor(calibratedRed: 0.180, green: 0.357, blue: 1.0, alpha: 0.24).setStroke()
pillPath.lineWidth = 1.1
pillPath.stroke()

// Draw quiet-line cobalt arrow inside pill
let arrowPath = NSBezierPath()
arrowPath.lineCapStyle = .round
arrowPath.lineJoinStyle = .round
arrowPath.lineWidth = 2.2
let ax0 = ptW / 2 - 11
let ax1 = ptW / 2 + 10
arrowPath.move(to: CGPoint(x: ax0, y: arrowCenterY))
arrowPath.line(to: CGPoint(x: ax1, y: arrowCenterY))
arrowPath.move(to: CGPoint(x: ax1 - 6.5, y: arrowCenterY + 6.5))
arrowPath.line(to: CGPoint(x: ax1, y: arrowCenterY))
arrowPath.line(to: CGPoint(x: ax1 - 6.5, y: arrowCenterY - 6.5))
NSColor(calibratedRed: 0.180, green: 0.357, blue: 1.0, alpha: 1.0).setStroke()
arrowPath.stroke()

// 7. Quiet Footer Brand Tagline
let footAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont(name: "PingFangSC-Regular", size: 11.5) ?? NSFont.systemFont(ofSize: 11.5),
    .foregroundColor: NSColor(calibratedRed: 0.45, green: 0.49, blue: 0.58, alpha: 0.9)
]
let footStr = NSAttributedString(string: "本地优先 · 笔记 · 待办 · 日历 · 白板", attributes: footAttrs)
let footSize = footStr.size()
footStr.draw(at: CGPoint(x: (ptW - footSize.width) / 2, y: yTop(364, height: footSize.height)))

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try pngData.write(to: URL(fileURLWithPath: outPath))
print("Generated Retina DMG background at \(outPath) (\(pxW)x\(pxH) @2x)")
