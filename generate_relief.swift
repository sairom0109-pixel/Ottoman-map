import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Relief overlay tiles: shaded mountains, forests, deserts and snow, transparent over the political colours.
// Inputs from tools/fetch_geodata.py (Terrarium elevation z7, Natural Earth land cover, unzipped).
// Run from the project root; writes Relief/r_<column>_<row>.heic, each 20 x 20 degrees.
// The game shows them only at the 100 km scale and closer, so they carry about 1 km per pixel.

let side = 1536
let zoom = 7
let degrees = 20.0
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func loadImage(_ file: String) -> CGImage? {
    CGImageSourceCreateWithURL(URL(fileURLWithPath: file) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
}

func pixels(_ image: CGImage) -> [UInt8] {
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = CGContext(data: &data, width: image.width, height: image.height, bitsPerComponent: 8,
                            bytesPerRow: image.width * 4, space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return data
}

var elevationTiles: [Int: [Float]] = [:]
func elevation(_ longitude: Double, _ latitude: Double) -> Double {
    let size = (1 << zoom) * 256
    var lon = longitude
    while lon >= 180 { lon -= 360 }
    while lon < -180 { lon += 360 }
    let phi = max(-84, min(84, latitude)) * .pi / 180
    let fx = (lon + 180) / 360 * Double(size) - 0.5, fy = (1 - asinh(tan(phi)) / .pi) / 2 * Double(size) - 0.5
    func at(_ x: Int, _ y: Int) -> Double {
        let x = (x + size) % size, y = max(0, min(size - 1, y))
        let key = (x / 256) * 1000 + y / 256
        if elevationTiles[key] == nil {
            if let image = loadImage("tools/geo_cache/tiles\(zoom)/\(x / 256)_\(y / 256).png"),
               let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) {
                let step = image.bitsPerPixel / 8, row = image.bytesPerRow
                var values = [Float](repeating: 0, count: 65_536)
                for j in 0..<256 {
                    for i in 0..<256 {
                        let o = j * row + i * step
                        values[j * 256 + i] = max(0, Float(bytes[o]) * 256 + Float(bytes[o + 1]) + Float(bytes[o + 2]) / 256 - 32768)
                    }
                }
                elevationTiles[key] = values
            } else {
                elevationTiles[key] = []
            }
        }
        let tile = elevationTiles[key]!
        return tile.isEmpty ? 0 : Double(tile[(y % 256) * 256 + x % 256])
    }
    let x = Int(floor(fx)), y = Int(floor(fy)), u = fx - floor(fx), v = fy - floor(fy)
    return at(x, y) * (1 - u) * (1 - v) + at(x + 1, y) * u * (1 - v) + at(x, y + 1) * (1 - u) * v + at(x + 1, y + 1) * u * v
}

let cover = loadImage("tools/geo_cache/NE1_50M_SR_W/NE1_50M_SR_W.tif")!
let coverPixels = pixels(cover)
func landColor(_ lon: Double, _ lat: Double) -> (Double, Double, Double) {
    let fx = (lon + 180) / 360 * Double(cover.width) - 0.5, fy = (90 - lat) / 180 * Double(cover.height) - 0.5
    let x = Int(floor(fx)), y = Int(floor(fy)), u = fx - floor(fx), v = fy - floor(fy)
    var result = (0.0, 0.0, 0.0)
    for (dx, dy, w) in [(0, 0, (1 - u) * (1 - v)), (1, 0, u * (1 - v)), (0, 1, (1 - u) * v), (1, 1, u * v)] {
        let o = (max(0, min(cover.height - 1, y + dy)) * cover.width + (x + dx + cover.width) % cover.width) * 4
        result.0 += Double(coverPixels[o]) * w
        result.1 += Double(coverPixels[o + 1]) * w
        result.2 += Double(coverPixels[o + 2]) * w
    }
    return result
}

func hash(_ a: Int, _ b: Int) -> Double {
    var h = UInt64(bitPattern: Int64(a &* 374_761_393 &+ b &* 668_265_263))
    h = (h ^ (h >> 13)) &* 1_274_126_177
    return Double((h ^ (h >> 16)) & 0xffff) / 65535
}

let landRings = try JSONDecoder().decode([[[Double]]].self, from: Data(contentsOf: URL(fileURLWithPath: "land_1877.json")))
let land = CGMutablePath()
for ring in landRings {
    land.addLines(between: ring.map { CGPoint(x: $0[0], y: $0[1]) })
    land.closeSubpath()
}

try FileManager.default.createDirectory(atPath: "Relief", withIntermediateDirectories: true)
var written = 0
for row in 0..<7 {
    for column in 0..<18 {
        let west = -180 + Double(column) * degrees, south = -60 + Double(row) * degrees
        var mask = [UInt8](repeating: 0, count: side * side)
        let context = CGContext(data: &mask, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.scaleBy(x: Double(side) / degrees, y: Double(side) / degrees)
        context.translateBy(x: -west, y: -south)
        context.addPath(land)
        context.setFillColor(gray: 1, alpha: 1)
        context.fillPath()
        guard mask.contains(where: { $0 > 0 }) else { continue }

        let step = degrees / Double(side)
        var heights = [Double](repeating: 0, count: (side + 2) * (side + 2))
        for j in 0..<(side + 2) {
            let lat = south + degrees - (Double(j) - 0.5) * step
            for i in 0..<(side + 2) { heights[j * (side + 2) + i] = elevation(west + (Double(i) - 0.5) * step, lat) }
        }
        // A light blur removes the sandpaper grain of the 90 m source cells.
        let raw = heights
        let stride = side + 2
        for j in 1..<(side + 1) {
            for i in 1..<(side + 1) {
                var sum = 0.0
                for dj in -1...1 { for di in -1...1 { sum += raw[(j + dj) * stride + i + di] * (di == 0 && dj == 0 ? 2 : 1) } }
                heights[j * stride + i] = sum / 10
            }
        }
        var output = [UInt8](repeating: 0, count: side * side * 4)
        for j in 0..<side {
            let lat = south + degrees - (Double(j) + 0.5) * step
            let eastMeters = step * 111_320 * max(0.2, cos(lat * .pi / 180)), northMeters = step * 111_320
            for i in 0..<side where mask[j * side + i] > 0 {
                let lon = west + (Double(i) + 0.5) * step
                let c = (j + 1) * (side + 2) + i + 1
                let height = heights[c]
                var r = 0.0, g = 0.0, b = 0.0, a = 0.0 // premultiplied
                func paint(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) {
                    guard alpha > 0 else { return }
                    r = red * alpha + r * (1 - alpha)
                    g = green * alpha + g * (1 - alpha)
                    b = blue * alpha + b * (1 - alpha)
                    a = alpha + a * (1 - alpha)
                }
                let (cr, cg, _) = landColor(lon, lat)
                let blueness = landColor(lon, lat).2
                let forest = max(0, min(1, (cg - cr - 5) / 22))
                let desert = max(0, min(1, (cr - 222) / 14)) * max(0, min(1, (cr - blueness - 14) / 14))
                paint(0.86, 0.68, 0.36, desert * 0.20)
                paint(0.12, 0.32, 0.15, forest * 0.30)
                if forest > 0.12 {
                    // Small round crowns, lit from the north west, thinning with the forest.
                    let cell = 7.0
                    let gx = Int((lon + 180) / step / cell), gy = Int((lat + 90) / step / cell)
                    let px = (lon + 180) / step, py = (lat + 90) / step
                    for (dx, dy) in [(0, 0), (-1, 0), (0, -1), (-1, -1), (1, 0), (0, 1)] {
                        let kx = gx + dx, ky = gy + dy
                        guard hash(kx, ky) < forest * 0.55 else { continue }
                        let ox = (Double(kx) + 0.2 + 0.6 * hash(kx + 7, ky)) * cell, oy = (Double(ky) + 0.2 + 0.6 * hash(kx, ky + 11)) * cell
                        let radius = 2.1 + hash(kx + 3, ky + 5) * 1.3
                        let distance = hypot(px - ox, py - oy)
                        if distance < radius {
                            let light = max(0, min(1, 0.5 + ((ox - px) + (py - oy)) / (2 * radius)))
                            paint(0.04 + 0.30 * light, 0.17 + 0.38 * light, 0.07 + 0.18 * light, min(1, radius - distance) * 0.36)
                            break
                        }
                    }
                }
                paint(0.45, 0.32, 0.20, max(0, min(1, (height - 700) / 2600)) * 0.12)
                paint(0.96, 0.97, 1.0, max(0, min(1, (height - 3600) / 1800)) * 0.45)
                if cr > 225 && blueness > 235 { paint(0.93, 0.95, 0.98, 0.35) } // ice sheet
                // Hill shading, light from the north west.
                let exaggeration = 5.0
                let dx = (heights[c + 1] - heights[c - 1]) / (2 * eastMeters) * exaggeration
                let dy = (heights[c - side - 2] - heights[c + side + 2]) / (2 * northMeters) * exaggeration
                let length = (dx * dx + dy * dy + 1).squareRoot()
                let lit = (0.5 * dx - 0.5 * dy + 0.7071) / length - 0.7071
                if lit < 0 { paint(0.04, 0.04, 0.09, min(0.42, -lit * 0.85)) } else { paint(1.0, 0.96, 0.86, min(0.26, lit * 0.8)) }

                let coverage = Double(mask[j * side + i]) / 255
                let o = (j * side + i) * 4
                output[o] = UInt8(min(255, r * coverage * 255))
                output[o + 1] = UInt8(min(255, g * coverage * 255))
                output[o + 2] = UInt8(min(255, b * coverage * 255))
                output[o + 3] = UInt8(min(255, a * coverage * 255))
            }
        }
        let image = CGContext(data: &output, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                              space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        // HEIC keeps the alpha channel at a fraction of the PNG size.
        let url = URL(fileURLWithPath: "Relief/r_\(column)_\(row).heic") as CFURL
        let destination = CGImageDestinationCreateWithURL(url, UTType.heic.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        CGImageDestinationFinalize(destination)
        written += 1
        if elevationTiles.count > 600 { elevationTiles.removeAll() }
    }
    print("row \(row): \(written) tiles")
    fflush(stdout)
    elevationTiles.removeAll()
}
