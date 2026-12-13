import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Deniz görüntüsü: gerçek deniz derinliğine göre tonlanmış, hafif dokulu dünya denizi.
// Kıyı ve kıta sahanlığı açık, açık okyanus koyu. Girdi: tools/fetch_geodata.py'nin indirdiği
// Terrarium zoom 5 yükseklik karoları (deniz derinliği dahil; Mapzen/AWS Open Data, atıf gerekir).
// Proje kökünden çalıştırılır; ocean_depth.jpg yazar (eşdikdörtgen, -180..180, 90..-90).

let width = 4096, height = 2048
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

var tiles: [Int: [Float]] = [:]
func depthTile(_ x: Int, _ y: Int) -> [Float] {
    let key = x * 100 + y
    if let cached = tiles[key] { return cached }
    var values: [Float] = []
    if let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: "tools/geo_cache/tiles/\(x)_\(y).png") as CFURL, nil),
       let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
        var data = [UInt8](repeating: 0, count: 256 * 256 * 4)
        CGContext(data: &data, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 1024, space: srgb,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            .draw(image, in: CGRect(x: 0, y: 0, width: 256, height: 256))
        values = (0..<65_536).map { i in
            Float(data[i * 4]) * 256 + Float(data[i * 4 + 1]) + Float(data[i * 4 + 2]) / 256 - 32768
        }
    }
    tiles[key] = values
    return values
}

/// Metre cinsinden yükseklik (deniz dibi eksi). Karo yoksa derin deniz sayılır.
func elevation(_ lon: Double, _ lat: Double) -> Double {
    let size = 32.0 * 256
    let phi = max(-84, min(84, lat)) * .pi / 180
    let fx = (lon + 180) / 360 * size - 0.5, fy = (1 - asinh(tan(phi)) / .pi) / 2 * size - 0.5
    func at(_ x: Int, _ y: Int) -> Double {
        let x = (x + Int(size)) % Int(size), y = max(0, min(Int(size) - 1, y))
        let tile = depthTile(x / 256, y / 256)
        return tile.isEmpty ? -4500 : Double(tile[(y % 256) * 256 + x % 256])
    }
    let x = Int(floor(fx)), y = Int(floor(fy)), u = fx - floor(fx), v = fy - floor(fy)
    return at(x, y) * (1 - u) * (1 - v) + at(x + 1, y) * u * (1 - v) + at(x, y + 1) * (1 - u) * v + at(x + 1, y + 1) * u * v
}

func hash(_ a: Int, _ b: Int, _ seed: Int) -> Double {
    var h = UInt64(bitPattern: Int64(a &* 374_761_393 &+ b &* 668_265_263 &+ seed &* 2_147_483_647))
    h = (h ^ (h >> 13)) &* 1_274_126_177
    return Double((h ^ (h >> 16)) & 0xffff) / 65535
}

func noise(_ x: Double, _ y: Double, _ seed: Int) -> Double {
    let ix = Int(floor(x)), iy = Int(floor(y)), fx = x - floor(x), fy = y - floor(y)
    let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
    let a = hash(ix, iy, seed), b = hash(ix + 1, iy, seed), c = hash(ix, iy + 1, seed), d = hash(ix + 1, iy + 1, seed)
    return (a * (1 - sx) + b * sx) * (1 - sy) + (c * (1 - sx) + d * sx) * sy
}

// Derinlik (m) → renk durakları: kıyı, sahanlık, yamaç, okyanus, derin okyanus.
let stops: [(depth: Double, color: (Double, Double, Double))] = [
    (0, (0.215, 0.360, 0.430)),
    (120, (0.170, 0.300, 0.375)),
    (600, (0.122, 0.232, 0.312)),
    (2500, (0.090, 0.180, 0.262)),
    (5500, (0.066, 0.142, 0.215)),
]

func color(depth: Double) -> (Double, Double, Double) {
    let d = max(0, depth)
    guard let upper = stops.firstIndex(where: { $0.depth >= d }) else { return stops.last!.color }
    guard upper > 0 else { return stops[0].color }
    let a = stops[upper - 1], b = stops[upper]
    // Logaritmik geçiş: sığ kısımlar daha ayrıntılı.
    let t = (log(1 + d) - log(1 + a.depth)) / (log(1 + b.depth) - log(1 + a.depth))
    let s = t * t * (3 - 2 * t)
    return (a.color.0 + (b.color.0 - a.color.0) * s, a.color.1 + (b.color.1 - a.color.1) * s,
            a.color.2 + (b.color.2 - a.color.2) * s)
}

var depths = [Double](repeating: 0, count: width * height)
for j in 0..<height {
    let lat = 90 - (Double(j) + 0.5) * 180 / Double(height)
    for i in 0..<width {
        let lon = -180 + (Double(i) + 0.5) * 360 / Double(width)
        // Kara altında sığ deniz rengi kalır (görünmez); kıyı yumuşak geçer.
        depths[j * width + i] = max(0, -elevation(lon, lat))
    }
    if j % 256 == 0 { print("row \(j)"); fflush(stdout) }
}
// Hafif bulanıklık: 5 km'lik basamaklar yerine yumuşak geçiş.
var smooth = depths
for _ in 0..<2 {
    let source = smooth
    for j in 1..<(height - 1) {
        for i in 0..<width {
            let l = (i + width - 1) % width, r = (i + 1) % width
            var sum = source[j * width + i] * 4
            sum += source[j * width + l] + source[j * width + r] + source[(j - 1) * width + i] + source[(j + 1) * width + i]
            smooth[j * width + i] = sum / 8
        }
    }
}

var pixels = [UInt8](repeating: 255, count: width * height * 4)
for j in 0..<height {
    for i in 0..<width {
        var (r, g, b) = color(depth: smooth[j * width + i])
        // Doku: geniş, yumuşak akıntı lekeleri ve çok hafif kâğıt dokusu.
        let x = Double(i) / 64, y = Double(j) / 64
        let swell = (noise(x, y, 1) * 0.6 + noise(x * 2.3, y * 2.3, 2) * 0.3 + noise(x * 5.1, y * 5.1, 3) * 0.1) - 0.5
        let grain = hash(i, j, 9) - 0.5
        let shade = 1 + swell * 0.07 + grain * 0.025
        r *= shade; g *= shade; b *= shade
        let o = (j * width + i) * 4
        pixels[o] = UInt8(max(0, min(255, r * 255)))
        pixels[o + 1] = UInt8(max(0, min(255, g * 255)))
        pixels[o + 2] = UInt8(max(0, min(255, b * 255)))
    }
}
let image = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "ocean_depth.jpg") as CFURL,
                                                  UTType.jpeg.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
CGImageDestinationFinalize(destination)
print("ocean_depth.jpg \(width)x\(height)")
