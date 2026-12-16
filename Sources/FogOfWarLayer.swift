import AppKit
import CoreImage
import SpriteKit

/// Savaş sisi: oyuncunun istihbaratına göre görülmeyen kara hafifçe kararır.
/// Bugün görülen yerler açık, eskiden görülmüş yerler az, hiç görülmemiş yerler biraz daha koyu.
/// Kenarlar yumuşak, içinde hafif bulut dokusu var; deniz kararmaz.
final class FogOfWarLayer: SKNode {
    enum Level: Equatable {
        case visible, stale, unknown

        var alpha: CGFloat {
            switch self {
            case .visible: 0
            case .stale: 0.2
            case .unknown: 0.36
            }
        }
    }

    struct Area {
        let id: Int
        let path: CGPath
    }

    /// Haritanın tamamı (x: −720…720, y: −360…360) için görüntü çözünürlüğü: birim başına 2 piksel.
    static let pixelsPerUnit: CGFloat = 2
    static let world = CGRect(x: -720, y: -360, width: 1440, height: 720)

    private var current: SKSpriteNode?
    private var shownLevels: [Int: Level]?
    private var generation = 0
    private let queue = DispatchQueue(label: "OttomanMap.fog", qos: .userInitiated)
    private static let mist: CGImage? = makeMist()
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    override init() {
        super.init()
        name = "map.fog"
    }

    required init?(coder: NSCoder) { nil }

    /// Sisi kaldırır (oyuncu yok ya da modern senaryo).
    func clear() {
        generation += 1
        shownLevels = nil
        current?.removeFromParent()
        current = nil
    }

    /// `levels` içinde olmayan alanlar (ör. sömürgeler) `unknown` sayılır.
    func update(areas: [Area], levels: [Int: Level], extras: [CGPath], synchronous: Bool = false) {
        guard levels != shownLevels else { return }
        shownLevels = levels
        generation += 1
        let ticket = generation
        let work = {
            // Görüntü ve dokusu arka planda hazırlanır (16 MB); ana iş parçacığı yalnız yerleştirir.
            let texture = Self.render(areas: areas, levels: levels, extras: extras).map { image -> SKTexture in
                let texture = SKTexture(cgImage: image)
                texture.filteringMode = .linear
                return texture
            }
            let finish = { [weak self] in
                guard let self, ticket == self.generation, let texture else { return }
                self.show(texture)
            }
            if synchronous { finish() } else { DispatchQueue.main.async(execute: finish) }
        }
        if synchronous { work() } else { queue.async(execute: work) }
    }

    private func show(_ texture: SKTexture) {
        let sprite = SKSpriteNode(texture: texture, size: Self.world.size)
        sprite.position = CGPoint(x: Self.world.midX, y: Self.world.midY)
        sprite.name = "map.fog.image"
        addChild(sprite)
        let previous = current
        current = sprite
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || previous == nil {
            previous?.removeFromParent()
            return
        }
        sprite.alpha = 0
        sprite.run(.fadeIn(withDuration: 0.45))
        previous?.run(.sequence([.wait(forDuration: 0.45), .removeFromParent()]))
    }

    static func render(areas: [Area], levels: [Int: Level], extras: [CGPath]) -> CGImage? {
        let width = Int(world.width * pixelsPerUnit), height = Int(world.height * pixelsPerUnit)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: pixelsPerUnit, y: pixelsPerUnit)
        context.translateBy(x: -world.minX, y: -world.minY)
        // Koyu, hafif mavimsi gri: siyah gibi kirli durmaz, haritanın tonuna uyar.
        let tint = (r: 0.05, g: 0.06, b: 0.09)
        func paint(_ path: CGPath, _ level: Level) {
            guard level.alpha > 0 else { return }
            context.setFillColor(CGColor(srgbRed: tint.r, green: tint.g, blue: tint.b, alpha: level.alpha))
            context.addPath(path)
            context.fillPath()
        }
        for path in extras { paint(path, .unknown) }
        for area in areas { paint(area.path, levels[area.id] ?? .unknown) }
        // Açık vilayetler, komşu sömürge dolgusunun taşan kenarını siler.
        context.setBlendMode(.clear)
        for area in areas where levels[area.id] == .visible {
            context.addPath(area.path)
            context.fillPath()
        }
        context.setBlendMode(.normal)
        guard var image = context.makeImage() else { return nil }

        // Yumuşak kenar: yaklaşık 3 piksel (1,5 harita birimi) bulanıklaştırma.
        let input = CIImage(cgImage: image)
        if let blur = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputImageKey: input.clampedToExtent(),
                                                                 kCIInputRadiusKey: 3.0]),
           let output = blur.outputImage?.cropped(to: input.extent),
           let blurred = ciContext.createCGImage(output, from: input.extent) {
            image = blurred
        }

        // Bulut dokusu: sisin koyuluğu yer yer %70–100 arasında değişir.
        guard let mist, let final = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return image
        }
        let full = CGRect(x: 0, y: 0, width: width, height: height)
        final.draw(image, in: full)
        final.setBlendMode(.destinationIn)
        final.interpolationQuality = .medium
        final.draw(mist, in: full)
        return final.makeImage() ?? image
    }

    /// Düşük çözünürlüklü, yumuşak değer gürültüsü (alfa 0,7–1); büyütülünce bulut gibi görünür.
    private static func makeMist() -> CGImage? {
        let width = 360, height = 180
        var generator = SplitMix(seed: 1877)
        func grid(_ cells: Int) -> [Float] { (0..<((cells + 1) * (cells / 2 + 1))).map { _ in Float(generator.next()) } }
        let octaves: [(cells: Int, weight: Float)] = [(12, 0.55), (28, 0.3), (60, 0.15)]
        let grids = octaves.map { grid($0.cells) }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                var value: Float = 0
                for (index, octave) in octaves.enumerated() {
                    let columns = octave.cells + 1
                    let fx = Float(x) / Float(width) * Float(octave.cells)
                    let fy = Float(y) / Float(height) * Float(octave.cells / 2)
                    let x0 = Int(fx), y0 = Int(fy)
                    let tx = fx - Float(x0), ty = fy - Float(y0)
                    let sx = tx * tx * (3 - 2 * tx), sy = ty * ty * (3 - 2 * ty)
                    let g = grids[index]
                    let a = g[y0 * columns + x0], b = g[y0 * columns + x0 + 1]
                    let c = g[(y0 + 1) * columns + x0], d = g[(y0 + 1) * columns + x0 + 1]
                    value += ((a + (b - a) * sx) * (1 - sy) + (c + (d - c) * sx) * sy) * octave.weight
                }
                let alpha = UInt8(max(0, min(255, (0.7 + 0.3 * value) * 255)))
                let offset = (y * width + x) * 4
                pixels[offset] = alpha
                pixels[offset + 1] = alpha
                pixels[offset + 2] = alpha
                pixels[offset + 3] = alpha
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> Double {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53)
        }
    }
}
