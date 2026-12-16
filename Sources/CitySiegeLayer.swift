import AppKit
import SpriteKit

/// Kuşatılan şehirler: şehir sınırı nabız gibi kızarır, merkezde kuşatma çemberi
/// (dişli hendek hattı, yavaşça döner), ilerleme yayı ve küçük bir yüzde plakası.
final class CitySiegeLayer: SKNode {
    struct Site: Equatable {
        let city: String
        let point: CGPoint
        let outline: CGPath?
        let attacker: NSColor
        let progress: Int

        static func == (lhs: Site, rhs: Site) -> Bool {
            lhs.city == rhs.city && lhs.point == rhs.point && lhs.progress == rhs.progress
                && lhs.attacker == rhs.attacker && (lhs.outline == nil) == (rhs.outline == nil)
        }
    }

    private struct Drawn {
        let site: Site
        let emblem: SKNode
        let border: SKShapeNode?
    }

    private var drawn: [String: Drawn] = [:]
    private var scale: CGFloat = 1
    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func update(_ sites: [Site]) {
        let wanted = Dictionary(sites.map { ($0.city, $0) }, uniquingKeysWith: { first, _ in first })
        // Yeniden çizilen şehirde çubuk eski yüzdeden yenisine akarak dolar.
        var previous: [String: Int] = [:]
        for (city, item) in drawn where wanted[city] != item.site {
            previous[city] = item.site.progress
            item.emblem.removeFromParent()
            item.border?.removeFromParent()
            drawn.removeValue(forKey: city)
        }
        for site in sites where drawn[site.city] == nil {
            var border: SKShapeNode?
            if let outline = site.outline {
                let line = SKShapeNode(path: outline)
                line.name = "siege.border"
                line.strokeColor = MapArtwork.combat
                line.fillColor = MapArtwork.combat.withAlphaComponent(0.10)
                line.lineWidth = 1.8 * scale
                line.lineJoin = .round
                if !Self.reduceMotion {
                    line.run(.repeatForever(.sequence([.fadeAlpha(to: 0.35, duration: 0.8), .fadeAlpha(to: 1, duration: 0.8)])))
                }
                addChild(line)
                border = line
            }
            let emblem = Self.emblem(for: site, from: previous[site.city])
            emblem.position = site.point
            emblem.setScale(scale)
            emblem.zPosition = 1
            addChild(emblem)
            drawn[site.city] = Drawn(site: site, emblem: emblem, border: border)
        }
    }

    func resize(to scale: CGFloat) {
        guard self.scale != scale else { return }
        self.scale = scale
        for item in drawn.values {
            item.emblem.setScale(scale)
            let width = 1.8 * MapProjection.strokeScale(scale)
            if item.border?.lineWidth != width { item.border?.lineWidth = width }
        }
    }

    private static func emblem(for site: Site, from previous: Int?) -> SKNode {
        let node = SKNode()
        node.name = "siege.emblem"
        let radius: CGFloat = 15

        let halo = SKShapeNode(circleOfRadius: radius + 3)
        halo.fillColor = MapArtwork.ink.withAlphaComponent(0.55)
        halo.strokeColor = .clear
        node.addChild(halo)

        // Hendek ve palanka hattı: saldıranın renginde, dışa bakan dişlerle çevrili çember.
        let works = CGMutablePath()
        works.addEllipse(in: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
        for index in 0..<16 {
            let angle = CGFloat(index) / 16 * 2 * .pi
            works.move(to: CGPoint(x: cos(angle) * radius, y: sin(angle) * radius))
            works.addLine(to: CGPoint(x: cos(angle + 0.1) * (radius + 4.2), y: sin(angle + 0.1) * (radius + 4.2)))
        }
        let ring = SKShapeNode(path: works)
        ring.strokeColor = site.attacker
        ring.lineWidth = 2
        ring.lineCap = .round
        let rim = SKShapeNode(path: works)
        rim.strokeColor = MapArtwork.ink.withAlphaComponent(0.9)
        rim.lineWidth = 3.6
        rim.lineCap = .round
        let turning = SKNode()
        turning.addChild(rim)
        turning.addChild(ring)
        node.addChild(turning)
        if !reduceMotion {
            turning.run(.repeatForever(.rotate(byAngle: -2 * .pi, duration: 40)))
        }

        // İlerleme yayı: tepeden saat yönünde dolar.
        let fraction = CGFloat(max(0, min(100, site.progress))) / 100
        let track = SKShapeNode(circleOfRadius: radius - 4)
        track.strokeColor = MapArtwork.ivory.withAlphaComponent(0.18)
        track.fillColor = MapArtwork.panelFill
        track.lineWidth = 3
        node.addChild(track)
        if fraction > 0 {
            let arc = CGMutablePath()
            arc.addArc(center: .zero, radius: radius - 4, startAngle: .pi / 2, endAngle: .pi / 2 - fraction * 2 * .pi, clockwise: true)
            let bar = SKShapeNode(path: arc)
            bar.strokeColor = MapArtwork.brass
            bar.lineWidth = 3
            bar.lineCap = .round
            node.addChild(bar)
        }

        // Ortada kale burcu simgesi.
        let tower = CGMutablePath()
        tower.addLines(between: [CGPoint(x: -5, y: -5), CGPoint(x: -5, y: 3), CGPoint(x: -3.3, y: 3), CGPoint(x: -3.3, y: 5),
                                 CGPoint(x: -1.2, y: 5), CGPoint(x: -1.2, y: 3), CGPoint(x: 1.2, y: 3), CGPoint(x: 1.2, y: 5),
                                 CGPoint(x: 3.3, y: 5), CGPoint(x: 3.3, y: 3), CGPoint(x: 5, y: 3), CGPoint(x: 5, y: -5)])
        tower.closeSubpath()
        let keep = SKShapeNode(path: tower)
        keep.fillColor = MapArtwork.ivory
        keep.strokeColor = MapArtwork.ink
        keep.lineWidth = 0.8
        node.addChild(keep)
        let gate = SKShapeNode(rect: CGRect(x: -1.4, y: -5, width: 2.8, height: 3.6), cornerRadius: 1.2)
        gate.fillColor = MapArtwork.ink
        gate.strokeColor = .clear
        node.addChild(gate)

        // Top dumanı: ara ara çemberin kenarında küçük bir duman kabarır.
        if !reduceMotion {
            let puff = SKShapeNode(circleOfRadius: 3)
            puff.fillColor = MapArtwork.ivory.withAlphaComponent(0.8)
            puff.strokeColor = .clear
            puff.alpha = 0
            node.addChild(puff)
            let spots = [CGPoint(x: radius + 2, y: 6), CGPoint(x: -radius - 1, y: -4), CGPoint(x: 5, y: -radius - 2)]
            let shots = spots.map { spot in
                SKAction.sequence([
                    .run { puff.position = spot; puff.setScale(0.4) },
                    .group([.fadeAlpha(to: 0.85, duration: 0.08), .scale(to: 1, duration: 0.08)]),
                    .group([.fadeOut(withDuration: 0.9), .scale(to: 2.2, duration: 0.9), .moveBy(x: 1.5, y: 4, duration: 0.9)]),
                    .wait(forDuration: 0.7)
                ])
            }
            puff.run(.repeatForever(.sequence(shots)))
        }

        // Yüzde plakası ve altında dolan ilerleme çubuğu.
        node.addChild(progressPlate(site: site, from: previous, below: radius))
        return node
    }
}

extension CitySiegeLayer {
    static let barWidth: CGFloat = 84

    /// "KUŞATMA" ve yüzde üstte; altında kızıldan altına dolan çubuk, çeyrek çentikleri ve geçen bir parıltı.
    static func progressPlate(site: Site, from previous: Int?, below radius: CGFloat) -> SKNode {
        let plate = SKNode()
        plate.name = "siege.progress"
        let target = max(0, min(100, site.progress))
        let start = max(0, min(target, previous ?? target))
        let width = barWidth + 14
        let frame = CGRect(x: -width / 2, y: -radius - 36, width: width, height: 29)

        let shadow = SKShapeNode(rect: frame.offsetBy(dx: 0.8, dy: -1.2), cornerRadius: 4)
        shadow.fillColor = NSColor.black.withAlphaComponent(0.35)
        shadow.strokeColor = .clear
        plate.addChild(shadow)
        let back = SKShapeNode(rect: frame, cornerRadius: 4)
        back.fillColor = MapArtwork.panelFill
        back.strokeColor = MapArtwork.combat.withAlphaComponent(0.85)
        back.lineWidth = 0.8
        plate.addChild(back)

        let title = MapArtwork.text("KUŞATMA", size: 8.5, color: MapArtwork.ivory.withAlphaComponent(0.85), tracking: 0.16)
        title.horizontalAlignmentMode = .left
        title.position = CGPoint(x: frame.minX + 7, y: frame.maxY - 9)
        title.zPosition = 2
        plate.addChild(title)
        let percent = MapArtwork.text("%\(start)", size: 10.5, color: MapArtwork.brass)
        percent.name = "siege.percent"
        percent.horizontalAlignmentMode = .right
        percent.position = CGPoint(x: frame.maxX - 7, y: frame.maxY - 9)
        percent.zPosition = 2
        plate.addChild(percent)

        // Çubuk: oluk, dolgu (kırpılmış, yuvarlak uçlu), çentikler ve parıltı.
        let bar = CGRect(x: -barWidth / 2, y: frame.minY + 5, width: barWidth, height: 6)
        let groove = SKShapeNode(rect: bar.insetBy(dx: -1, dy: -1), cornerRadius: 4)
        groove.fillColor = MapArtwork.ink.withAlphaComponent(0.9)
        groove.strokeColor = MapArtwork.brass.withAlphaComponent(0.35)
        groove.lineWidth = 0.6
        groove.zPosition = 1
        plate.addChild(groove)

        let crop = SKCropNode()
        let mask = SKShapeNode(rect: bar, cornerRadius: 3)
        mask.fillColor = .white
        mask.strokeColor = .clear
        crop.maskNode = mask
        crop.zPosition = 2
        // Renk geçişi sabit durur, maske soldan açılır: düşük yüzdede kızıl, sona doğru altın.
        let reveal = SKCropNode()
        let fill = SKSpriteNode(color: .white, size: bar.size)
        fill.name = "siege.fill"
        fill.anchorPoint = CGPoint(x: 0, y: 0.5)
        fill.position = CGPoint(x: bar.minX, y: bar.midY)
        fill.xScale = max(0.0001, CGFloat(start) / 100)
        reveal.maskNode = fill
        let colors = SKSpriteNode(texture: fillTexture, size: bar.size)
        colors.position = CGPoint(x: bar.midX, y: bar.midY)
        reveal.addChild(colors)
        crop.addChild(reveal)
        if !reduceMotion {
            let shine = SKSpriteNode(texture: shineTexture, size: CGSize(width: 18, height: bar.height))
            shine.position = CGPoint(x: bar.minX - 20, y: bar.midY)
            shine.blendMode = .add
            shine.alpha = 0.9
            crop.addChild(shine)
            shine.run(.repeatForever(.sequence([
                .moveTo(x: bar.minX - 20, duration: 0),
                .moveTo(x: bar.minX + bar.width * CGFloat(target) / 100, duration: 1.1),
                .wait(forDuration: 1.4)
            ])))
        }
        plate.addChild(crop)
        for quarter in [0.25, 0.5, 0.75] {
            let tick = SKShapeNode(rect: CGRect(x: bar.minX + bar.width * quarter - 0.4, y: bar.minY, width: 0.8, height: bar.height))
            tick.fillColor = MapArtwork.ink.withAlphaComponent(0.55)
            tick.strokeColor = .clear
            tick.zPosition = 3
            plate.addChild(tick)
        }

        // Akarak dolma: eski yüzdeden yenisine, sayı da birlikte sayar.
        if target > start, !reduceMotion {
            let duration = 0.9
            let grow = SKAction.scaleX(to: CGFloat(target) / 100, duration: duration)
            grow.timingMode = .easeOut
            fill.run(grow)
            percent.run(.customAction(withDuration: duration) { node, elapsed in
                let p = min(1, elapsed / CGFloat(duration))
                let eased = 1 - pow(1 - p, 3)
                let value = start + Int((CGFloat(target - start) * eased).rounded())
                (node as? SKLabelNode)?.attributedText = MapArtwork.text("%\(value)", size: 10.5, color: MapArtwork.brass).attributedText
            })
        } else {
            fill.xScale = max(0.0001, CGFloat(target) / 100)
            percent.attributedText = MapArtwork.text("%\(target)", size: 10.5, color: MapArtwork.brass).attributedText
        }
        return plate
    }

    /// Kızıl → turuncu → altın yatay geçiş; üstte ince ışık.
    private static let fillTexture: SKTexture = {
        let size = CGSize(width: 128, height: 8)
        let image = NSImage(size: size, flipped: false) { rect in
            let gradient = NSGradient(colors: [
                NSColor(srgbRed: 0.62, green: 0.14, blue: 0.08, alpha: 1),
                NSColor(srgbRed: 0.90, green: 0.42, blue: 0.16, alpha: 1),
                NSColor(srgbRed: 1.00, green: 0.80, blue: 0.38, alpha: 1)
            ])
            gradient?.draw(in: rect, angle: 0)
            NSColor.white.withAlphaComponent(0.28).setFill()
            NSRect(x: 0, y: rect.height * 0.55, width: rect.width, height: rect.height * 0.2).fill()
            return true
        }
        return SKTexture(image: image)
    }()

    private static let shineTexture: SKTexture = {
        let size = CGSize(width: 32, height: 8)
        let image = NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: [.clear, NSColor.white.withAlphaComponent(0.75), .clear])?.draw(in: rect, angle: 0)
            return true
        }
        return SKTexture(image: image)
    }()
}

/// Ele geçirilmiş (henüz bölgesi düşmemiş) şehir: eski sahibin rengi üstünde, ele geçirenin renginde çapraz tarama.
enum OccupationHatch {
    static func node(outline: CGPath, bounds: CGRect, color: NSColor) -> SKNode {
        let group = SKNode()
        group.name = "city.occupied"
        let tint = SKShapeNode(path: outline)
        tint.fillColor = color.withAlphaComponent(0.28)
        tint.strokeColor = .clear
        group.addChild(tint)

        let spacing = max(0.18, min(bounds.width, bounds.height) / 9)
        let stripes = CGMutablePath()
        let span = bounds.width + bounds.height
        var offset = -bounds.height
        while offset < bounds.width + spacing {
            stripes.move(to: CGPoint(x: bounds.minX + offset, y: bounds.minY))
            stripes.addLine(to: CGPoint(x: bounds.minX + offset + span, y: bounds.minY + span))
            offset += spacing
        }
        let inside = stripes.lineIntersection(outline)
        let hatch = SKShapeNode(path: inside)
        hatch.strokeColor = color.withAlphaComponent(0.92)
        hatch.lineWidth = spacing * 0.38
        hatch.lineCap = .butt
        group.addChild(hatch)

        let edge = SKShapeNode(path: outline)
        edge.fillColor = .clear
        edge.strokeColor = color
        edge.lineWidth = spacing * 0.3
        edge.lineJoin = .round
        group.addChild(edge)
        return group
    }
}
