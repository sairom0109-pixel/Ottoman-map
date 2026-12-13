// Şehir merkezleri için açıklık ölçüsü: çevredeki çöl / kurak alan oranı (0-1).
// Girdi (stdin): her satırda "lon lat". Çıktı: aynı sırada bir sayı.
// Kaynak: Natural Earth NE1_50M_SR_W (kamu malı), tools/fetch_geodata.py indirir.
import CoreGraphics
import Foundation
import ImageIO

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: "tools/geo_cache/NE1_50M_SR_W/NE1_50M_SR_W.tif") as CFURL, nil),
      let cover = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fatalError("NE1 landcover missing") }
var data = [UInt8](repeating: 0, count: cover.width * cover.height * 4)
CGContext(data: &data, width: cover.width, height: cover.height, bitsPerComponent: 8, bytesPerRow: cover.width * 4,
          space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    .draw(cover, in: CGRect(x: 0, y: 0, width: cover.width, height: cover.height))

func dryness(_ lon: Double, _ lat: Double) -> Double {
    let x = (Int(((lon + 180) / 360 * Double(cover.width)).rounded(.down)) + cover.width) % cover.width
    let y = max(0, min(cover.height - 1, Int((90 - lat) / 180 * Double(cover.height))))
    let o = (y * cover.width + x) * 4
    let r = Double(data[o]), g = Double(data[o + 1]), b = Double(data[o + 2])
    // Kum ve kurak bozkır: kırmızı baskın, yeşil ve maviden açık.
    return max(0, min(1, (r - 196) / 30)) * max(0, min(1, (r - b - 10) / 24)) * max(0, min(1, (r - g + 4) / 16))
}

while let line = readLine() {
    let parts = line.split(separator: " ").compactMap { Double($0) }
    guard parts.count == 2 else { print("0"); continue }
    let (lon, lat) = (parts[0], parts[1])
    var sum = 0.0, count = 0.0
    // 1,5 derecelik daire içinde örnekle.
    for dy in stride(from: -1.5, through: 1.5, by: 0.25) {
        for dx in stride(from: -1.5, through: 1.5, by: 0.25) where dx * dx + dy * dy <= 2.25 {
            sum += dryness(lon + dx / max(0.3, cos(lat * .pi / 180)), lat + dy)
            count += 1
        }
    }
    // Merkez (vaha, nehir vadisi) yeşilse şehir küçük kalır.
    var near = 0.0, nearCount = 0.0
    for dy in stride(from: -0.3, through: 0.3, by: 0.1) {
        for dx in stride(from: -0.3, through: 0.3, by: 0.1) { near += dryness(lon + dx, lat + dy); nearCount += 1 }
    }
    print(String(format: "%.3f", min(sum / count, 0.35 * sum / count + 0.65 * near / nearCount)))
}
