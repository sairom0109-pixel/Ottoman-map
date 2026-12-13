import AppKit
import ImageIO
import SpriteKit

enum MapArtwork {
    private static let seaRGB: (UInt8, UInt8, UInt8) = (22, 45, 66)
    static let ocean = NSColor(srgbRed: CGFloat(seaRGB.0) / 255, green: CGFloat(seaRGB.1) / 255,
                               blue: CGFloat(seaRGB.2) / 255, alpha: 1)
    static let ink = NSColor(srgbRed: 0.06, green: 0.09, blue: 0.10, alpha: 1)
    static let slate = NSColor(srgbRed: 0.082, green: 0.112, blue: 0.139, alpha: 1)
    static let muted = NSColor(srgbRed: 0.66, green: 0.70, blue: 0.71, alpha: 1)
    static let brass = NSColor(srgbRed: 0.91, green: 0.75, blue: 0.46, alpha: 1)
    static let ivory = NSColor(srgbRed: 0.97, green: 0.94, blue: 0.87, alpha: 1)
    static let countryBorder = NSColor(srgbRed: 55.0 / 255, green: 70.0 / 255, blue: 75.0 / 255, alpha: 1)
    // Haritadaki plakalar (ordu, kuşatma, varış) panellerle aynı koyu laciverti kullanır.
    static let panelFill = AtlasTheme.navy.withAlphaComponent(0.95)
    static let panelEdge = AtlasTheme.brass.withAlphaComponent(0.6)
    static let combat = NSColor(srgbRed: 0.94, green: 0.66, blue: 0.52, alpha: 1)
    static let atlasNeutralLand = NSColor(srgbRed: 0.47, green: 0.43, blue: 0.34, alpha: 1)
    static let atlasShallows = NSColor(srgbRed: 0.45, green: 0.72, blue: 0.80, alpha: 1)
    static let atlasRiver = NSColor(srgbRed: 0.42, green: 0.68, blue: 0.82, alpha: 1)
    static let atlasFrontier = NSColor(srgbRed: 0.20, green: 0.23, blue: 0.22, alpha: 0.74)
    static let atlasInternalLine = NSColor(srgbRed: 0.88, green: 0.81, blue: 0.66, alpha: 0.16)
    // Ülkeler arası sınır: kalın ve koyu, uzaktan bakınca ülkeleri net ayırır.
    static let atlasCountryFrontier = NSColor(srgbRed: 0.09, green: 0.10, blue: 0.11, alpha: 0.88)

    static let atlasSelection = NSColor(srgbRed: 0.97, green: 0.84, blue: 0.58, alpha: 1)
    static let atlasCountryInk = NSColor(srgbRed: 0.98, green: 0.93, blue: 0.81, alpha: 1)
    static let atlasCityInk = NSColor(srgbRed: 0.96, green: 0.93, blue: 0.86, alpha: 1)
    static let atlasWaterInk = NSColor(srgbRed: 0.70, green: 0.79, blue: 0.85, alpha: 1)
    static let atlasLandformInk = NSColor(srgbRed: 0.95, green: 0.87, blue: 0.68, alpha: 0.78)
    static let atlasCityMark = NSColor(srgbRed: 0.91, green: 0.78, blue: 0.55, alpha: 1)
    static var atlasDisplayFont: String { AtlasFonts.display }
    static var atlasTextFont: String { AtlasFonts.text }
    static var atlasItalicFont: String { AtlasFonts.italic }

    static func cityBoundary(on fill: NSColor, opacity: CGFloat) -> NSColor {
        let base = fill.usingColorSpace(.sRGB) ?? atlasNeutralLand
        // A single opaque mix against the actual land avoids stacking
        // translucent pigment at shared junctions. The parchment tone reads as inked gilt on the dark atlas.
        let mix = opacity * 0.36
        return NSColor(srgbRed: base.redComponent + (0.93 - base.redComponent) * mix,
                       green: base.greenComponent + (0.82 - base.greenComponent) * mix,
                       blue: base.blueComponent + (0.60 - base.blueComponent) * mix, alpha: 1)
    }

    static func atlasColor(_ hex: String?) -> NSColor? {
        guard let hex, hex.count == 7, hex.first == "#", let rgb = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                       green: CGFloat((rgb >> 8) & 255) / 255,
                       blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    // Tarihî atlas tonu: canlı renkleri biraz soldurup koyulaştırır, kabartma ve yazı okunaklı kalır.
    static func atlasTone(_ color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        rgb.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return NSColor(hue: hue, saturation: saturation * 0.66, brightness: brightness * 0.86, alpha: 1)
    }

    static let atlasIce = NSColor(srgbRed: 0.72, green: 0.78, blue: 0.82, alpha: 1)

    // Oyunda henüz oynanmayan devlet ve sömürgeler: sahibinin rengi, biraz solgun.
    static func sceneryColor(_ group: String) -> NSColor {
        let colors = ["britain": "#ae5668", "france": "#486aa6", "portugal": "#3b8080", "spain": "#b5813a",
                      "netherlands": "#bd7634", "ottoman": "#9a4048", "boer": "#ab8a52", "green": "#68885a",
                      "olive": "#86864f", "rose": "#a0666c", "violet": "#7b6b94", "gold": "#a88e4c"]
        let base = atlasColor(colors[group]).map(atlasTone) ?? atlasNeutralLand
        return base.blended(withFraction: 0.32, of: atlasNeutralLand) ?? base
    }

    static func countryColor(_ hex: String?, id: Int) -> NSColor {
        let hue = CGFloat(((id % 360) * 137 % 360 + 360) % 360) / 360
        let source = atlasColor(hex) ?? NSColor(calibratedHue: hue, saturation: 0.36, brightness: 0.64, alpha: 1)
        return matteLand(source)
    }

    private static func matteLand(_ source: NSColor) -> NSColor {
        let rgb = source.usingColorSpace(.sRGB) ?? atlasNeutralLand
        let red = rgb.redComponent, green = rgb.greenComponent, blue = rgb.blueComponent
        let luma = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        // Keep the source hue legible in opaque fills, with enough contrast for ivory lettering.
        let tone = 0.07 + 0.88 * luma
        func channel(_ component: CGFloat, tint: CGFloat) -> CGFloat {
            min(1, max(0, tone + (component - luma) * 0.96 + tint))
        }
        return NSColor(srgbRed: channel(red, tint: 0.016), green: channel(green, tint: 0.004),
                       blue: channel(blue, tint: 0.002), alpha: 1)
    }

    private static let oceanTexture = makeTexture { x, y in
        let light = sin(.pi * x) * sin(.pi * y)
        return (seaRGB.0 + UInt8((4 * light).rounded()),
                seaRGB.1 + UInt8((6 * light).rounded()),
                seaRGB.2 + UInt8((8 * light).rounded()))
    }

    static func oceanNode(size: CGSize) -> SKSpriteNode {
        // Gerçek deniz derinliğiyle tonlanmış deniz (generate_sea.swift); yoksa düz doku.
        let depth = Bundle.module.url(forResource: "ocean_depth", withExtension: "jpg")
            .flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            .map { image -> SKTexture in
                let texture = SKTexture(cgImage: image)
                texture.filteringMode = .linear
                return texture
            }
        let node = SKSpriteNode(texture: depth ?? oceanTexture, color: ocean, size: size)
        node.zPosition = -2
        node.name = "map.sea"
        return node
    }

    private static func makeTexture(_ pixel: (Double, Double) -> (UInt8, UInt8, UInt8)) -> SKTexture? {
        let size = 128
        var data = Data(capacity: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let (red, green, blue) = pixel(Double(x) / Double(size - 1), Double(y) / Double(size - 1))
                data.append(contentsOf: [red, green, blue, 255])
            }
        }
        guard let provider = CGDataProvider(data: data as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: size * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true,
                                  intent: .defaultIntent) else { return nil }
        let texture = SKTexture(cgImage: image)
        texture.filteringMode = .linear
        return texture
    }

    static func text(_ value: String, size: CGFloat, color: NSColor,
                     fontName: String = AtlasFonts.interface, tracking: CGFloat = 0) -> SKLabelNode {
        let label = SKLabelNode()
        label.verticalAlignmentMode = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: AtlasFonts.font(fontName, size: size) ?? .systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color,
            .kern: tracking
        ]
        label.attributedText = NSAttributedString(string: value, attributes: attributes)
        return label
    }
}
