import AppKit
import SpriteKit

final class MilitaryMarkers: SKNode {
    struct Target {
        let province: Int
        let army: Int?
        var stackedArmies: [Int] = []
    }

    private enum Status: Hashable {
        case marching, battle, siege

        var symbol: String {
            switch self {
            case .marching: "›"
            case .battle: "✦"
            case .siege: "◆"
            }
        }

        var color: NSColor {
            switch self {
            case .marching: NSColor(srgbRed: 0.69, green: 0.83, blue: 0.80, alpha: 1)
            case .battle: MapArtwork.combat
            case .siege: MapArtwork.brass
            }
        }
    }

    private struct ForeignSite: Hashable {
        let province: Int
        let owner: String
    }

    private enum BadgeID: Hashable {
        case army(Int), opponent(ForeignSite), battle(Int), siege(Int)
    }

    private struct BadgeKey: Hashable {
        let id: BadgeID
        let text: String
        let status: Status?
        let flag: ObjectIdentifier?
    }

    private struct Badge {
        let node: SKNode
        let scope: CGRect
        let selection: SKShapeNode
    }

    private struct Marker {
        let badge: Badge
        let target: Target?
    }

    private struct Stride {
        let node: SKNode
        let origin: CGPoint
        let destination: CGPoint
        let movement: ArmyMovement
    }

    private var markers: [Marker] = []
    private var badges: [BadgeKey: Badge] = [:]
    private var usedKeys: Set<BadgeKey> = []
    private var strides: [Stride] = []
    private var cityStrides: [(SKNode, [CGPoint], CityMarch)] = []
    private var phase = -1.0
    private struct LayoutContext: Equatable {
        let viewport: CGRect
        let scale: CGFloat
        let exclusions: [CGRect]
    }
    private var layoutContext: LayoutContext?
    private var needsLayout = true
    private(set) var visibleFrames: [CGRect] = []

    func rebuild(using engine: MilitaryEngine, player: String?, selected: Int?, dayProgress: Double) {
        if isHidden != (player == nil) { needsLayout = true }
        isHidden = player == nil
        guard let player else {
            removeAllChildren()
            markers.removeAll()
            badges.removeAll()
            strides.removeAll()
            visibleFrames.removeAll()
            return
        }
        let battles = engine.state.battles.values.filter {
            $0.winner == nil && ($0.attacker == player || $0.defender == player)
        }
        let opponents = Dictionary(uniqueKeysWithValues: battles.map {
            ($0.province, $0.attacker == player ? $0.defender : $0.attacker)
        })
        let ownArmies = engine.state.armies.values.filter { $0.owner == player }
        var sites: Set<ForeignSite> = []
        for army in engine.state.armies.values where engine.theater.era == .modern && opponents[army.province] == army.owner {
            sites.insert(ForeignSite(province: army.province, owner: army.owner))
        }
        let foreignSites = sites.sorted {
            if $0.province != $1.province { return $0.province < $1.province }
            return $0.owner < $1.owner
        }
        let sieges = engine.state.sieges.filter {
            $0.value.attacker == player || engine.state.owners[$0.key] == player
        }
        usedKeys.removeAll(keepingCapacity: true)
        markers.removeAll(keepingCapacity: true)
        strides.removeAll(keepingCapacity: true)
        cityStrides.removeAll(keepingCapacity: true)
        phase = -1
        needsLayout = true
        let map = engine.theater.territories
        for site in foreignSites {
            guard let area = map[site.province] else { continue }
            addBadge("?", id: .opponent(site), at: area.center, target: nil,
                     flag: MilitaryFlags.texture(owner: site.owner, era: engine.theater.era),
                     color: MapArtwork.muted, compact: true, offset: 66)
        }
        if engine.theater.era == .historical {
            let reports = Dictionary(grouping: engine.observations(for: player), by: \.province)
            for (province, sightings) in reports.sorted(by: { $0.key < $1.key }) {
                guard let area = map[province], let latest = sightings.map(\.day).max() else { continue }
                let confirmed = latest == engine.state.day
                addBadge(confirmed ? "◉" : "◷ \(latest). gün", id: .opponent(.init(province: province, owner: "")),
                         at: area.center, target: Target(province: province, army: nil),
                         color: confirmed ? MapArtwork.brass : MapArtwork.muted, compact: true, offset: 66)
            }
        }
        let playerFlag = MilitaryFlags.texture(owner: player, era: engine.theater.era)
        for (id, siege) in sieges.sorted(by: { $0.key < $1.key }) {
            if let area = map[id] {
                addBadge("KUŞATMA %\(Int(siege.progress))", id: .siege(id), at: area.center, target: Target(province: id, army: nil),
                         flag: siege.attacker == player ? playerFlag : nil,
                         status: .siege, color: MapArtwork.brass, offset: 36)
            }
        }
        for battle in battles.sorted(by: { $0.province < $1.province }) {
            if let area = map[battle.province] {
                addBadge("MUHAREBE", id: .battle(battle.province), at: area.center, target: Target(province: battle.province, army: nil),
                         status: .battle, color: MapArtwork.combat, offset: 36)
            }
        }
        let activeBattles = Set(battles.map(\.province))
        let groups = Dictionary(grouping: ownArmies, by: \.province)
        for (province, armies) in groups.sorted(by: { $0.key < $1.key }) {
            guard let area = map[province] else { continue }
            let ordered = armies.sorted { $0.id < $1.id }
            for army in ordered where army.movement != nil {
                guard let move = army.movement, let goal = map[move.destination] else { continue }
                let origin = engine.armyMapOrigin(army) ?? area.center
                let node = addBadge(armyText(army.strength, army.regiments.count), id: .army(army.id), at: origin,
                         target: Target(province: province, army: army.id),
                         flag: playerFlag, status: .marching, selected: selected == army.id,
                         color: MapArtwork.brass)
                strides.append(Stride(node: node, origin: origin, destination: goal.center, movement: move))
            }
            for army in ordered {
                guard let march = army.cityMarch else { continue }
                let route = engine.cityMarchPoints(army, march: march)
                guard let origin = route.first, route.count > 1 else { continue }
                let node = addBadge(armyText(army.strength, army.regiments.count), id: .army(army.id), at: origin,
                    target: Target(province: province, army: army.id), flag: playerFlag, status: .marching,
                    selected: selected == army.id, color: MapArtwork.brass)
                cityStrides.append((node, route, march))
            }
            let garrisons = Dictionary(grouping: ordered.filter { $0.movement == nil && $0.cityMarch == nil }) { army in
                army.stationCity ?? (army.commission?.atFoundingCity == true ? army.commission?.cityID ?? "" : "")
            }
            for key in garrisons.keys.sorted() {
                guard let waiting = garrisons[key],
                      let army = waiting.first(where: { $0.id == selected }) ?? waiting.first else { continue }
                let strength = waiting.reduce(0) { $0 + $1.strength }
                let regiments = waiting.reduce(0) { $0 + $1.regiments.count }
                let count = engine.theater.era == .historical && waiting.count > 1 ? " · \(waiting.count) ordu" : ""
                addBadge(armyText(strength, regiments) + count, id: .army(army.id),
                         at: engine.armyMapOrigin(army) ?? area.center,
                         target: Target(province: province, army: army.id, stackedArmies: waiting.map(\.id)),
                         flag: playerFlag,
                         status: activeBattles.contains(province) ? .battle : sieges[province] != nil ? .siege : nil,
                         selected: selected == army.id, color: MapArtwork.brass)
            }
        }
        if let selected, let index = markers.firstIndex(where: { $0.target?.army == selected }) {
            markers.append(markers.remove(at: index))
        }
        for key in badges.keys.filter({ !usedKeys.contains($0) }) {
            badges.removeValue(forKey: key)?.node.removeFromParent()
        }
        updatePositions(dayProgress: dayProgress)
    }

    private func armyText(_ strength: Int, _ regiments: Int) -> String {
        "\(strength.formatted(.number.locale(Locale(identifier: "tr_TR")))) · \(regiments)"
    }

    @discardableResult
    private func addBadge(_ text: String, id: BadgeID, at point: CGPoint, target: Target?, flag: SKTexture? = nil,
                          status: Status? = nil, selected: Bool = false, color: NSColor,
                          compact: Bool = false, offset: CGFloat = 6) -> SKNode {
        let key = BadgeKey(id: id, text: text, status: status, flag: flag.map(ObjectIdentifier.init))
        usedKeys.insert(key)
        if let existing = badges[key] {
            existing.node.position = point
            existing.selection.isHidden = !selected
            markers.append(Marker(badge: existing, target: target))
            return existing.node
        }
        let label = MapArtwork.text(text, size: compact ? 12 : 10.5, color: MapArtwork.ivory, tracking: 0.12)
        let left: CGFloat = flag == nil ? 9 : 37
        let right: CGFloat = status == nil ? 10 : 23
        let width = ceil(label.frame.width + left + right)
        let scope = CGRect(x: -width / 2, y: offset, width: width, height: 24)
        let badge = SKNode()
        badge.position = point
        badge.isHidden = true

        let plate = SKShapeNode(path: bevel(scope, corner: 4))
        plate.fillColor = MapArtwork.panelFill
        plate.strokeColor = color.withAlphaComponent(0.74)
        plate.lineWidth = 0.75
        plate.isAntialiased = true
        badge.addChild(plate)

        let inset = SKShapeNode(path: bevel(scope.insetBy(dx: 2, dy: 2), corner: 3))
        inset.strokeColor = MapArtwork.brass.withAlphaComponent(0.23)
        inset.lineWidth = 0.55
        inset.zPosition = 1
        badge.addChild(inset)

        let selection = SKShapeNode(path: bevel(scope.insetBy(dx: -1.2, dy: -1.2), corner: 5))
        selection.name = "army.selection"
        selection.strokeColor = MapArtwork.brass
        selection.lineWidth = 1
        selection.zPosition = 1
        selection.isHidden = !selected
        badge.addChild(selection)

        label.horizontalAlignmentMode = .left
        label.position = CGPoint(x: scope.minX + left, y: scope.midY)
        label.zPosition = 2
        badge.addChild(label)

        if let flag {
            let device = SKSpriteNode(texture: flag, size: CGSize(width: 25, height: 15.6))
            device.position = CGPoint(x: scope.minX + 21, y: scope.midY)
            device.zPosition = 3
            let rim = SKShapeNode(rectOf: CGSize(width: 26, height: 16.6), cornerRadius: 1)
            rim.fillColor = MapArtwork.ink
            rim.strokeColor = MapArtwork.brass.withAlphaComponent(0.42)
            rim.lineWidth = 0.6
            rim.position = device.position
            rim.zPosition = 2
            badge.addChild(rim)
            badge.addChild(device)
        }
        if let status {
            let glyph = MapArtwork.text(status.symbol, size: 12, color: status.color)
            glyph.position = CGPoint(x: scope.maxX - 11, y: scope.midY + 0.5)
            glyph.zPosition = 2
            badge.addChild(glyph)
        }

        addChild(badge)
        let visual = Badge(node: badge, scope: scope, selection: selection)
        badges[key] = visual
        markers.append(Marker(badge: visual, target: target))
        return badge
    }

    private func bevel(_ rect: CGRect, corner: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: [
            CGPoint(x: rect.minX + corner, y: rect.minY), CGPoint(x: rect.maxX - corner, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY + corner), CGPoint(x: rect.maxX, y: rect.maxY - corner),
            CGPoint(x: rect.maxX - corner, y: rect.maxY), CGPoint(x: rect.minX + corner, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY - corner), CGPoint(x: rect.minX, y: rect.minY + corner)
        ])
        path.closeSubpath()
        return path
    }

    @discardableResult
    func interpolate(dayProgress: Double) -> Bool {
        guard !isHidden, (!strides.isEmpty || !cityStrides.isEmpty), phase != dayProgress else { return false }
        updatePositions(dayProgress: dayProgress)
        needsLayout = true
        if let layoutContext {
            layout(in: layoutContext.viewport, scale: layoutContext.scale, exclusions: layoutContext.exclusions)
        }
        return true
    }

    private func updatePositions(dayProgress: Double) {
        phase = dayProgress
        for (node, path, march) in cityStrides {
            let position = march.visualProgress(at: dayProgress) * Double(path.count - 1)
            let leg = min(path.count - 2, Int(position))
            let t = position - Double(leg)
            node.position = CGPoint(x: path[leg].x + (path[leg + 1].x - path[leg].x) * t,
                                    y: path[leg].y + (path[leg + 1].y - path[leg].y) * t)
        }
        for stride in strides {
            let progress = stride.movement.visualProgress(at: dayProgress)
            stride.node.position = CGPoint(x: stride.origin.x + (stride.destination.x - stride.origin.x) * progress,
                                          y: stride.origin.y + (stride.destination.y - stride.origin.y) * progress)
        }
    }

    func layout(in viewport: CGRect, scale: CGFloat, exclusions: [CGRect]) {
        let context = LayoutContext(viewport: viewport, scale: scale, exclusions: exclusions)
        guard needsLayout || layoutContext != context else { return }
        needsLayout = false
        layoutContext = context
        visibleFrames.removeAll(keepingCapacity: true)
        guard !isHidden else { return }
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        for marker in markers.reversed() {
            let frame = marker.badge.scope.applying(transform)
                .offsetBy(dx: marker.badge.node.position.x, dy: marker.badge.node.position.y)
                .insetBy(dx: -2 * scale, dy: -2 * scale)
            let show = viewport.contains(frame)
                && !exclusions.contains { $0.intersects(frame) }
                && !visibleFrames.contains { $0.intersects(frame) }
            if marker.badge.node.isHidden == show { marker.badge.node.isHidden = !show }
            if show {
                if marker.badge.node.xScale != scale { marker.badge.node.setScale(scale) }
                visibleFrames.append(frame)
            }
        }
    }

    func armyIDs(at point: CGPoint, over visible: Target) -> [Int] {
        guard let first = visible.army, let scale = layoutContext?.scale else { return [] }
        var ids = Set(visible.stackedArmies + [first])
        for marker in markers {
            guard let target = marker.target, let id = target.army, id != first else { continue }
            let frame = marker.badge.scope.applying(CGAffineTransform(scaleX: scale, y: scale))
                .offsetBy(dx: marker.badge.node.position.x, dy: marker.badge.node.position.y)
            if frame.contains(point) {
                ids.insert(id)
                ids.formUnion(target.stackedArmies)
            }
        }
        return ids.sorted()
    }

    func target(at point: CGPoint) -> Target? {
        guard !isHidden else { return nil }
        for marker in markers.reversed() where !marker.badge.node.isHidden {
            if let target = marker.target, marker.badge.scope.contains(convert(point, to: marker.badge.node)) { return target }
        }
        return nil
    }
}
