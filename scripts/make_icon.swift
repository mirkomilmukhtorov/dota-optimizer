import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift make_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

/// Normalized top-down (0...1) facets of the custom forged Dota 2 emblem:
/// 1) Diagonal river slash (narrower forged head top-left, broader sweeping strike bottom-right)
/// 2) Compact chiseled Dire bastion (top-right)
/// 3) Compact chiseled Radiant bastion (bottom-left)
let dotaFacets: [[(CGFloat, CGFloat)]] = [
    // Diagonal river slash
    [
        (0.11, 0.21),
        (0.19, 0.10),
        (0.31, 0.13),
        (0.60, 0.41),
        (0.90, 0.67),
        (0.87, 0.87),
        (0.69, 0.90),
        (0.41, 0.61),
        (0.12, 0.34)
    ],
    // Top-right Dire bastion (compact forged corner stone)
    [
        (0.65, 0.11),
        (0.89, 0.11),
        (0.89, 0.36),
        (0.76, 0.34),
        (0.63, 0.21)
    ],
    // Bottom-left Radiant bastion (compact forged corner stone)
    [
        (0.11, 0.64),
        (0.24, 0.67),
        (0.36, 0.79),
        (0.34, 0.89),
        (0.11, 0.89)
    ]
]

func makeFacetPath(_ pts: [(CGFloat, CGFloat)], in box: CGRect, offset: CGSize = .zero) -> CGPath {
    let path = CGMutablePath()
    guard let first = pts.first else { return path }
    func pt(_ p: (CGFloat, CGFloat)) -> CGPoint {
        CGPoint(
            x: box.minX + p.0 * box.width + offset.width,
            y: box.maxY - p.1 * box.height + offset.height
        )
    }
    path.move(to: pt(first))
    for p in pts.dropFirst() {
        path.addLine(to: pt(p))
    }
    path.closeSubpath()
    return path
}

func makeCombinedEmblemPath(in box: CGRect, offset: CGSize = .zero) -> CGPath {
    let combined = CGMutablePath()
    for facet in dotaFacets {
        combined.addPath(makeFacetPath(facet, in: box, offset: offset))
    }
    return combined
}

func renderIcon(px: Int) -> Data {
    let size = NSSize(width: px, height: px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = size

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let s = CGFloat(px)
    // Official macOS icon safe inset (~100px at 1024px)
    let pad = s * 0.095
    let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let radius = rect.width * 0.224
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // 1. Soft grounded drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.036,
        color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.50)
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(srgbRed: 0.065, green: 0.067, blue: 0.085, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Deep forged obsidian base + molten ember aura clipped to squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgColors = [
        CGColor(srgbRed: 0.155, green: 0.140, blue: 0.160, alpha: 1.0),
        CGColor(srgbRed: 0.072, green: 0.066, blue: 0.080, alpha: 1.0),
        CGColor(srgbRed: 0.036, green: 0.036, blue: 0.046, alpha: 1.0)
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.52, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
    }

    // Molten crimson radial core behind emblem
    let emberCenter = CGPoint(x: rect.midX, y: rect.midY)
    let emberColors = [
        CGColor(srgbRed: 0.94, green: 0.18, blue: 0.11, alpha: 0.34),
        CGColor(srgbRed: 0.72, green: 0.09, blue: 0.06, alpha: 0.14),
        CGColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)
    ] as CFArray
    if let emberGrad = CGGradient(colorsSpace: colorSpace, colors: emberColors, locations: [0.0, 0.45, 1.0]) {
        ctx.drawRadialGradient(
            emberGrad,
            startCenter: emberCenter,
            startRadius: 0,
            endCenter: emberCenter,
            endRadius: rect.width * 0.58,
            options: []
        )
    }

    // Subtle diagonal glass top sheen
    let sheenColors = [
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.11),
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0)
    ] as CFArray
    if let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            sheenGrad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.42),
            options: []
        )
    }
    ctx.restoreGState()

    // 3. Outer anodized rim stroke (subtle silver top fading to crimson-tinted graphite)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rimColors = [
        CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.24),
        CGColor(srgbRed: 0.95, green: 0.35, blue: 0.28, alpha: 0.16),
        CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.08)
    ] as CFArray
    if let rimGrad = CGGradient(colorsSpace: colorSpace, colors: rimColors, locations: [0.0, 0.6, 1.0]) {
        ctx.drawLinearGradient(
            rimGrad,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // 4. Forged Crimson Dota 2 Emblem
    let emblemSide = rect.width * 0.64
    let emblemBox = CGRect(
        x: rect.midX - emblemSide / 2.0,
        y: rect.midY - emblemSide / 2.0,
        width: emblemSide,
        height: emblemSide
    )
    let emblemPath = makeCombinedEmblemPath(in: emblemBox)

    // Deep drop shadow + crimson ember bloom underneath
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.048,
        color: CGColor(srgbRed: 0.96, green: 0.17, blue: 0.10, alpha: 0.52)
    )
    ctx.addPath(emblemPath)
    ctx.setFillColor(CGColor(srgbRed: 0.85, green: 0.16, blue: 0.11, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Main sculpted molten crimson gradient fill
    ctx.saveGState()
    ctx.addPath(emblemPath)
    ctx.clip()

    let crimsonColors = [
        CGColor(srgbRed: 1.00, green: 0.38, blue: 0.24, alpha: 1.0),
        CGColor(srgbRed: 0.91, green: 0.17, blue: 0.12, alpha: 1.0),
        CGColor(srgbRed: 0.58, green: 0.06, blue: 0.06, alpha: 1.0)
    ] as CFArray
    if let crimsonGrad = CGGradient(colorsSpace: colorSpace, colors: crimsonColors, locations: [0.0, 0.45, 1.0]) {
        ctx.drawLinearGradient(
            crimsonGrad,
            start: CGPoint(x: emblemBox.minX, y: emblemBox.maxY),
            end: CGPoint(x: emblemBox.maxX, y: emblemBox.minY),
            options: []
        )
    }

    // Crisp forged inner top-left specular bevel (clipped strictly inside the emblem!)
    let bevelShift = max(1.0, s * 0.010)
    let shiftedDownRight = makeCombinedEmblemPath(in: emblemBox, offset: CGSize(width: bevelShift, height: -bevelShift))
    let topBevelRing = CGMutablePath()
    topBevelRing.addPath(emblemPath)
    topBevelRing.addPath(shiftedDownRight)
    ctx.addPath(topBevelRing)
    ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.76, blue: 0.62, alpha: 0.38))
    ctx.fillPath(using: .evenOdd)

    // Crisp forged inner bottom-right shadow bevel (clipped strictly inside the emblem!)
    let shiftedUpLeft = makeCombinedEmblemPath(in: emblemBox, offset: CGSize(width: -bevelShift, height: bevelShift))
    let bottomBevelRing = CGMutablePath()
    bottomBevelRing.addPath(emblemPath)
    bottomBevelRing.addPath(shiftedUpLeft)
    ctx.addPath(bottomBevelRing)
    ctx.setFillColor(CGColor(srgbRed: 0.18, green: 0.01, blue: 0.01, alpha: 0.42))
    ctx.fillPath(using: .evenOdd)

    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let variants: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in variants {
    let data = renderIcon(px: px)
    try data.write(to: iconsetURL.appendingPathComponent(filename))
}
