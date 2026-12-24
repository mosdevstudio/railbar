#!/usr/bin/env swift
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: make-icon.swift <output.iconset>\n", stderr)
    exit(1)
}
let iconsetPath = args[1]
try FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS Big Sur+ squircle safe inset (~9.7% margin)
    let inset = s * 0.098
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Outer subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.04, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip inside squircle
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    // Background obsidian gradient (#121926 -> #070A10)
    let bgGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.08, green: 0.11, blue: 0.17, alpha: 1),
            CGColor(red: 0.035, green: 0.045, blue: 0.075, alpha: 1)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: s / 2, y: cardRect.maxY), end: CGPoint(x: s / 2, y: cardRect.minY), options: [])

    // Subtle ambient radial glow (SNCF high-speed blue + warm orange horizon)
    let glowGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 59 / 255, green: 130 / 255, blue: 246 / 255, alpha: 0.30),
            CGColor(red: 59 / 255, green: 130 / 255, blue: 246 / 255, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: s * 0.62, y: s * 0.52),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.62, y: s * 0.52),
        endRadius: s * 0.38,
        options: []
    )

    // Luminous speed trail behind the train (from left edge to train body)
    let railY = s * 0.35
    let trailGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 249 / 255, green: 115 / 255, blue: 22 / 255, alpha: 0.0),
            CGColor(red: 249 / 255, green: 115 / 255, blue: 22 / 255, alpha: 0.85),
            CGColor(red: 59 / 255, green: 130 / 255, blue: 246 / 255, alpha: 0.95)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.saveGState()
    let trailRect = CGRect(x: cardRect.minX, y: railY - s * 0.012, width: s * 0.72, height: s * 0.024)
    ctx.addPath(CGPath(roundedRect: trailRect, cornerWidth: s * 0.012, cornerHeight: s * 0.012, transform: nil))
    ctx.clip()
    ctx.drawLinearGradient(trailGrad, start: CGPoint(x: cardRect.minX, y: railY), end: CGPoint(x: cardRect.minX + s * 0.72, y: railY), options: [])
    ctx.restoreGState()

    // Sleek high-speed train silhouette (facing right, minimalist Apple style)
    let trainPath = CGMutablePath()
    let tLeft = s * 0.16
    let tBottom = railY + s * 0.028
    let tTop = s * 0.62
    let tNoseX = s * 0.81

    trainPath.move(to: CGPoint(x: tLeft, y: tBottom))
    trainPath.addLine(to: CGPoint(x: tLeft, y: tTop))
    trainPath.addLine(to: CGPoint(x: s * 0.54, y: tTop))
    // Aerodynamic TGV nose curve
    trainPath.addCurve(
        to: CGPoint(x: tNoseX, y: tBottom + s * 0.045),
        control1: CGPoint(x: s * 0.68, y: tTop),
        control2: CGPoint(x: s * 0.80, y: tBottom + s * 0.14)
    )
    trainPath.addQuadCurve(
        to: CGPoint(x: tNoseX - s * 0.045, y: tBottom),
        control: CGPoint(x: tNoseX + s * 0.005, y: tBottom)
    )
    trainPath.closeSubpath()

    // Metallic silver-white train fill
    ctx.saveGState()
    ctx.addPath(trainPath)
    ctx.clip()
    let bodyGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 1),
            CGColor(red: 0.76, green: 0.80, blue: 0.86, alpha: 1)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(bodyGrad, start: CGPoint(x: s / 2, y: tTop), end: CGPoint(x: s / 2, y: tBottom), options: [])

    // Dark panoramic cockpit + window band
    let windowPath = CGMutablePath()
    windowPath.move(to: CGPoint(x: tLeft, y: tTop - s * 0.045))
    windowPath.addLine(to: CGPoint(x: s * 0.56, y: tTop - s * 0.045))
    windowPath.addQuadCurve(
        to: CGPoint(x: s * 0.72, y: tBottom + s * 0.105),
        control: CGPoint(x: s * 0.66, y: tTop - s * 0.05)
    )
    windowPath.addLine(to: CGPoint(x: tLeft, y: tBottom + s * 0.105))
    windowPath.closeSubpath()
    ctx.addPath(windowPath)
    ctx.setFillColor(CGColor(red: 0.06, green: 0.08, blue: 0.13, alpha: 1))
    ctx.fillPath()

    // Carmillon / Orange signature livery accent stripe
    let stripeRect = CGRect(x: tLeft, y: tBottom + s * 0.045, width: s * 0.44, height: s * 0.032)
    ctx.setFillColor(CGColor(red: 249 / 255, green: 115 / 255, blue: 22 / 255, alpha: 1))
    ctx.fill(stripeRect)

    // Subtle Wi-Fi wave arcs above roof
    ctx.restoreGState()

    // Crisp headlight dot
    let headDot = CGRect(x: tNoseX - s * 0.042, y: tBottom + s * 0.025, width: s * 0.032, height: s * 0.020)
    ctx.setFillColor(CGColor(red: 1.0, green: 0.96, blue: 0.80, alpha: 1))
    ctx.addPath(CGPath(roundedRect: headDot, cornerWidth: s * 0.01, cornerHeight: s * 0.01, transform: nil))
    ctx.fillPath()

    // Subtle minimalist signal arcs top-left of train
    ctx.setLineCap(.round)
    for (idx, r) in [s * 0.055, s * 0.095, s * 0.135].enumerated() {
        ctx.setStrokeColor(CGColor(red: 59 / 255, green: 130 / 255, blue: 246 / 255, alpha: 0.85 - CGFloat(idx) * 0.22))
        ctx.setLineWidth(s * 0.018)
        ctx.addArc(
            center: CGPoint(x: s * 0.34, y: tTop + s * 0.02),
            radius: r,
            startAngle: .pi * 0.25,
            endAngle: .pi * 0.75,
            clockwise: false
        )
        ctx.strokePath()
    }

    // Inner glass border highlight
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(max(1, s * 0.008))
    ctx.strokePath()

    ctx.restoreGState()

    let cgImage = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])!
}

let sizes: [(String, Int)] = [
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

for (filename, px) in sizes {
    let data = renderIcon(size: px)
    try data.write(to: URL(fileURLWithPath: iconsetPath).appendingPathComponent(filename))
}
print("Generated iconset at \(iconsetPath)")
