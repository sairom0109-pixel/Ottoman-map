import SpriteKit
import SwiftUI

enum Parchment {
    static let light = NSColor(srgbRed: 0.98, green: 0.92, blue: 0.80, alpha: 1)
    static let shade = NSColor(srgbRed: 0.88, green: 0.77, blue: 0.59, alpha: 1)
    static let ink = NSColor(srgbRed: 0.21, green: 0.13, blue: 0.08, alpha: 1)
    static let muted = NSColor(srgbRed: 0.36, green: 0.25, blue: 0.16, alpha: 1)
    static let edge = NSColor(srgbRed: 0.49, green: 0.32, blue: 0.17, alpha: 1)
    static let accent = NSColor(srgbRed: 0.43, green: 0.19, blue: 0.11, alpha: 1)

    static let texture: SKTexture? = {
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
        plate.strokeColor = edge
        plate.lineWidth = 0.9
    }

    static func corners(in bounds: CGRect) -> CGPath {
        let rect = bounds.insetBy(dx: 5, dy: 5)
        let path = CGMutablePath()
        for (x, dx) in [(rect.minX, CGFloat(1)), (rect.maxX, -1)] {
            for (y, dy) in [(rect.minY, CGFloat(1)), (rect.maxY, -1)] {
                path.addLines(between: [CGPoint(x: x, y: y + 8 * dy), CGPoint(x: x, y: y),
                                        CGPoint(x: x + 8 * dx, y: y)])
            }
        }
        return path
    }
}

extension View {
    func parchmentPanel() -> some View {
        background {
            RoundedRectangle(cornerRadius: 9)
                .fill(LinearGradient(colors: [Color(nsColor: Parchment.light), Color(nsColor: Parchment.shade)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(Color(nsColor: Parchment.edge), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .overlay {
            GeometryReader { proxy in
                Path(Parchment.corners(in: CGRect(origin: .zero, size: proxy.size)))
                    .stroke(Color(nsColor: Parchment.edge).opacity(0.75), lineWidth: 0.7)
            }
            .allowsHitTesting(false)
        }
    }
}

struct AtlasProgress: View {
    let completed: Int
    let total: Int

    var body: some View {
        GeometryReader { geometry in
            let fraction = min(1, max(0, CGFloat(completed) / CGFloat(max(1, total))))
            Capsule().fill(Color(nsColor: Parchment.edge).opacity(0.2))
                .overlay(alignment: .leading) {
                    Capsule().fill(Color(nsColor: Parchment.accent))
                        .frame(width: geometry.size.width * fraction)
                }
        }
        .frame(height: 4)
        .accessibilityLabel("İlerleme")
        .accessibilityValue("\(completed) / \(total) gün")
    }
}

struct ParchmentButtonStyle: ButtonStyle {
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled

    init(prominent: Bool = false) { self.prominent = prominent }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(Color(nsColor: prominent ? Parchment.light : Parchment.ink))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .frame(minHeight: 26)
            .background {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color(nsColor: prominent ? Parchment.accent : Parchment.light)
                        .opacity(configuration.isPressed ? 0.75 : 1))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Color(nsColor: Parchment.edge).opacity(0.55), lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.55)
    }
}
