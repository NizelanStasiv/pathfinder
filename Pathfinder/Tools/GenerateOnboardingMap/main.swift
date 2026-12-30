//
//  main.swift
//  GenerateOnboardingMap
//
//  Created by MacZone on 29.12.2026.
//
//  Draws the OnboardingMap image from the app's street geometry. Not part of
//  any app target. Run from the folder that contains Pathfinder.xcodeproj:
//
//  xcrun -sdk macosx swiftc -O Pathfinder/Flows/Onboarding/Models/StreetMap.swift "Pathfinder/Flows/Onboarding/Models/StreetMap+City.swift" Tools/GenerateOnboardingMap/main.swift -o "$TMPDIR/GenerateOnboardingMap" && "$TMPDIR/GenerateOnboardingMap" Pathfinder/Assets.xcassets/OnboardingMap.imageset
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// iOS shows a black launch screen when the decoded image (4 bytes per pixel)
// exceeds 25,000,000 bytes, so the side cannot be larger than 2500 pixels.
// The largest screens upscale it by up to 15%.
let pixels = 2496
let map = StreetMap.city
let mapSize = map.size

guard CommandLine.arguments.count == 2,
      let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
          data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
          space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      )
else {
    fputs("usage: GenerateOnboardingMap <imageset folder>\n", stderr)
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

// Map coordinates have their origin at the top left.
context.translateBy(x: 0, y: CGFloat(pixels))
context.scaleBy(x: CGFloat(pixels) / mapSize.width, y: -CGFloat(pixels) / mapSize.height)
context.setLineCap(.round)
context.setLineJoin(.round)

func addPolyline(_ points: [CGPoint], closed: Bool = false) {
    context.addLines(between: points)
    if closed { context.closePath() }
}

func fill(_ points: [CGPoint], _ fillColor: CGColor) {
    addPolyline(points, closed: true)
    context.setFillColor(fillColor)
    context.fillPath()
}

func stroke(_ points: [CGPoint], _ strokeColor: CGColor, width: CGFloat, closed: Bool = false) {
    addPolyline(points, closed: closed)
    context.setStrokeColor(strokeColor)
    context.setLineWidth(width)
    context.strokePath()
}

// Land, the same color as OnboardingPalette.land.
context.setFillColor(color(0xEFECE4))
context.fill(CGRect(origin: .zero, size: mapSize))

// Contour lines of an invented terrain, traced with marching squares.
let hills: [(center: CGPoint, height: CGFloat, radius: CGFloat)] = [
    (CGPoint(x: 260, y: 250), 1.0, 260), (CGPoint(x: 930, y: 520), 0.9, 230),
    (CGPoint(x: 420, y: 1040), 0.8, 250), (CGPoint(x: 640, y: 420), 0.45, 150),
    (CGPoint(x: 1080, y: 1100), 0.7, 220),
]
func elevation(_ point: CGPoint) -> CGFloat {
    var total = 0.05 * sin(point.x / 47) * cos(point.y / 61)
    for hill in hills {
        let distance = point.distance(to: hill.center) / hill.radius
        total += hill.height * exp(-distance * distance)
    }
    return total
}

func drawContours(level: CGFloat, width: CGFloat) {
    let step: CGFloat = 8
    var y: CGFloat = 0
    while y < mapSize.height {
        var x: CGFloat = 0
        while x < mapSize.width {
            let corners = [
                CGPoint(x: x, y: y), CGPoint(x: x + step, y: y),
                CGPoint(x: x + step, y: y + step), CGPoint(x: x, y: y + step),
            ]
            var crossings: [CGPoint] = []
            for index in 0..<4 {
                let a = corners[index]
                let b = corners[(index + 1) % 4]
                let va = elevation(a) - level
                let vb = elevation(b) - level
                if (va < 0) != (vb < 0) {
                    let t = va / (va - vb)
                    crossings.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                }
            }
            for index in stride(from: 0, to: crossings.count - 1, by: 2) {
                context.move(to: crossings[index])
                context.addLine(to: crossings[index + 1])
            }
            x += step
        }
        y += step
    }
    context.setStrokeColor(color(0x9A8560, 0.45))
    context.setLineWidth(width)
    context.strokePath()
}

/// Outline of a rectangle in lattice coordinates, warped like the streets.
func warpedOutline(_ rect: CGRect) -> [CGPoint] {
    let corners = [
        CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
        CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
    ]
    return (0..<4).flatMap { index -> [CGPoint] in
        let a = corners[index]
        let b = corners[(index + 1) % 4]
        let pieces = max(Int(a.distance(to: b) / 4), 1)
        return (0..<pieces).map { piece in
            let t = CGFloat(piece) / CGFloat(pieces)
            return CityLayout.warp(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
        }
    }
}

let columns = CityLayout.columns
let rows = CityLayout.rows
var random = SeededRandomNumberGenerator(seed: 7)

let parkOutlines = CityLayout.parks.map { park in
    warpedOutline(CGRect(
        x: columns[park.columns.lowerBound], y: rows[park.rows.lowerBound],
        width: columns[park.columns.upperBound] - columns[park.columns.lowerBound],
        height: rows[park.rows.upperBound] - rows[park.rows.lowerBound]
    ))
}
for outline in parkOutlines {
    fill(outline, color(0xCFE3BF))
}

let thinLevels: [CGFloat] = [0.12, 0.2, 0.28, 0.36, 0.52, 0.6, 0.68, 0.84, 0.92]
for level in thinLevels { drawContours(level: level, width: 0.9) }
for level in [0.44, 0.76, 1.0] as [CGFloat] { drawContours(level: level, width: 1.6) }

// Park walkways and trees.
for (park, outline) in zip(CityLayout.parks, parkOutlines) {
    let minU = columns[park.columns.lowerBound] + 14
    let maxU = columns[park.columns.upperBound] - 14
    let minV = rows[park.rows.lowerBound] + 14
    let maxV = rows[park.rows.upperBound] - 14
    let walkway = (0...24).map { step -> CGPoint in
        let t = CGFloat(step) / 24
        return CityLayout.warp(minU + (maxU - minU) * t, maxV - (maxV - minV) * t + 22 * sin(t * .pi * 2))
    }
    stroke(walkway, color(0xF7F5EE), width: 5)
    for _ in 0..<(outline.count / 5) {
        let center = CityLayout.warp(
            CGFloat.random(in: minU...maxU, using: &random),
            CGFloat.random(in: minV...maxV, using: &random)
        )
        let radius = CGFloat.random(in: 3...7, using: &random)
        context.setFillColor(color(0xB3D0A0, 0.8))
        context.fillEllipse(in: CGRect(
            x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2
        ))
    }
}

stroke(CityLayout.river, color(0x9CC4DF), width: CityLayout.riverWidth + 5)
stroke(CityLayout.river, color(0xB9D8EE), width: CityLayout.riverWidth)

// Buildings: each block is split into parcels, and any parcel that would touch
// a street, the river or a park is left out.
func split(_ rect: CGRect, depth: Int) -> [CGRect] {
    let longest = max(rect.width, rect.height)
    guard depth < 3, longest > 34, depth == 0 || Int.random(in: 0..<4, using: &random) > 0 else {
        return [rect]
    }
    let gap: CGFloat = 4
    let share = CGFloat.random(in: 0.38...0.62, using: &random)
    let first: CGRect
    let second: CGRect
    if rect.width > rect.height {
        first = CGRect(x: rect.minX, y: rect.minY, width: rect.width * share - gap / 2, height: rect.height)
        second = CGRect(x: first.maxX + gap, y: rect.minY, width: rect.maxX - first.maxX - gap, height: rect.height)
    } else {
        first = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * share - gap / 2)
        second = CGRect(x: rect.minX, y: first.maxY + gap, width: rect.width, height: rect.maxY - first.maxY - gap)
    }
    return split(first, depth: depth + 1) + split(second, depth: depth + 1)
}

func isClear(_ outline: [CGPoint]) -> Bool {
    let bounds = outline.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    let nearby = map.segments.filter { segment in
        let a = map.nodes[segment.start]
        let b = map.nodes[segment.end]
        let box = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        return box.insetBy(dx: -20, dy: -20).intersects(bounds)
    }
    return outline.allSatisfy { point in
        CityLayout.distanceToRiver(point) > CityLayout.riverWidth / 2 + 8
            && nearby.allSatisfy { segment in
                point.distance(toSegmentFrom: map.nodes[segment.start], to: map.nodes[segment.end])
                    > segment.kind.width / 2 + 3.5
            }
    }
}

func isInPark(column: Int, row: Int) -> Bool {
    CityLayout.parks.contains {
        column >= $0.columns.lowerBound && column < $0.columns.upperBound
            && row >= $0.rows.lowerBound && row < $0.rows.upperBound
    }
}

let buildingColors: [UInt32] = [0xDDD7CB, 0xD8D2C6, 0xE2DCD0, 0xD5D0C7]
for row in 0..<(rows.count - 1) {
    for column in 0..<(columns.count - 1) where !isInPark(column: column, row: row) {
        func inset(_ isMajor: Bool) -> CGFloat {
            (isMajor ? StreetMap.StreetKind.major.width : StreetMap.StreetKind.minor.width) / 2 + 5
        }
        let left = columns[column] + inset(CityLayout.majorColumns.contains(column))
        let right = columns[column + 1] - inset(CityLayout.majorColumns.contains(column + 1))
        let top = rows[row] + inset(CityLayout.majorRows.contains(row))
        let bottom = rows[row + 1] - inset(CityLayout.majorRows.contains(row + 1))
        guard right > left, bottom > top else { continue }

        for parcel in split(CGRect(x: left, y: top, width: right - left, height: bottom - top), depth: 0) {
            let outline = warpedOutline(parcel)
            guard parcel.width > 6, parcel.height > 6, isClear(outline) else { continue }
            fill(outline, color(buildingColors.randomElement(using: &random) ?? 0xDDD7CB))
            stroke(outline, color(0xC4BCAC), width: 0.9, closed: true)
        }
    }
}

// Streets: all edges first, then all surfaces, so junctions stay open.
func drawStreets(kind: StreetMap.StreetKind, extraWidth: CGFloat, _ strokeColor: CGColor) {
    for segment in map.segments where segment.kind == kind {
        context.move(to: map.nodes[segment.start])
        context.addLine(to: map.nodes[segment.end])
    }
    context.setStrokeColor(strokeColor)
    context.setLineWidth(kind.width + extraWidth)
    context.strokePath()
}

drawStreets(kind: .minor, extraWidth: 2.4, color(0xCBC4B5))
drawStreets(kind: .major, extraWidth: 3, color(0xD9C48F))
drawStreets(kind: .minor, extraWidth: 0, color(0xFFFFFF))
drawStreets(kind: .major, extraWidth: 0, color(0xFCEDBE))

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let file = folder.appendingPathComponent("OnboardingMap.png")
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
try """
{
  "images" : [
    {
      "filename" : "OnboardingMap.png",
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}

""".write(to: folder.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("Wrote \(file.path)")
