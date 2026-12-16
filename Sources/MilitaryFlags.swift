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
    /// 1877 senaryosunda bayrağı elle çizilen güçler (emoji kullanılmaz; Windows'ta da aynı görünür).
    static let historicalOwners: Set<String> = [
        "ottoman", "russia", "austria-hungary", "germany", "britain", "france", "italy", "sweden-norway",
        "denmark", "netherlands", "belgium", "swiss", "spain", "portugal", "greece", "romania", "serbia",
        "montenegro", "tunisia", "morocco", "iran", "afghanistan", "qing", "japan", "joseon", "siam", "usa",
        "mexico", "brazil", "argentina", "chile", "peru", "bolivia", "colombia", "ecuador", "venezuela",
        "paraguay", "uruguay", "hawaii", "ryukyu", "jabal-shammar", "abu-dhabi", "aden", "bornu", "dahomey",
        "ethiopia", "yettishar", "kuwait", "bahrain"
    ]

    // Testler kartları ana iş parçacığı dışında da kurabilir; önbellek kilitle korunur.
    private static let cacheLock = NSLock()

    static func texture(owner: String, era: MapScenario) -> SKTexture? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        let key = Key(era: era, owner: owner)
        if let existing = cache[key] { return existing }
        guard let image = image(owner: owner, era: era) else { return nil }
        let texture = SKTexture(cgImage: image)
        texture.filteringMode = .linear
        cache[key] = texture
        return texture
    }

    /// Bayrak görüntüsü bir kez çizilir: arayüz her güncellemede (her emirde) yeniden çizmesin.
    private static var images: [Key: CGImage] = [:]
    private static let imageLock = NSLock()

    static func image(owner: String, era: MapScenario) -> CGImage? {
        let key = Key(era: era, owner: owner)
        imageLock.lock()
        if let cached = images[key] { imageLock.unlock(); return cached }
        imageLock.unlock()
        guard let made = render(owner: owner, era: era) else { return nil }
        imageLock.lock()
        images[key] = made
        imageLock.unlock()
        return made
    }

    private static func render(owner: String, era: MapScenario) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: 96, height: 60)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let flag = Flag(context: context, rect: bounds)
        if era == .historical {
            if !flag.drawHistorical(owner) { flag.fallback(owner) }
            flag.cloth()
            return context.makeImage()
        }
        if flag.drawModernSpecial(owner) { return context.makeImage() }
        if let code = modernCodes[owner], flag.drawEmoji(code) { return cropEmoji(context) }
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

        /// İskandinav ya da düz haç: `x` haçın dikey kolunun merkezi (0–1).
        func cross(_ rgb: UInt32, x: CGFloat = 0.5, thickness: CGFloat = 0.2) {
            let w = thickness * rect.height / rect.width
            fill(rgb, x - w / 2, 0, w, 1)
            fill(rgb, 0, 0.5 - thickness / 2, 1, thickness)
        }

        /// Britanya bayrağı (Union Jack), verilen dikdörtgenin içine.
        func unionJack(in area: CGRect) {
            context.saveGState()
            context.clip(to: area)
            context.setFillColor(color(0x1f2f6b))
            context.fill(area)
            let a = CGPoint(x: area.minX, y: area.minY), b = CGPoint(x: area.maxX, y: area.maxY)
            let c = CGPoint(x: area.minX, y: area.maxY), d = CGPoint(x: area.maxX, y: area.minY)
            let unit = area.height / 30
            context.setLineCap(.butt)
            for (from, to) in [(a, b), (c, d)] {
                context.setStrokeColor(color(white)); context.setLineWidth(6 * unit)
                context.move(to: from); context.addLine(to: to); context.strokePath()
                context.setStrokeColor(color(red)); context.setLineWidth(2 * unit)
                context.move(to: from); context.addLine(to: to); context.strokePath()
            }
            context.setFillColor(color(white))
            context.fill(CGRect(x: area.midX - 5 * unit, y: area.minY, width: 10 * unit, height: area.height))
            context.fill(CGRect(x: area.minX, y: area.midY - 5 * unit, width: area.width, height: 10 * unit))
            context.setFillColor(color(red))
            context.fill(CGRect(x: area.midX - 3 * unit, y: area.minY, width: 6 * unit, height: area.height))
            context.fill(CGRect(x: area.minX, y: area.midY - 3 * unit, width: area.width, height: 6 * unit))
            context.restoreGState()
        }

        /// Işınlı güneş (Arjantin, Uruguay).
        func sun(_ rgb: UInt32, x: CGFloat, y: CGFloat, radius: CGFloat) {
            let center = CGPoint(x: x * rect.width, y: y * rect.height)
            let r = radius * rect.height
            let path = CGMutablePath()
            for i in 0..<32 {
                let angle = CGFloat(i) * .pi / 16
                let length = i.isMultiple(of: 2) ? r : r * 0.72
                let point = CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            context.setFillColor(color(rgb))
            context.addPath(path)
            context.fillPath()
            disc(rgb, x: x, y: y, radius: radius * 0.5)
        }

        /// Basit taçlı kalkan: ayrıntı küçük boyutta okunmaz, biçim yeterli.
        func shield(_ rgb: UInt32, x: CGFloat, y: CGFloat, height: CGFloat, crown: Bool = true, rim: UInt32? = nil) {
            let h = height * rect.height, w = h * 0.78
            let origin = CGPoint(x: x * rect.width - w / 2, y: y * rect.height - h / 2)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: origin.x, y: origin.y + h * 0.78))
            path.addLine(to: CGPoint(x: origin.x + w, y: origin.y + h * 0.78))
            path.addLine(to: CGPoint(x: origin.x + w, y: origin.y + h * 0.35))
            path.addQuadCurve(to: CGPoint(x: origin.x + w / 2, y: origin.y), control: CGPoint(x: origin.x + w, y: origin.y + h * 0.05))
            path.addQuadCurve(to: CGPoint(x: origin.x, y: origin.y + h * 0.35), control: CGPoint(x: origin.x, y: origin.y + h * 0.05))
            path.closeSubpath()
            context.setFillColor(color(rgb))
            context.addPath(path)
            context.fillPath()
            if let rim {
                context.setStrokeColor(color(rim)); context.setLineWidth(1.2)
                context.addPath(path); context.strokePath()
            }
            if crown {
                let top = origin.y + h * 0.82
                let c = CGMutablePath()
                c.addLines(between: [CGPoint(x: origin.x + w * 0.12, y: top), CGPoint(x: origin.x + w * 0.88, y: top),
                                     CGPoint(x: origin.x + w * 0.95, y: top + h * 0.2), CGPoint(x: origin.x + w * 0.7, y: top + h * 0.1),
                                     CGPoint(x: origin.x + w * 0.5, y: top + h * 0.24), CGPoint(x: origin.x + w * 0.3, y: top + h * 0.1),
                                     CGPoint(x: origin.x + w * 0.05, y: top + h * 0.2)])
                c.closeSubpath()
                context.setFillColor(color(gold))
                context.addPath(c)
                context.fillPath()
            }
        }

        /// Kumaş hissi: üstte hafif ışık, altta hafif gölge ve ince koyu kenar.
        func cloth() {
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
                CGColor(red: 1, green: 1, blue: 1, alpha: 0.13), CGColor(red: 1, green: 1, blue: 1, alpha: 0),
                CGColor(red: 0, green: 0, blue: 0, alpha: 0.16)
            ] as CFArray, locations: [0, 0.45, 1]) else { return }
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
            context.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
            context.setLineWidth(2)
            context.stroke(rect)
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
                // 1822–1978 kara bayrağı: mavi zemin, beyaz haç, ortada kraliyet tacı.
                fill(0x2a5aa8)
                cross(white, thickness: 0.18)
                shield(0x2a5aa8, x: 0.5, y: 0.47, height: 0.12, crown: true)
            case "serbia":
                bands([red, blue, white])
                shield(red, x: 0.36, y: 0.47, height: 0.46, rim: gold)
                fill(white, 0.345, 0.30, 0.03, 0.30)
                fill(white, 0.30, 0.43, 0.12, 0.05)
            case "montenegro":
                // Prenslik savaş bayrağı (krstaš barjak): kırmızı, beyaz kenar ve beyaz haç.
                fill(white)
                fill(red, 0.06, 0.1, 0.88, 0.8)
                fill(white, 0.455, 0.22, 0.09, 0.56)
                fill(white, 0.33, 0.52, 0.34, 0.12)
            case "britain":
                unionJack(in: rect)
            case "aden":
                // Aden 1877'de Britanya Hindistanı'na bağlı: Britanya kızıl sancağı.
                fill(red)
                unionJack(in: CGRect(x: 0, y: rect.midY, width: rect.width / 2, height: rect.height / 2))
            case "france": bands([blue, white, red], vertical: true)
            case "denmark":
                fill(0xc8102e)
                cross(white, x: 0.37, thickness: 0.14)
            case "netherlands": bands([0xae1c28, white, 0x21468b])
            case "belgium": bands([0x1d1d1b, 0xf4d03f, 0xd92b33], vertical: true)
            case "swiss":
                fill(0xd52b1e)
                fill(white, 0.43, 0.2, 0.14, 0.6)
                fill(white, 0.31, 0.43, 0.38, 0.14)
            case "romania": bands([0x1f3a8a, 0xf2c230, 0xc8102e], vertical: true)
            case "chile":
                fill(red)
                fill(white, 0, 0.5, 1, 0.5)
                fill(0x1c3f94, 0, 0.5, 1.0/3, 0.5)
                star(white, x: 1.0/6, y: 0.75, radius: 0.15)
            case "peru":
                bands([red, white, red], vertical: true)
                shield(0x3a6b40, x: 0.5, y: 0.48, height: 0.34, crown: false, rim: gold)
            case "bolivia": bands([0xd52b1e, 0xf9e300, 0x007934])
            case "colombia":
                // Kolombiya Birleşik Devletleri (1861–1886): sarı yarım, mavi, kırmızı; mavi oval içinde 9 yıldız.
                fill(red, 0, 0, 1, 0.25)
                fill(0x003893, 0, 0.25, 1, 0.25)
                fill(0xfcd116, 0, 0.5, 1, 0.5)
                for i in 0..<9 {
                    let angle = CGFloat(i) / 9 * 2 * .pi
                    star(white, x: 0.5 + cos(angle) * 0.1, y: 0.5 + sin(angle) * 0.16, radius: 0.035)
                }
            case "paraguay":
                bands([0xd52b1e, white, 0x0038a8])
                disc(0x3a6b40, x: 0.5, y: 0.5, radius: 0.12)
                star(gold, x: 0.5, y: 0.5, radius: 0.07)
            case "uruguay":
                bands((0..<9).map { $0.isMultiple(of: 2) ? white : 0x0038a8 })
                fill(white, 0, 4.0/9, 0.4, 5.0/9)
                sun(0xfcd116, x: 0.2, y: 0.72, radius: 0.2)
            case "argentina":
                bands([0x74acdf, white, 0x74acdf])
                sun(0xf6b40e, x: 0.5, y: 0.5, radius: 0.15)
            case "jabal-shammar":
                // Reşidî Emirliği: kırmızı zemin, beyaz kılıç (yeniden yorumlanmış).
                fill(0xa61c2a)
                fill(white, 0.18, 0.47, 0.6, 0.06)
                fill(white, 0.74, 0.39, 0.03, 0.22)
            case "abu-dhabi", "bahrain":
                // 1820 antlaşması bayrakları: kırmızı zemin, gönder tarafında beyaz şerit.
                fill(white)
                fill(0xc8102e, 0.24, 0, 0.76, 1)
            case "kuwait":
                // Osmanlı bağlılığı: kırmızı zemin, beyaz hilal ve yıldız.
                fill(red)
                crescent(background: red, x: 0.42, y: 0.5, radius: 0.26)
                star(white, x: 0.57, y: 0.5, radius: 0.11)
            case "bornu":
                // Bornu (El-Kanemî hanedanı): yeşil zemin, beyaz hilal (yeniden yorumlanmış).
                fill(0x1f6b3a)
                crescent(background: 0x1f6b3a, x: 0.47, y: 0.5, radius: 0.3)
            case "dahomey":
                // Dahomey kraliyet sancağı: beyaz zemin, kırmızı kenar ve kral simgesi (yeniden yorumlanmış).
                fill(0xf4ecd8)
                fill(0xb0262f, 0, 0, 1, 0.12)
                fill(0xb0262f, 0, 0.88, 1, 0.12)
                disc(0x2a6b3c, x: 0.5, y: 0.5, radius: 0.2)
                disc(gold, x: 0.5, y: 0.5, radius: 0.08)
            case "ethiopia":
                // IV. Yohannes dönemi: yeşil, sarı, kırmızı.
                bands([0x078930, 0xfcdd09, 0xda121a])
            case "yettishar":
                // Yakup Bey'in Kaşgar devleti: mavi zemin, beyaz hilal ve yıldız.
                fill(0x2a5aa8)
                crescent(background: 0x2a5aa8, x: 0.42, y: 0.5, radius: 0.3)
                star(white, x: 0.6, y: 0.5, radius: 0.13)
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
                shield(white, x: 0.5, y: 0.46, height: 0.46, rim: red)
                for (dx, dy) in [(0.0, 0.06), (-0.06, 0.0), (0.06, 0.0), (0.0, -0.06), (0.0, 0.0)] as [(CGFloat, CGFloat)] {
                    disc(blue, x: 0.5 + dx * 0.62, y: 0.44 + dy, radius: 0.035)
                }
            case "spain":
                bands([red, gold, gold, red])
                shield(red, x: 0.3, y: 0.48, height: 0.34, rim: 0x8a1a22)
                fill(gold, 0.285, 0.39, 0.03, 0.12)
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
                // Taegukgi 1882'de kabul edildi; 1877'de kral sancağı: sarı zemin, mavi ejderha, kırmızı kenar.
                fill(0xb0262f)
                fill(gold, 0.06, 0.1, 0.94, 0.8)
                dragon(blue)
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
                // İmparatorluk arması: yeşil kalkanda altın küre, üstünde taç.
                shield(green, x: 0.5, y: 0.47, height: 0.42, rim: gold)
                disc(gold, x: 0.5, y: 0.45, radius: 0.09)
                disc(green, x: 0.5, y: 0.45, radius: 0.055)
            case "ecuador":
                bands([gold, gold, blue, red])
                disc(0x79593a, x: 0.5, y: 0.49, radius: 0.12)
            case "venezuela":
                bands([gold, blue, red])
                for i in 0..<7 {
                    let angle = .pi * (0.2 + 0.6 * CGFloat(i) / 6)
                    star(white, x: 0.5 - cos(angle) * 0.17, y: 0.38 + sin(angle) * 0.15, radius: 0.04)
                }
            case "hawaii":
                bands([white, red, blue, white, red, blue, white, red])
                unionJack(in: CGRect(x: 0, y: rect.midY, width: rect.width / 2, height: rect.height / 2))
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
