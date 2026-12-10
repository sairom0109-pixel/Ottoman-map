import AppKit
import CoreText
import SpriteKit

enum MilitaryFlags {
    private struct Key: Hashable {
        let era: MapScenario
        let owner: String
    }

    // SpriteKit markers and their textures are created on the scene's main thread.
    private static var cache: [Key: SKTexture] = [:]
    private static let modernCodes: [String: String] = {
        guard let url = Bundle.module.url(forResource: "military_flag_codes", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }()
    private static let historicalCodes: [String: String] = [
        "britain":"GB", "france":"FR", "denmark":"DK", "netherlands":"NL", "belgium":"BE",
        "swiss":"CH", "romania":"RO", "chile":"CL", "peru":"PE", "bolivia":"BO",
        "colombia":"CO", "paraguay":"PY", "uruguay":"UY", "argentina":"AR"
    ]

    static func texture(owner: String, era: MapScenario) -> SKTexture? {
        let key = Key(era: era, owner: owner)
        if let existing = cache[key] { return existing }
        guard let image = image(owner: owner, era: era) else { return nil }
        let texture = SKTexture(cgImage: image)
        texture.filteringMode = .linear
        cache[key] = texture
        return texture
    }

    static func image(owner: String, era: MapScenario) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: 96, height: 60)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let flag = Flag(context: context, rect: bounds)
        let code = era == .historical ? historicalCodes[owner] : modernCodes[owner]
        if era == .historical ? flag.drawHistorical(owner) : flag.drawModernSpecial(owner) {
            return context.makeImage()
        }
        if let code, flag.drawEmoji(code) { return cropEmoji(context) }
        flag.fallback(owner)
        return context.makeImage()
    }

    private static func cropEmoji(_ context: CGContext) -> CGImage? {
        guard let image = context.makeImage(), let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else {
            return context.makeImage()
        }
        var minX = context.width
        var minY = context.height
        var maxX = -1
        var maxY = -1
        for y in 0..<context.height {
            for x in 0..<context.width where bytes[y * context.bytesPerRow + x * 4 + 3] > 24 {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
        guard minX <= maxX, minY <= maxY else { return image }
        return image.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) ?? image
    }

    private struct Flag {
        let context: CGContext
        let rect: CGRect
        private let red: UInt32 = 0xb92632
        private let white: UInt32 = 0xfaf5e5
        private let blue: UInt32 = 0x243d77
        private let green: UInt32 = 0x20744a
        private let gold: UInt32 = 0xf3c64b

        func color(_ rgb: UInt32) -> CGColor {
            CGColor(red: CGFloat((rgb >> 16) & 255) / 255,
                    green: CGFloat((rgb >> 8) & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }

        func fill(_ rgb: UInt32, _ x: CGFloat = 0, _ y: CGFloat = 0, _ w: CGFloat = 1, _ h: CGFloat = 1) {
            context.setFillColor(color(rgb))
            context.fill(CGRect(x: x * rect.width, y: y * rect.height, width: w * rect.width, height: h * rect.height))
        }

        func disc(_ rgb: UInt32, x: CGFloat, y: CGFloat, radius: CGFloat) {
            let r = radius * rect.height
            context.setFillColor(color(rgb))
            context.fillEllipse(in: CGRect(x: x * rect.width - r, y: y * rect.height - r, width: 2*r, height: 2*r))
        }

        func bands(_ colors: [UInt32], vertical: Bool = false) {
            let step = 1 / CGFloat(colors.count)
            for (i, rgb) in colors.enumerated() {
                let position = CGFloat(i) * step
                if vertical {
                    fill(rgb, position, 0, step, 1)
                } else {
                    fill(rgb, 0, 1 - position - step, 1, step)
                }
            }
        }

        func star(_ rgb: UInt32, x: CGFloat, y: CGFloat, radius: CGFloat, points: Int = 5) {
            let center = CGPoint(x: x * rect.width, y: y * rect.height)
            let path = CGMutablePath()
            for i in 0..<(points * 2) {
                let angle = .pi / 2 + CGFloat(i) * .pi / CGFloat(points)
                let r = radius * rect.height * (i.isMultiple(of: 2) ? 1 : 0.42)
                let point = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            context.setFillColor(color(rgb))
            context.addPath(path)
            context.fillPath()
        }

        func crescent(background: UInt32, x: CGFloat, y: CGFloat, radius: CGFloat) {
            disc(white, x: x, y: y, radius: radius)
            disc(background, x: x + radius * 0.25, y: y, radius: radius * 0.76)
        }

        func letters(_ text: String, rgb: UInt32, size: CGFloat, y: CGFloat = 0.5) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: .heavy), .foregroundColor: NSColor(cgColor: color(rgb)) ?? .black
            ]))
            let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            context.textPosition = CGPoint(x: rect.midX - ink.midX, y: rect.height * y - ink.midY)
            CTLineDraw(line, context)
        }

        func drawModernSpecial(_ owner: String) -> Bool {
            switch owner {
            case "CYN":
                fill(white)
                fill(red, 0, 0.10, 1, 0.075)
                fill(red, 0, 0.825, 1, 0.075)
                disc(red, x: 0.45, y: 0.5, radius: 0.26)
                disc(white, x: 0.50, y: 0.5, radius: 0.21)
                star(red, x: 0.59, y: 0.5, radius: 0.12)
            case "SOL":
                bands([green, white, red])
                letters("لا إله إلا الله", rgb: white, size: 10, y: 0.83)
                star(0x1a1718, x: 0.5, y: 0.5, radius: 0.10)
            default: return false
            }
            return true
        }

        func drawHistorical(_ owner: String) -> Bool {
            switch owner {
            case "ottoman":
                fill(red)
                crescent(background: red, x: 0.42, y: 0.5, radius: 0.32)
                star(white, x: 0.60, y: 0.5, radius: 0.14)
            case "russia": bands([0x231f20, gold, white])
            case "germany": bands([0x222224, white, red])
            case "austria-hungary":
                bands([red, white, red])
                fill(green, 0.5, 0, 0.5, 1.0/3)
                fill(red, 0.22, 0.39, 0.12, 0.20)
                fill(white, 0.22, 0.47, 0.12, 0.05)
                fill(red, 0.65, 0.39, 0.12, 0.20)
                fill(white, 0.65, 0.49, 0.06, 0.038)
                fill(green, 0.71, 0.39, 0.06, 0.07)
            case "italy", "mexico":
                bands([green, white, red], vertical: true)
                if owner == "italy" {
                    fill(blue, 0.41, 0.32, 0.18, 0.36)
                    fill(red, 0.425, 0.34, 0.15, 0.32)
                    fill(white, 0.425, 0.47, 0.15, 0.07)
                    fill(white, 0.48, 0.34, 0.04, 0.32)
                } else { star(0x805126, x: 0.5, y: 0.52, radius: 0.19) }
            case "greece":
                fill(blue)
                fill(white, 0, 0.42, 1, 0.16)
                fill(white, 0.45, 0, 0.1, 1)
            case "serbia", "montenegro":
                bands([red, blue, white])
                if owner == "montenegro" { letters("НI", rgb: gold, size: 17) }
            case "sweden-norway":
                fill(0x23609a)
                fill(gold, 0, 0.42, 1, 0.16)
                fill(gold, 0.31, 0, 0.09, 1)
                fill(red, 0, 0.58, 0.31, 0.42)
                fill(blue, 0.13, 0.58, 0.05, 0.42)
                fill(gold, 0, 0.77, 0.31, 0.07)
            case "portugal":
                bands([blue, white], vertical: true)
                fill(white, 0.5, 0, 0.5, 1)
                fill(blue, 0, 0, 0.5, 1)
                disc(red, x: 0.5, y: 0.48, radius: 0.21)
                disc(white, x: 0.5, y: 0.48, radius: 0.13)
                fill(gold, 0.43, 0.70, 0.14, 0.08)
            case "spain":
                bands([red, gold, gold, red])
                fill(red, 0.22, 0.38, 0.11, 0.22)
                fill(white, 0.25, 0.42, 0.05, 0.12)
            case "tunisia":
                fill(red)
                disc(white, x: 0.5, y: 0.5, radius: 0.3)
                disc(red, x: 0.48, y: 0.5, radius: 0.20)
                disc(white, x: 0.52, y: 0.5, radius: 0.15)
                star(red, x: 0.55, y: 0.5, radius: 0.11)
            case "morocco": fill(red)
            case "iran":
                bands([green, white, red])
                disc(gold, x: 0.52, y: 0.55, radius: 0.13)
                let lion: UInt32 = 0x8b622a
                disc(lion, x: 0.48, y: 0.46, radius: 0.083)
                disc(lion, x: 0.55, y: 0.50, radius: 0.057)
                fill(lion, 0.46, 0.37, 0.025, 0.09)
                fill(lion, 0.522, 0.37, 0.025, 0.09)
                fill(lion, 0.39, 0.47, 0.06, 0.026)
                fill(lion, 0.39, 0.48, 0.025, 0.08)
            case "afghanistan": fill(0x222221)
            case "qing":
                let triangle = CGMutablePath()
                triangle.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 60), CGPoint(x: 96, y: 30)])
                triangle.closeSubpath()
                context.setFillColor(color(gold))
                context.addPath(triangle)
                context.fillPath()
                dragon(blue)
                disc(red, x: 0.22, y: 0.64, radius: 0.05)
            case "joseon":
                fill(blue)
                dragon(gold)
            case "ryukyu":
                fill(white)
                context.saveGState()
                context.translateBy(x: rect.midX, y: rect.midY)
                context.setFillColor(color(red))
                for _ in 0..<3 {
                    let lobe = CGMutablePath()
                    lobe.move(to: CGPoint(x: -4, y: 4))
                    lobe.addQuadCurve(to: CGPoint(x: 0, y: 17), control: CGPoint(x: -13, y: 14))
                    lobe.addQuadCurve(to: CGPoint(x: 10, y: -12), control: CGPoint(x: 19, y: 14))
                    lobe.addQuadCurve(to: CGPoint(x: -4, y: 4), control: CGPoint(x: 8, y: 6))
                    lobe.closeSubpath()
                    context.addPath(lobe)
                    context.fillPath()
                    context.rotate(by: 2 * .pi / 3)
                }
                context.restoreGState()
            case "japan":
                fill(white)
                disc(red, x: 0.48, y: 0.50, radius: 0.3)
            case "siam":
                fill(red)
                disc(white, x: 0.45, y: 0.52, radius: 0.18)
                disc(white, x: 0.59, y: 0.52, radius: 0.105)
                fill(white, 0.62, 0.35, 0.040, 0.17)
                fill(white, 0.38, 0.30, 0.045, 0.16)
                fill(white, 0.49, 0.30, 0.045, 0.16)
            case "usa":
                bands((0..<13).map { $0.isMultiple(of: 2) ? red : white })
                fill(blue, 0, 6.0/13, 0.41, 7.0/13)
                // The January 1877 scenario precedes the July addition of Colorado's star.
                for (row, columns) in [6, 6, 7, 6, 6, 6].enumerated() {
                    for column in 0..<columns {
                        star(white, x: 0.03 + CGFloat(column) * 0.056 + (columns == 7 ? 0 : 0.028),
                             y: 0.51 + CGFloat(row) * 0.084, radius: 0.021)
                    }
                }
            case "brazil":
                fill(green)
                let diamond = CGMutablePath()
                diamond.addLines(between: [CGPoint(x: 8, y: 30), CGPoint(x: 48, y: 54),
                                            CGPoint(x: 88, y: 30), CGPoint(x: 48, y: 6)])
                diamond.closeSubpath()
                context.setFillColor(color(gold))
                context.addPath(diamond)
                context.fillPath()
                disc(green, x: 0.5, y: 0.5, radius: 0.22)
                star(white, x: 0.5, y: 0.53, radius: 0.11)
            case "ecuador", "venezuela":
                bands([gold, gold, blue, red])
                if owner == "ecuador" { disc(0x79593a, x: 0.5, y: 0.49, radius: 0.12) }
                else { for x in 0..<7 { star(white, x: 0.32 + CGFloat(x) * 0.06, y: 0.38, radius: 0.039) } }
            case "hawaii":
                bands([white, red, blue, white, red, blue, white, red])
                context.saveGState()
                context.translateBy(x: 0, y: rect.height / 2)
                context.scaleBy(x: 0.50, y: 0.50)
                _ = drawEmoji("GB")
                context.restoreGState()
            default: return false
            }
            return true
        }

        func dragon(_ rgb: UInt32) {
            context.setStrokeColor(color(rgb))
            context.setLineWidth(4.5)
            context.setLineCap(.round)
            context.move(to: CGPoint(x: 68, y: 29))
            context.addQuadCurve(to: CGPoint(x: 53, y: 24), control: CGPoint(x: 63, y: 12))
            context.addQuadCurve(to: CGPoint(x: 44, y: 33), control: CGPoint(x: 47, y: 39))
            context.addQuadCurve(to: CGPoint(x: 31, y: 33), control: CGPoint(x: 38, y: 21))
            context.strokePath()
            disc(rgb, x: 0.31, y: 0.59, radius: 0.06)
        }

        func drawEmoji(_ code: String) -> Bool {
            guard let font = NSFont(name: "AppleColorEmoji", size: 60),
                  code.unicodeScalars.count == 2 else { return false }
            let scalars = code.uppercased().unicodeScalars.compactMap { scalar -> UnicodeScalar? in
                guard (65...90).contains(scalar.value) else { return nil }
                return UnicodeScalar(0x1F1E6 + scalar.value - 65)
            }
            guard scalars.count == 2 else { return false }
            let emoji = String(String.UnicodeScalarView(scalars))
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: emoji, attributes: [.font:font]))
            guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], runs.count == 1,
                  CTRunGetGlyphCount(runs[0]) == 1 else { return false }
            let image = CTLineGetImageBounds(line, context)
            guard !image.isEmpty else { return false }
            let factor = min(rect.width / image.width, rect.height / image.height)
            context.saveGState()
            context.translateBy(x: rect.midX, y: rect.midY)
            context.scaleBy(x: factor, y: factor)
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: -image.midX, y: -image.midY)
            CTLineDraw(line, context)
            context.restoreGState()
            return true
        }

        func fallback(_ owner: String) {
            fill(0x353d47)
            fill(gold, 0, 0, 1, 0.07)
            let monogram = owner.hasPrefix("region-") ? "◇" : owner.prefix(2).uppercased()
            letters(monogram, rgb: white, size: 24)
        }
    }
}
