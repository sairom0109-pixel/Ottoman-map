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
        for (city, item) in drawn where wanted[city] != item.site {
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
            let emblem = Self.emblem(for: site)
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
            item.border?.lineWidth = 1.8 * scale
        }
    }

    private static func emblem(for site: Site) -> SKNode {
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

        // Yüzde plakası.
        let text = MapArtwork.text("KUŞATMA %\(site.progress)", size: 9.5, color: MapArtwork.ivory, tracking: 0.1)
        let width = ceil(text.frame.width) + 14
        let plateRect = CGRect(x: -width / 2, y: -radius - 21, width: width, height: 15)
        let plate = SKShapeNode(rect: plateRect, cornerRadius: 3)
        plate.fillColor = MapArtwork.panelFill
        plate.strokeColor = MapArtwork.combat.withAlphaComponent(0.8)
        plate.lineWidth = 0.8
        text.position = CGPoint(x: 0, y: plateRect.midY)
        text.zPosition = 1
        node.addChild(plate)
        node.addChild(text)
        return node
    }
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
