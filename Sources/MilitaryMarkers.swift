import AppKit
import SpriteKit

final class MilitaryMarkers: SKNode {
    struct Target {
        let province: Int
        let army: Int?
        var stackedArmies: [Int] = []
        var fleet: Int? = nil
    }

    private enum Status: Hashable {
        case marching, battle, siege, sailing

        var symbol: String {
            switch self {
            case .sailing: "≈"
            case .marching: "›"
            case .battle: "✦"
            case .siege: "◆"
            }
        }

        var color: NSColor {
            switch self {
            case .marching, .sailing: NSColor(srgbRed: 0.69, green: 0.83, blue: 0.80, alpha: 1)
            case .battle: MapArtwork.combat
            case .siege: MapArtwork.brass
            }
        }
    }

    /// Ordunun ağırlıklı birlik türü: işaretteki çizgi simgesini belirler.
    enum Arm: Hashable {
        case infantry, cavalry, artillery, navy

        init(_ regiments: [Regiment]) {
            var weight: [RegimentRole: Int] = [:]
            for regiment in regiments { weight[regiment.kind.stats.role, default: 0] += max(1, regiment.strength) }
            let front = weight[.front] ?? 0, flank = weight[.flank] ?? 0, support = weight[.support] ?? 0
            self = support > front && support >= flank ? .artillery : flank > front ? .cavalry : .infantry
        }
    }

    private struct ForeignSite: Hashable {
        let province: Int
        let owner: String
    }

    private enum BadgeID: Hashable {
        case army(Int), opponent(ForeignSite), battle(Int), siege(Int), fleet(Int)
        /// Muharebedeki düşman ordusu (muharebe yeri: vilayet no veya şehir kimliği).
        case enemy(String)
        case cityBattle(String)
    }

    #if DEBUG
    /// Test: yeni kurulan plakalar (nil iken kayıt tutulmaz).
    nonisolated(unsafe) static var baselineCreatedBadges: [String]?
    #endif

    private struct BadgeKey: Hashable {
        let id: BadgeID
        let text: String
        let status: Status?
        let flag: ObjectIdentifier?
        let arm: Arm?
        let size: CGFloat
        let side: CGFloat
    }

    private struct Badge {
        let node: SKNode
        let scope: CGRect
        let selection: SKNode
        /// Asker sayısına göre büyütme (ekran ölçeğiyle çarpılır).
        let size: CGFloat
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

    func rebuild(using engine: MilitaryEngine, player: String?, selected: Int?, group: Set<Int> = [],
                 selectedFleet: Int? = nil, dayProgress: Double) {
        let isSelected = { (id: Int) in selected == id || group.contains(id) }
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
        // Muharebedeki karşı tarafın gerçek ordusu `addEnemyForces` ile gösterilir; bilinmeyen bir kuvvet
        // (ordusu görünmeyen karşı taraf) için eski "?" plakası yalnız o zaman kalır.
        let shownFoes = Set(battles.compactMap { battle -> ForeignSite? in
            let foe = battle.attacker == player ? battle.defender : battle.attacker
            return engine.state.armies.values.contains { $0.province == battle.province && $0.owner == foe }
                ? ForeignSite(province: battle.province, owner: foe) : nil
        })
        for site in foreignSites where !shownFoes.contains(site) {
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
        let engagedArmies = addEnemyForces(engine: engine, player: player, battles: battles)
        let groups = Dictionary(grouping: ownArmies, by: \.province)
        for (province, armies) in groups.sorted(by: { $0.key < $1.key }) {
            guard let area = map[province] else { continue }
            let ordered = armies.sorted { $0.id < $1.id }
            for army in ordered where army.movement != nil {
                guard let move = army.movement, let goal = map[move.destination] else { continue }
                let origin = engine.armyMapOrigin(army) ?? area.center
                let node = addBadge(armyText(army.strength, army.regiments.count), id: .army(army.id), at: origin,
                         target: Target(province: province, army: army.id),
                         flag: playerFlag, status: .marching, selected: isSelected(army.id),
                         color: MapArtwork.brass, arm: Arm(army.regiments), size: Self.size(for: army.strength))
                strides.append(Stride(node: node, origin: origin, destination: goal.center, movement: move))
            }
            for army in ordered {
                guard let march = army.cityMarch else { continue }
                let route = engine.cityMarchPoints(army, march: march)
                guard let origin = route.first, route.count > 1 else { continue }
                let node = addBadge(armyText(army.strength, army.regiments.count), id: .army(army.id), at: origin,
                    target: Target(province: province, army: army.id), flag: playerFlag,
                    status: march.naval == true ? .sailing : .marching,
                    selected: isSelected(army.id), color: MapArtwork.brass,
                    arm: Arm(army.regiments), size: Self.size(for: army.strength))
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
                // Plakanın kimliği yığının en küçük ordu numarasıdır: seçim değişince plaka silinip yeniden
                // kurulmaz (her ordu seçiminde onlarca düğümü atıp yeniden yaratmak kare düşürüyordu).
                addBadge(armyText(strength, regiments) + count, id: .army(waiting.map(\.id).min() ?? army.id),
                         at: engine.armyMapOrigin(army) ?? area.center,
                         target: Target(province: province, army: army.id, stackedArmies: waiting.map(\.id)),
                         flag: playerFlag,
                         status: activeBattles.contains(province) || waiting.contains { engagedArmies.contains($0.id) } ? .battle
                            : sieges[province] != nil ? .siege : nil,
                         selected: waiting.contains { isSelected($0.id) }, color: MapArtwork.brass,
                         arm: Arm(waiting.flatMap(\.regiments)), size: Self.size(for: strength),
                         side: waiting.contains { engagedArmies.contains($0.id) } ? -1 : 0)
            }
        }
        addFleets(engine: engine, player: player, selected: selectedFleet)
        if let selected, let index = markers.firstIndex(where: { $0.target?.army == selected }) {
            markers.append(markers.remove(at: index))
        }
        for key in badges.keys.filter({ !usedKeys.contains($0) }) {
            badges.removeValue(forKey: key)?.node.removeFromParent()
        }
        updatePositions(dayProgress: dayProgress)
    }

    /// Süren muharebelerde karşı ordunun plakası: düşman bayrağı, asker · alay sayısı ve birlik türü,
    /// oyuncunun ordusunun hemen sağında. Barışta ve muharebe dışında düşman orduları gizli kalır (sis).
    /// Dönüş: muharebedeki kendi ordularının kimlikleri (plakaları sola alınır).
    private func addEnemyForces(engine: MilitaryEngine, player: String, battles: [MilitaryBattle]) -> Set<Int> {
        let armies = engine.state.armies.values
        var engaged: Set<Int> = []
        func show(site: String, foe: String, ours: [MilitaryArmy], theirs: [MilitaryArmy], fallback: CGPoint?) {
            engaged.formUnion(ours.map(\.id))
            guard !theirs.isEmpty else { return }
            let anchor = ours.sorted { $0.id < $1.id }.first.flatMap { engine.armyMapOrigin($0) } ?? fallback
            guard let anchor else { return }
            let strength = theirs.reduce(0) { $0 + $1.strength }
            let regiments = theirs.reduce(0) { $0 + $1.regiments.count }
            let province = theirs[0].province
            addBadge(armyText(strength, regiments), id: .enemy(site), at: anchor,
                     target: Target(province: province, army: nil),
                     flag: MilitaryFlags.texture(owner: foe, era: engine.theater.era), status: .battle,
                     color: MapArtwork.combat, arm: Arm(theirs.flatMap(\.regiments)), size: Self.size(for: strength), side: 1)
        }
        for battle in battles.sorted(by: { $0.province < $1.province }) {
            let foe = battle.attacker == player ? battle.defender : battle.attacker
            let present = armies.filter {
                $0.province == battle.province && $0.cityMarch == nil && $0.stationCity == nil && $0.needsCityTarget != true
            }
            show(site: "p\(battle.province)", foe: foe, ours: present.filter { $0.owner == player },
                 theirs: present.filter { $0.owner == foe }, fallback: engine.theater.territories[battle.province]?.center)
        }
        for (city, battle) in (engine.state.cityBattles ?? [:]).sorted(by: { $0.key < $1.key })
        where battle.winner == nil && (battle.attacker == player || battle.defender == player) {
            let foe = battle.attacker == player ? battle.defender : battle.attacker
            guard let province = engine.theater.province(forCity: city) else { continue }
            let present = armies.filter {
                $0.province == province && $0.cityMarch == nil && $0.movement == nil && engine.effectiveStation($0) == city
            }
            let point = HistoricalCityAtlas.citiesByID[city]?.selectionPoint
            let ours = present.filter { $0.owner == player }
            show(site: city, foe: foe, ours: ours, theirs: present.filter { $0.owner == foe }, fallback: point)
            if let anchor = ours.sorted(by: { $0.id < $1.id }).first.flatMap({ engine.armyMapOrigin($0) }) ?? point {
                addBadge("MUHAREBE", id: .cityBattle(city), at: anchor, target: Target(province: province, army: nil),
                         status: .battle, color: MapArtwork.combat, offset: 36)
            }
        }
        return engaged
    }

    /// 1.000 asker ve altı en küçük; her iki katında biraz büyür, 64.000'de tavan.
    /// Donanmalar: kendi gemilerin her zaman; düşman gemileri kendi kıyında, filonun veya ordunun yanında görünür.
    private func addFleets(engine: MilitaryEngine, player: String, selected: Int?) {
        guard engine.theater.era == .historical, let fleets = engine.state.fleets, !fleets.isEmpty else { return }
        let watched = Set(fleets.values.filter { $0.owner == player }.map { $0.voyage?.target ?? $0.port })
            .union(engine.state.armies.values.filter { $0.owner == player }.compactMap(\.stationCity))
        for fleet in fleets.values.sorted(by: { $0.id < $1.id }) {
            let mine = fleet.owner == player
            guard mine || (fleet.docked && engine.hostile(player, fleet.owner)
                && (engine.cityOwner(fleet.port) == player || watched.contains(fleet.port))) else { continue }
            guard let port = HistoricalCityAtlas.citiesByID[fleet.port],
                  let province = engine.theater.province(forCity: fleet.port) else { continue }
            let engaged = fleet.docked && engine.fleetsDocked(at: fleet.port).contains { engine.hostile($0.owner, fleet.owner) }
            let text = "\(fleet.kind == .ironclad ? "Zırhlı" : "Korvet") · %\(Int(fleet.hull.rounded()))"
            let flag = MilitaryFlags.texture(owner: fleet.owner, era: engine.theater.era)
            let status: Status? = fleet.voyage != nil ? .sailing : engaged ? .battle : nil
            let color = mine ? MapArtwork.brass : MapArtwork.combat
            if let voyage = fleet.voyage, let points = voyage.waypoints, points.count > 1 {
                let node = addBadge(text, id: .fleet(fleet.id), at: points[0],
                                    target: mine ? Target(province: province, army: nil, fleet: fleet.id) : nil,
                                    flag: flag, status: status, selected: selected == fleet.id, color: color, arm: .navy)
                cityStrides.append((node, points, voyage))
            } else {
                addBadge(text, id: .fleet(fleet.id), at: port.selectionPoint,
                         target: mine ? Target(province: province, army: nil, fleet: fleet.id) : nil,
                         flag: flag, status: status, selected: selected == fleet.id, color: color,
                         offset: 34, arm: .navy, side: mine ? 0 : 1)
            }
        }
    }

    static func size(for strength: Int) -> CGFloat {
        let steps = log2(max(1, Double(strength)) / 1_000)
        return CGFloat(min(1.32, max(0.86, 0.86 + steps * 0.077)))
    }

    private func armyText(_ strength: Int, _ regiments: Int) -> String {
        "\(strength.formatted(.number.locale(Locale(identifier: "tr_TR")))) · \(regiments)"
    }

    @discardableResult
    private func addBadge(_ text: String, id: BadgeID, at point: CGPoint, target: Target?, flag: SKTexture? = nil,
                          status: Status? = nil, selected: Bool = false, color: NSColor,
                          compact: Bool = false, offset: CGFloat = 6, arm: Arm? = nil, size: CGFloat = 1,
                          side: CGFloat = 0) -> SKNode {
        let key = BadgeKey(id: id, text: text, status: status, flag: flag.map(ObjectIdentifier.init), arm: arm, size: size, side: side)
        usedKeys.insert(key)
        if let existing = badges[key] {
            existing.node.position = point
            existing.selection.isHidden = !selected
            markers.append(Marker(badge: existing, target: target))
            return existing.node
        }
        #if DEBUG
        Self.baselineCreatedBadges?.append("\(id) \(text) \(String(describing: status)) \(size) \(side)")
        #endif
        let label = MapArtwork.text(text, size: compact ? 12 : 10.5, color: MapArtwork.ivory, tracking: 0.12)
        let emblem: CGFloat = arm == nil ? 0 : 22
        let left: CGFloat = (flag == nil ? 9 : 37) + emblem
        let right: CGFloat = status == nil ? 10 : 23
        let width = ceil(label.frame.width + left + right)
        // side: 0 ortada, -1 noktanın solunda, +1 sağında (muharebede iki ordu yan yana durur).
        let originX = side == 0 ? -width / 2 : side > 0 ? 3 : -width - 3
        let scope = CGRect(x: originX, y: offset, width: width, height: 24)
        let badge = SKNode()
        badge.position = point
        badge.isHidden = true

        // Seçili ordu: plakanın çevresinde soluk pirinç parıltı, yavaşça nabız gibi atar.
        let selection = SKNode()
        selection.name = "army.selection"
        selection.isHidden = !selected
        selection.zPosition = -1
        for (grow, alpha, line) in [(6.0, 0.10, 3.5), (3.6, 0.22, 2.2), (1.4, 0.85, 1.1)] as [(CGFloat, CGFloat, CGFloat)] {
            let ring = SKShapeNode(path: bevel(scope.insetBy(dx: -grow, dy: -grow), corner: 4 + grow))
            ring.strokeColor = MapArtwork.brass.withAlphaComponent(alpha)
            ring.fillColor = grow > 5 ? MapArtwork.brass.withAlphaComponent(0.07) : .clear
            ring.lineWidth = line
            ring.isAntialiased = true
            selection.addChild(ring)
        }
        let pulse = SKAction.sequence([.fadeAlpha(to: 0.55, duration: 0.9), .fadeAlpha(to: 1, duration: 0.9)])
        pulse.timingMode = .easeInEaseOut
        selection.run(.repeatForever(pulse))
        badge.addChild(selection)

        // Ordunun bulunduğu nokta: ince bir sap ve zemin noktası plakayı yerine bağlar.
        let isBattleSite: Bool = {
            switch id {
            case .battle, .cityBattle: return true
            default: return false
            }
        }()
        if isBattleSite {
            // Kılıçlar plakanın solunda, ordu plakalarıyla çakışmadan görünür.
            let clash = clashNode()
            clash.position = CGPoint(x: scope.minX - 17, y: scope.midY - 2)
            clash.setScale(1.25)
            badge.addChild(clash)
        }
        if offset > 4 {
            let stem = CGMutablePath()
            stem.move(to: CGPoint(x: 0, y: 1.5))
            stem.addLine(to: CGPoint(x: 0, y: offset))
            let line = SKShapeNode(path: stem)
            line.strokeColor = MapArtwork.ink.withAlphaComponent(0.75)
            line.lineWidth = 1.6
            badge.addChild(line)
            if !isBattleSite {
                let dot = SKShapeNode(circleOfRadius: 2.2)
                dot.fillColor = color
                dot.strokeColor = MapArtwork.ink.withAlphaComponent(0.8)
                dot.lineWidth = 0.8
                badge.addChild(dot)
            }
        }

        let shadow = SKShapeNode(path: bevel(scope.offsetBy(dx: 0.8, dy: -1.4), corner: 4))
        shadow.fillColor = NSColor.black.withAlphaComponent(0.32)
        shadow.strokeColor = .clear
        badge.addChild(shadow)

        let plate = SKShapeNode(path: bevel(scope, corner: 4))
        plate.fillColor = MapArtwork.panelFill
        plate.strokeColor = color.withAlphaComponent(0.74)
        plate.lineWidth = 0.75
        plate.isAntialiased = true
        badge.addChild(plate)

        // Üst kenarda ince ışık: plaka düz değil, hafif kabarık görünür.
        let sheen = CGMutablePath()
        sheen.move(to: CGPoint(x: scope.minX + 5, y: scope.maxY - 2.2))
        sheen.addLine(to: CGPoint(x: scope.maxX - 5, y: scope.maxY - 2.2))
        let gleam = SKShapeNode(path: sheen)
        gleam.strokeColor = MapArtwork.ivory.withAlphaComponent(0.14)
        gleam.lineWidth = 1
        gleam.zPosition = 1
        badge.addChild(gleam)

        let inset = SKShapeNode(path: bevel(scope.insetBy(dx: 2, dy: 2), corner: 3))
        inset.strokeColor = MapArtwork.brass.withAlphaComponent(0.23)
        inset.lineWidth = 0.55
        inset.zPosition = 1
        badge.addChild(inset)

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
        if let arm {
            let center = CGPoint(x: scope.minX + left - emblem / 2 - 2, y: scope.midY)
            badge.addChild(emblemNode(arm, at: center))
            let divider = CGMutablePath()
            divider.move(to: CGPoint(x: scope.minX + left - 4, y: scope.minY + 5))
            divider.addLine(to: CGPoint(x: scope.minX + left - 4, y: scope.maxY - 5))
            let rule = SKShapeNode(path: divider)
            rule.strokeColor = MapArtwork.brass.withAlphaComponent(0.3)
            rule.lineWidth = 0.6
            rule.zPosition = 2
            badge.addChild(rule)
        }
        if let status {
            let glyph = MapArtwork.text(status.symbol, size: 12, color: status.color)
            glyph.position = CGPoint(x: scope.maxX - 11, y: scope.midY + 0.5)
            glyph.zPosition = 2
            badge.addChild(glyph)
        }

        addChild(badge)
        let visual = Badge(node: badge, scope: scope, selection: selection, size: size)
        badges[key] = visual
        markers.append(Marker(badge: visual, target: target))
        return badge
    }

    /// Muharebe: iki kılıç birbirine vurur, kesişmede kıvılcım çakar, çevreye şok halkası yayılır.
    private func clashNode() -> SKNode {
        let clash = SKNode()
        clash.name = "army.clash"
        clash.zPosition = 4
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        let glow = SKShapeNode(circleOfRadius: 11)
        glow.fillColor = MapArtwork.combat.withAlphaComponent(0.22)
        glow.strokeColor = .clear
        clash.addChild(glow)

        let ring = SKShapeNode(circleOfRadius: 9)
        ring.strokeColor = MapArtwork.combat
        ring.fillColor = .clear
        ring.lineWidth = 1.2
        ring.alpha = 0
        clash.addChild(ring)

        func sabre(_ side: CGFloat) -> SKNode {
            let arm = SKNode()
            let blade = CGMutablePath()
            blade.move(to: CGPoint(x: 0, y: -1))
            blade.addQuadCurve(to: CGPoint(x: side * 1.8, y: 21), control: CGPoint(x: side * 3, y: 11))
            let casing = SKShapeNode(path: blade)
            casing.strokeColor = MapArtwork.ink.withAlphaComponent(0.85)
            casing.lineWidth = 3.4
            casing.lineCap = .round
            let steel = SKShapeNode(path: blade)
            steel.strokeColor = MapArtwork.ivory
            steel.lineWidth = 1.6
            steel.lineCap = .round
            let guardPath = CGMutablePath()
            guardPath.move(to: CGPoint(x: -3.2, y: 0))
            guardPath.addLine(to: CGPoint(x: 3.2, y: 0))
            guardPath.move(to: CGPoint(x: 0, y: 0))
            guardPath.addLine(to: CGPoint(x: 0, y: -4.5))
            let hilt = SKShapeNode(path: guardPath)
            hilt.strokeColor = MapArtwork.brass
            hilt.lineWidth = 1.8
            hilt.lineCap = .round
            for node in [casing, steel, hilt] { arm.addChild(node) }
            // Kabza aşağıda, kılıçlar ortada kesişir.
            // Kabzalar alt köşelerde; bıçaklar ortada çapraz (X) kesişir.
            arm.position = CGPoint(x: side * 7.5, y: -9)
            arm.zRotation = side * 0.75
            return arm
        }
        let left = sabre(1), right = sabre(-1)
        clash.addChild(left)
        clash.addChild(right)

        let spark = SKShapeNode()
        let rays = CGMutablePath()
        for index in 0..<8 {
            let angle = CGFloat(index) * .pi / 4
            let inner: CGFloat = 2, outer: CGFloat = index.isMultiple(of: 2) ? 6.5 : 4
            rays.move(to: CGPoint(x: cos(angle) * inner, y: sin(angle) * inner))
            rays.addLine(to: CGPoint(x: cos(angle) * outer, y: sin(angle) * outer))
        }
        spark.path = rays
        spark.strokeColor = NSColor(srgbRed: 1, green: 0.88, blue: 0.55, alpha: 1)
        spark.lineWidth = 1.3
        spark.lineCap = .round
        spark.position = CGPoint(x: 0, y: -1)
        spark.alpha = still ? 0.9 : 0
        clash.addChild(spark)
        guard !still else { return clash }

        // Bir vuruş 1,1 saniye: kılıçlar geri çekilir, çarpar; çarpma anında kıvılcım ve halka.
        func swing(_ arm: SKNode, _ side: CGFloat) -> SKAction {
            let back = SKAction.rotate(toAngle: side * 0.45, duration: 0.42)
            back.timingMode = .easeOut
            let strike = SKAction.rotate(toAngle: side * 0.88, duration: 0.12)
            strike.timingMode = .easeIn
            let recoil = SKAction.rotate(toAngle: side * 0.75, duration: 0.2)
            return .repeatForever(.sequence([back, strike, recoil, .wait(forDuration: 0.36)]))
        }
        left.run(swing(left, 1))
        right.run(swing(right, -1))
        let flash = SKAction.sequence([
            .wait(forDuration: 0.54),
            .group([.fadeAlpha(to: 1, duration: 0.04), .scale(to: 1.25, duration: 0.04)]),
            .group([.fadeOut(withDuration: 0.3), .scale(to: 0.7, duration: 0.3)]),
            .wait(forDuration: 0.22)
        ])
        spark.run(.repeatForever(flash))
        let wave = SKAction.sequence([
            .wait(forDuration: 0.54),
            .group([.fadeAlpha(to: 0.85, duration: 0.02), .scale(to: 0.6, duration: 0.02)]),
            .group([.fadeOut(withDuration: 0.5), .scale(to: 2.1, duration: 0.5)]),
            .wait(forDuration: 0.04)
        ])
        ring.run(.repeatForever(wave))
        let breathe = SKAction.sequence([.fadeAlpha(to: 0.5, duration: 0.55), .fadeAlpha(to: 1, duration: 0.55)])
        glow.run(.repeatForever(breathe))
        return clash
    }

    /// Askerî harita işareti: çerçeve içinde piyade için çarpı, süvari için çapraz çizgi, topçu için dolu nokta.
    private func emblemNode(_ arm: Arm, at center: CGPoint) -> SKNode {
        let frame = CGRect(x: center.x - 8, y: center.y - 5.5, width: 16, height: 11)
        let node = SKNode()
        node.zPosition = 3
        let box = SKShapeNode(rect: frame)
        box.fillColor = MapArtwork.ink.withAlphaComponent(0.55)
        box.strokeColor = MapArtwork.ivory.withAlphaComponent(0.92)
        box.lineWidth = 1
        node.addChild(box)
        let mark = CGMutablePath()
        let inner = frame.insetBy(dx: 0.6, dy: 0.6)
        switch arm {
        case .infantry:
            mark.move(to: CGPoint(x: inner.minX, y: inner.minY)); mark.addLine(to: CGPoint(x: inner.maxX, y: inner.maxY))
            mark.move(to: CGPoint(x: inner.minX, y: inner.maxY)); mark.addLine(to: CGPoint(x: inner.maxX, y: inner.minY))
        case .cavalry:
            mark.move(to: CGPoint(x: inner.minX, y: inner.minY)); mark.addLine(to: CGPoint(x: inner.maxX, y: inner.maxY))
        case .artillery:
            mark.addEllipse(in: CGRect(x: center.x - 2.4, y: center.y - 2.4, width: 4.8, height: 4.8))
        case .navy:
            // Gövde, baca ve dalga: buharlı zırhlı.
            mark.move(to: CGPoint(x: center.x - 6, y: center.y - 0.5))
            mark.addLine(to: CGPoint(x: center.x + 6, y: center.y - 0.5))
            mark.addLine(to: CGPoint(x: center.x + 4, y: center.y - 3))
            mark.addLine(to: CGPoint(x: center.x - 4.5, y: center.y - 3))
            mark.closeSubpath()
            mark.addRect(CGRect(x: center.x - 1.2, y: center.y - 0.5, width: 2.4, height: 3.6))
            mark.addRect(CGRect(x: center.x - 4, y: center.y - 0.5, width: 2, height: 1.6))
        }
        let glyph = SKShapeNode(path: mark)
        glyph.strokeColor = MapArtwork.brass
        glyph.fillColor = arm == .artillery || arm == .navy ? MapArtwork.brass : .clear
        glyph.lineWidth = 1.1
        glyph.lineCap = .round
        node.addChild(glyph)
        return node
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
            let size = marker.badge.size
            let frame = marker.badge.scope.applying(transform.scaledBy(x: size, y: size))
                .offsetBy(dx: marker.badge.node.position.x, dy: marker.badge.node.position.y)
                .insetBy(dx: -2 * scale, dy: -2 * scale)
            let show = viewport.contains(frame)
                && !exclusions.contains { $0.intersects(frame) }
                && !visibleFrames.contains { $0.intersects(frame) }
            if marker.badge.node.isHidden == show { marker.badge.node.isHidden = !show }
            if show {
                if marker.badge.node.xScale != scale * size { marker.badge.node.setScale(scale * size) }
                visibleFrames.append(frame)
            }
        }
    }

    func armyIDs(at point: CGPoint, over visible: Target) -> [Int] {
        guard let first = visible.army, let scale = layoutContext?.scale else { return [] }
        var ids = Set(visible.stackedArmies + [first])
        for marker in markers {
            guard let target = marker.target, let id = target.army, id != first else { continue }
            let frame = marker.badge.scope.applying(CGAffineTransform(scaleX: scale * marker.badge.size,
                                                                      y: scale * marker.badge.size))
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
