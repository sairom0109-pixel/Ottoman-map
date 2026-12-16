import SpriteKit
import SwiftUI

enum Parchment {
    // Renkler ortak tasarım dilinden gelir (AtlasTheme): kâğıt, mürekkep, pirinç ve lacivert.
    static let light = AtlasTheme.paper
    static let shade = AtlasTheme.paperShade
    static let ink = AtlasTheme.ink
    static let muted = AtlasTheme.inkMuted
    static let edge = AtlasTheme.brass
    static let accent = AtlasTheme.navy
    /// Kâğıt üstünde okunur uyarı mürekkebi (koyu kırmızı); haritadaki açık renk kâğıtta silik kalır.
    static let alarm = NSColor(srgbRed: 0.55, green: 0.16, blue: 0.12, alpha: 1)

    static let texture: SKTexture? = {
        if let paper = AtlasTheme.paperImage, let image = paper.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return SKTexture(cgImage: image)
        }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 64, height: 128, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: colorSpace,
                                        colors: [shade.cgColor, light.cgColor, shade.cgColor] as CFArray,
                                        locations: [0, 0.58, 1]) else { return nil }
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 64, y: 128), options: [])
        return context.makeImage().map { SKTexture(cgImage: $0) }
    }()

    static func style(_ plate: SKShapeNode) {
        plate.fillTexture = texture
        plate.fillColor = texture == nil ? light : .white
        plate.strokeColor = AtlasTheme.navy
        plate.lineWidth = 2.4
    }

    /// İç pirinç çizgi ve köşe süsleri (SwiftUI panellerdeki çerçevenin aynısı).
    static func corners(in bounds: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.addRoundedRect(in: bounds.insetBy(dx: 3.4, dy: 3.4), cornerWidth: 4, cornerHeight: 4)
        path.addPath(AtlasTheme.cornerOrnaments(in: bounds))
        return path
    }
}

struct AtlasProgress: View {
    let completed: Int
    let total: Int
    var tint: Color = Color(nsColor: Parchment.accent)
    var unit = "gün"

    var body: some View {
        GeometryReader { geometry in
            let fraction = min(1, max(0, CGFloat(completed) / CGFloat(max(1, total))))
            Capsule().fill(Color(nsColor: Parchment.edge).opacity(0.2))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint)
                        .frame(width: geometry.size.width * fraction)
                }
        }
        .frame(height: 4)
        .accessibilityLabel("İlerleme")
        .accessibilityValue("\(completed) / \(total) \(unit)")
    }
}

