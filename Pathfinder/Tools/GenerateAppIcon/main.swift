//
//  main.swift
//  GenerateAppIcon
//
//  Created by MacZone on 30.12.2026.
//
//  Draws the three AppIcon images (light, dark, tinted) in the look of the
//  onboarding map. Not part of any app target. Run from the folder that
//  contains Pathfinder.xcodeproj:
//
//  xcrun -sdk macosx swiftc -O Tools/GenerateAppIcon/main.swift -o "$TMPDIR/GenerateAppIcon" && "$TMPDIR/GenerateAppIcon" Pathfinder/Assets.xcassets/AppIcon.appiconset
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let pixels = 1024
let side = CGFloat(pixels)

guard CommandLine.arguments.count == 2,
      let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
else {
    fputs("usage: GenerateAppIcon <appiconset folder>\n", stderr)
    exit(1)
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

struct Theme {
    let fileName: String
    let land: UInt32
    let contour: UInt32
    let indexContour: UInt32
    let park: UInt32
    let parkContour: UInt32
    let riverEdge: UInt32
    let river: UInt32
    let roadEdge: UInt32
    let road: UInt32
    let casing: UInt32
    let startCenter: UInt32
    let routeStart: UInt32
    let routeEnd: UInt32
    let pin: UInt32
    let pinDot: UInt32
}

let themes = [
    Theme(
        fileName: "AppIcon.png",
        land: 0xEFECE4, contour: 0xCBC0A8, indexContour: 0xB2A17C,
        park: 0xCFE3BF, parkContour: 0xA9C596,
        riverEdge: 0x9CC4DF, river: 0xB9D8EE,
        roadEdge: 0xE3CF98, road: 0xFCEDBE,
        casing: 0xFFFFFF, startCenter: 0xFFFFFF, routeStart: 0x27C500, routeEnd: 0x0A6300,
        pin: 0x172133, pinDot: 0xFFFFFF
    ),
    Theme(
        fileName: "AppIcon-Dark.png",
        land: 0x1B232E, contour: 0x354252, indexContour: 0x4C5B6E,
        park: 0x1F3534, parkContour: 0x365650,
        riverEdge: 0x2E5A7C, river: 0x214663,
        roadEdge: 0x3A4352, road: 0x505A6B,
        casing: 0xF2F5F7, startCenter: 0xF2F5F7, routeStart: 0x5CFF33, routeEnd: 0x22B800,
        pin: 0xF2F5F7, pinDot: 0x1B232E
    ),
    Theme(
        fileName: "AppIcon-Tinted.png",
        land: 0x111111, contour: 0x333333, indexContour: 0x4E4E4E,
        park: 0x1C1C1C, parkContour: 0x424242,
        riverEdge: 0x3C3C3C, river: 0x2A2A2A,
        roadEdge: 0x3A3A3A, road: 0x3A3A3A,
        casing: 0x111111, startCenter: 0x111111, routeStart: 0xFFFFFF, routeEnd: 0xFFFFFF,
        pin: 0xFFFFFF, pinDot: 0x111111
    ),
]

// Coordinates below have their origin at the top left.

let start = CGPoint(x: 262, y: 770)
/// Where the route ends and the tip of the destination pin stands.
let destination = CGPoint(x: 742, y: 438)

let route: CGPath = {
    let path = CGMutablePath()
    path.move(to: start)
    path.addCurve(to: CGPoint(x: 490, y: 565),
                  control1: CGPoint(x: 500, y: 815), control2: CGPoint(x: 605, y: 680))
    path.addCurve(to: destination,
                  control1: CGPoint(x: 345, y: 418), control2: CGPoint(x: 690, y: 215))
    return path
}()

func curve(from: CGPoint, _ segments: [(CGPoint, CGPoint, CGPoint)]) -> CGPath {
    let path = CGMutablePath()
    path.move(to: from)
    for (control1, control2, end) in segments {
        path.addCurve(to: end, control1: control1, control2: control2)
    }
    return path
}

let river = curve(from: CGPoint(x: 570, y: 1100), [
    (CGPoint(x: 640, y: 750), CGPoint(x: 870, y: 790), CGPoint(x: 1100, y: 590)),
])

let road = curve(from: CGPoint(x: -60, y: 430), [
    (CGPoint(x: 220, y: 450), CGPoint(x: 330, y: 270), CGPoint(x: 420, y: -60)),
])

let park: CGPath = curve(from: CGPoint(x: 640, y: 570), [
    (CGPoint(x: 720, y: 500), CGPoint(x: 880, y: 500), CGPoint(x: 900, y: 570)),
    (CGPoint(x: 915, y: 640), CGPoint(x: 800, y: 700), CGPoint(x: 700, y: 705)),
    (CGPoint(x: 600, y: 700), CGPoint(x: 575, y: 630), CGPoint(x: 640, y: 570)),
])

// An invented terrain: a few broad hills give large, calm contour lines.
let hills: [(center: CGPoint, height: CGFloat, radius: CGFloat)] = [
    (CGPoint(x: 200, y: 170), 1.0, 340), (CGPoint(x: 880, y: 250), 0.85, 300),
    (CGPoint(x: 230, y: 940), 0.76, 320), (CGPoint(x: 900, y: 940), 0.6, 250),
    (CGPoint(x: 520, y: 480), 0.3, 220),
]
func elevation(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
    var total = 0.018 * sin(x / 83) * cos(y / 97)
    for hill in hills {
        let dx = x - hill.center.x
        let dy = y - hill.center.y
        total += hill.height * exp(-(dx * dx + dy * dy) / (hill.radius * hill.radius))
    }
    return total
}

/// Contour lines at one level, traced with marching squares on a 2 px grid.
func contour(level: CGFloat) -> CGPath {
    let step: CGFloat = 2
    // The grid overhangs the image, so that no line end shows at an edge.
    let margin: CGFloat = 20
    let count = Int((side + margin * 2) / step) + 1
    var values = [CGFloat](repeating: 0, count: count * count)
    for row in 0..<count {
        for column in 0..<count {
            values[row * count + column] = elevation(CGFloat(column) * step - margin, CGFloat(row) * step - margin) - level
        }
    }
    let path = CGMutablePath()
    for row in 0..<(count - 1) {
        for column in 0..<(count - 1) {
            let corners = [(column, row), (column + 1, row), (column + 1, row + 1), (column, row + 1)]
            var crossings: [CGPoint] = []
            for index in 0..<4 {
                let a = corners[index]
                let b = corners[(index + 1) % 4]
                let va = values[a.1 * count + a.0]
                let vb = values[b.1 * count + b.0]
                if (va < 0) != (vb < 0) {
                    let t = va / (va - vb)
                    crossings.append(CGPoint(
                        x: (CGFloat(a.0) + CGFloat(b.0 - a.0) * t) * step - margin,
                        y: (CGFloat(a.1) + CGFloat(b.1 - a.1) * t) * step - margin
                    ))
                }
            }
            for index in stride(from: 0, to: crossings.count - 1, by: 2) {
                path.move(to: crossings[index])
                path.addLine(to: crossings[index + 1])
            }
        }
    }
    return path
}

let contourStep: CGFloat = 0.11
/// Every third line is an index contour, drawn heavier.
let contours: [(path: CGPath, isIndex: Bool)] = (1...10).map {
    (contour(level: CGFloat($0) * contourStep + 0.03), $0 % 3 == 0)
}

func draw(_ theme: Theme, in context: CGContext) {
    context.translateBy(x: 0, y: side)
    context.scaleBy(x: 1, y: -1)
    context.setLineCap(.round)
    context.setLineJoin(.round)

    func stroke(_ path: CGPath, _ strokeColor: UInt32, width: CGFloat) {
        context.addPath(path)
        context.setStrokeColor(color(strokeColor))
        context.setLineWidth(width)
        context.strokePath()
    }

    func disc(_ center: CGPoint, radius: CGFloat, _ fillColor: CGColor) {
        context.setFillColor(fillColor)
        context.fillEllipse(in: CGRect(
            x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2
        ))
    }

    func drawContours(thin: UInt32, index: UInt32) {
        for line in contours {
            stroke(line.path, line.isIndex ? index : thin, width: line.isIndex ? 13 : 7)
        }
    }

    context.setFillColor(color(theme.land))
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    drawContours(thin: theme.contour, index: theme.indexContour)

    context.saveGState()
    context.addPath(park)
    context.clip()
    context.setFillColor(color(theme.park))
    context.fill(park.boundingBox)
    drawContours(thin: theme.parkContour, index: theme.parkContour)
    context.restoreGState()

    stroke(road, theme.roadEdge, width: 46)
    stroke(road, theme.road, width: 36)
    stroke(river, theme.riverEdge, width: 92)
    stroke(river, theme.river, width: 76)

    // The route: a soft shadow, the casing, then the gradient line.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: color(0x000000, 0.28))
    stroke(route, theme.casing, width: 88)
    context.restoreGState()

    context.saveGState()
    context.addPath(route)
    context.setLineWidth(56)
    context.replacePathWithStrokedPath()
    context.clip()
    if let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(theme.routeStart), color(theme.routeEnd)] as CFArray,
        locations: [0, 1]
    ) {
        context.drawLinearGradient(
            gradient, start: start, end: destination,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    context.restoreGState()

    // Start dot.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.3))
    disc(start, radius: 66, color(theme.casing))
    context.restoreGState()
    disc(start, radius: 48, color(theme.routeStart))
    disc(start, radius: 21, color(theme.startCenter))

    // The spot under the pin, so that the end of the line reads as a marker.
    disc(destination, radius: 54, color(theme.casing))
    disc(destination, radius: 36, color(theme.routeEnd))

    // Destination pin: a round head that narrows to the end of the route.
    let radius: CGFloat = 100
    let head = CGPoint(x: destination.x, y: destination.y - 162)
    let spread = acos(radius / (destination.y - head.y))
    let pin = CGMutablePath()
    pin.move(to: destination)
    pin.addArc(
        center: head, radius: radius,
        startAngle: .pi / 2 + spread, endAngle: .pi / 2 - spread, clockwise: false
    )
    pin.closeSubpath()

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0x000000, 0.35))
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    stroke(pin, theme.casing, width: 34)
    context.addPath(pin)
    context.setFillColor(color(theme.pin))
    context.fillPath()
    context.endTransparencyLayer()
    context.restoreGState()
    disc(head, radius: 39, color(theme.pinDot))
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

for theme in themes {
    let file = folder.appendingPathComponent(theme.fileName)
    // Without an alpha channel, as the App Store requires for app icons.
    guard let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else {
        fputs("Could not create the context\n", stderr)
        exit(1)
    }
    draw(theme, in: context)
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)
    else {
        fputs("Could not create the image\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fputs("Could not write \(file.path)\n", stderr)
        exit(1)
    }
    print("Wrote \(file.path)")
}
