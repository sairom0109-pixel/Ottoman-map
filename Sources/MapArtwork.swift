import AppKit
import SpriteKit

enum MapArtwork {
    private static let seaRGB: (UInt8, UInt8, UInt8) = (15, 28, 39)
    static let ocean = NSColor(srgbRed: CGFloat(seaRGB.0) / 255, green: CGFloat(seaRGB.1) / 255,
                               blue: CGFloat(seaRGB.2) / 255, alpha: 1)
    static let ink = NSColor(srgbRed: 0.06, green: 0.09, blue: 0.10, alpha: 1)
    static let slate = NSColor(srgbRed: 0.082, green: 0.112, blue: 0.139, alpha: 1)
    static let muted = NSColor(srgbRed: 0.66, green: 0.70, blue: 0.71, alpha: 1)
    static let brass = NSColor(srgbRed: 0.91, green: 0.75, blue: 0.46, alpha: 1)
    static let ivory = NSColor(srgbRed: 0.97, green: 0.94, blue: 0.87, alpha: 1)
    static let countryBorder = NSColor(srgbRed: 55.0 / 255, green: 70.0 / 255, blue: 75.0 / 255, alpha: 1)
    static let panelFill = slate.withAlphaComponent(0.95)
    static let panelEdge = brass.withAlphaComponent(0.48)
    static let combat = NSColor(srgbRed: 0.94, green: 0.66, blue: 0.52, alpha: 1)
    static let atlasNeutralLand = NSColor(srgbRed: 0.31, green: 0.32, blue: 0.30, alpha: 1)
    static let atlasFrontier = NSColor(srgbRed: 0.20, green: 0.23, blue: 0.22, alpha: 0.74)
    static let atlasInternalLine = NSColor(srgbRed: 0.88, green: 0.81, blue: 0.66, alpha: 0.25)
    static let atlasSelection = NSColor(srgbRed: 0.97, green: 0.84, blue: 0.58, alpha: 1)
    static let atlasCountryInk = NSColor(srgbRed: 0.98, green: 0.93, blue: 0.81, alpha: 1)
    static let atlasCityInk = NSColor(srgbRed: 0.96, green: 0.93, blue: 0.86, alpha: 1)
    static let atlasWaterInk = NSColor(srgbRed: 0.70, green: 0.79, blue: 0.85, alpha: 1)
    static let atlasCityMark = NSColor(srgbRed: 0.91, green: 0.78, blue: 0.55, alpha: 1)
    static let atlasDisplayFont = "Georgia-Bold"
    static let atlasTextFont = "Georgia"
    static let atlasItalicFont = "Georgia-Italic"

    static func cityBoundary(on fill: NSColor, opacity: CGFloat) -> NSColor {
        let base = fill.usingColorSpace(.sRGB) ?? atlasNeutralLand
        let luminance = 0.2126 * base.redComponent + 0.7152 * base.greenComponent + 0.0722 * base.blueComponent
        // A single opaque mix against the actual land avoids stacking
        // translucent pigment at shared junctions.
        let delta = -opacity * min(0.14, 0.045 + luminance * 0.20)
        return NSColor(srgbRed: min(1, max(0, base.redComponent + delta)),
                       green: min(1, max(0, base.greenComponent + delta * 0.94)),
                       blue: min(1, max(0, base.blueComponent + delta * 0.84)), alpha: 1)
    }

    static func atlasColor(_ hex: String?) -> NSColor? {
        guard let hex, hex.count == 7, hex.first == "#", let rgb = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                       green: CGFloat((rgb >> 8) & 255) / 255,
                       blue: CGFloat(rgb & 255) / 255, alpha: 1)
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
        let tone = 0.275 + 0.205 * luma
        func channel(_ component: CGFloat, tint: CGFloat) -> CGFloat {
            min(1, max(0, tone + (component - luma) * 0.63 + tint))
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
        let node = SKSpriteNode(texture: oceanTexture, color: ocean, size: size)
        node.zPosition = -2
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
                     fontName: String = "AvenirNext-DemiBold", tracking: CGFloat = 0) -> SKLabelNode {
        let label = SKLabelNode()
        label.verticalAlignmentMode = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont(name: fontName, size: size) ?? .systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color,
            .kern: tracking
        ]
        label.attributedText = NSAttributedString(string: value, attributes: attributes)
        return label
    }
}
