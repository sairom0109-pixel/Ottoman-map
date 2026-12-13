import AppKit
import SpriteKit
import Testing
@testable import OttomanMap

@MainActor
struct MilitaryMapTests {
    @Test func overlappingMarchBadgesExposeBothArmies() throws {
        let origin = MilitaryTerritory(id: 1, name: "Rumeli", owner: "ottoman", ownerName: "Osmanlı",
            center: .zero, population: 1_000, income: 8, terrain: .plains, fort: 0, isCapital: true)
        let goal = MilitaryTerritory(id: 2, name: "Anadolu", owner: "ottoman", ownerName: "Osmanlı",
            center: CGPoint(x: 35, y: 0), population: 1_000, income: 8, terrain: .plains, fort: 0, isCapital: false)
        let theater = MilitaryTheater(era: .historical, territories: [1: origin, 2: goal], links: [1: [2], 2: [1]])
        var state = MilitaryEngine(theater: theater).state
        state.armies = [1: .init(id: 1, owner: "ottoman", province: 1, regiments: [Regiment(.redif)]),
                       2: .init(id: 2, owner: "ottoman", province: 1, regiments: [Regiment(.redif)])]
        state.nextArmy = 3
        var engine = MilitaryEngine(theater: theater, saved: state)
        for id in [1, 2] { _ = engine.order(id, to: 2) }
        let markers = MilitaryMarkers()
        markers.rebuild(using: engine, player: "ottoman", selected: 1, dayProgress: 0)
        markers.layout(in: CGRect(x: -200, y: -200, width: 400, height: 400), scale: 1, exclusions: [])
        let point = CGPoint(x: 0, y: 16)
        let visible = try #require(markers.target(at: point))
        #expect(visible.army == 1)
        #expect(markers.armyIDs(at: point, over: visible) == [1, 2])
    }

    @Test func commissionedBadgesUseTheirOwnCityAndChooseByArmyID() throws {
        let province = MilitaryTerritory(id: 1, name: "Rumeli", owner: "ottoman", ownerName: "Osmanlı",
            center: .zero, population: 1_000, income: 8, terrain: .plains, fort: 0, isCapital: true)
        let theater = MilitaryTheater(era: .historical, territories: [1: province], links: [:],
                                     provinceIDsByKey: ["osmanli-rumeli": 1])
        var initial = MilitaryEngine(theater: theater).state
        initial.treasuries["ottoman"] = .init(gold: 500, manpower: 2_200)
        var engine = MilitaryEngine(theater: theater, saved: initial)
        _ = engine.recruit(.redif, province: 1, cityID: "city-0010")
        _ = engine.recruit(.redif, province: 1, cityID: "city-0011")
        for _ in 0..<3 { engine.advanceDay() }
        #expect(engine.recruitmentQuote(.redif, cityID: "city-0010").issue == nil)
        _ = engine.recruit(.redif, province: 1, cityID: "city-0010")
        for _ in 0..<3 { engine.advanceDay() }
        let armies = engine.state.armies.values.filter { $0.commission != nil }
        let edirne = armies.filter { $0.commission?.cityID == "city-0010" }.map(\.id).sorted()
        let filibe = try #require(armies.first { $0.commission?.cityID == "city-0011" })
        #expect(edirne.count == 2)
        let markers = MilitaryMarkers()
        markers.rebuild(using: engine, player: "ottoman", selected: nil, dayProgress: 0)
        let scale = 0.05
        let origin = try #require(HistoricalCityAtlas.citiesByID["city-0010"]).selectionPoint
        let viewport = CGRect(x: origin.x - 100, y: origin.y - 100, width: 200, height: 200)
        markers.layout(in: viewport, scale: scale, exclusions: [])
        func hit(_ origin: CGPoint) -> CGPoint { .init(x: origin.x, y: origin.y + 16 * scale) }
        let first = try #require(markers.target(at: hit(origin)))
        #expect(markers.armyIDs(at: hit(origin), over: first) == edirne)
        let other = try #require(HistoricalCityAtlas.citiesByID["city-0011"]).selectionPoint
        #expect(markers.target(at: hit(other))?.army == filibe.id)
        let controller = MilitaryController(restored: [.historical: engine.state], confirmedEras: [.historical])
        controller.activate(.historical) { theater }
        controller.chooseFromMapArmies(edirne, preferred: try #require(first.army))
        #expect(controller.armyChoices == edirne && controller.selectedArmy == nil)
        let chosen = try #require(edirne.last)
        controller.chooseArmy(chosen)
        #expect(controller.selectedArmy == chosen && controller.armyChoices.isEmpty)
    }

    @Test func movementSurvivesPauseSpeedSaveAndRetarget() async throws {
        let territories = [1, 2, 3].map { (id: Int) -> MilitaryTerritory in
            MilitaryTerritory(id: id, name: "Bölge \(id)", owner: "ottoman", ownerName: "Osmanlı İmparatorluğu",
                              center: CGPoint(x: (id - 1) * 35, y: id == 3 ? 30 : 0),
                              population: 6_000_000, income: 5, terrain: .plains, fort: 2, isCapital: id == 1)
        }
        let theater = MilitaryTheater(era: .historical, territories: Dictionary(uniqueKeysWithValues: territories.map { ($0.id, $0) }),
                                      links: [1: [2, 3], 2: [1], 3: [1]])
        let controller = MilitaryController(confirmedEras: [.historical])
        controller.activate(.historical) { theater }
        let army = try #require(controller.ownArmies(in: 1).first)
        let clock = StrategyClock(scenario: .historical)
        let markers = MilitaryMarkers()
        let orders = MilitaryMapOrders()
        let viewport = CGRect(x: -200, y: -200, width: 400, height: 400)
        func refresh(_ game: MilitaryController, _ time: StrategyClock) throws {
            let engine = try #require(game.engine)
            markers.rebuild(using: engine, player: game.player, selected: game.selectedArmy, dayProgress: time.dayProgress)
            markers.layout(in: viewport, scale: 1, exclusions: [])
            orders.updateRoute(using: engine, player: game.player, selected: game.selectedArmy)
        }
        func selectedBadge() throws -> SKNode {
            try #require(markers.children.first { $0.childNode(withName: "army.selection")?.isHidden == false })
        }
        let route = try #require(orders.childNode(withName: "army.route") as? SKShapeNode)
        let confirmation = try #require(orders.childNode(withName: "army.order-confirmation"))
        let camera = SKCameraNode()
        orders.attachReason(to: camera)

        controller.selectMapArmy(army.id)
        #expect(controller.visible && controller.selectedArmy == army.id)
        try refresh(controller, clock)
        let start = try selectedBadge().position
        #expect(markers.target(at: CGPoint(x: start.x, y: start.y + 16))?.army == army.id)
        clock.playing = true
        clock.tick()
        guard case .accepted = controller.send(to: 2, dayProgress: clock.dayProgress) else { Issue.record("Komşu emri reddedildi"); return }
        try refresh(controller, clock)
        let movingBadge = try selectedBadge()
        #expect(movingBadge.position == start && route.path != nil)
        orders.showConfirmation(at: territories[1].center)
        #expect(!confirmation.isHidden)
        clock.tick()
        _ = markers.interpolate(dayProgress: clock.dayProgress)
        let midway = movingBadge.position
        #expect(midway.x > start.x && midway.x < territories[1].center.x)
        let frozen = clock.dayProgress
        clock.playing = false
        clock.cycleSpeed()
        clock.tick()
        #expect(clock.dayProgress == frozen)
        #expect(!markers.interpolate(dayProgress: clock.dayProgress) && movingBadge.position == midway)
        markers.layout(in: viewport.offsetBy(dx: 25, dy: 10), scale: 1.7, exclusions: [])
        let badgeSize = MilitaryMarkers.size(for: army.strength)
        #expect(movingBadge.position == midway && abs(movingBadge.xScale - 1.7 * badgeSize) < 0.001)

        let map = MapSessionState(scenario: .historical, center: .zero, zoom: 1, selection: nil, selectedArmy: army.id)
        let snapshot = GameSnapshot(map: map, turn: clock.turn, speed: clock.speed, startDate: clock.startDate,
                                    military: controller.saves, dayProgress: clock.dayProgress)
        let decoded = try GameSnapshot.decode(snapshot.encoded())
        let loaded = MilitaryController(restored: decoded.military ?? [:], confirmedEras: [.historical])
        loaded.activate(.historical) { theater }
        loaded.restoreMapArmy(try #require(decoded.map.selectedArmy))
        let resumed = StrategyClock(snapshot: decoded)
        try refresh(loaded, resumed)
        #expect(resumed.speed == 2 && resumed.dayProgress == frozen && !resumed.playing)
        #expect(try selectedBadge() === movingBadge && movingBadge.position == midway)
        guard case .rejected(let reason) = loaded.send(to: nil, dayProgress: resumed.dayProgress) else {
            Issue.record("Deniz emri kabul edildi")
            return
        }
        orders.showReason(reason, near: .zero, in: viewport, avoiding: [])
        #expect(confirmation.isHidden)
        #expect(camera.childNode(withName: "army.order-reason")?.isHidden == false)
        var unchanged = try #require(loaded.engine)
        let original = try #require(unchanged.state.armies[army.id]?.movement)
        #expect(original.destination == 2)
        for _ in 0..<original.remaining { unchanged.advanceDay() }
        #expect(unchanged.state.armies[army.id]?.province == 2)

        guard case .accepted = loaded.send(to: 3, dayProgress: resumed.dayProgress) else { Issue.record("Yeni hedef reddedildi"); return }
        try refresh(loaded, resumed)
        orders.showConfirmation(at: territories[2].center)
        #expect(movingBadge.position == start && confirmation.position == territories[2].center)
        #expect(route.path?.boundingBoxOfPath.maxX ?? 0 > territories[1].center.x)
        #expect(try selectedBadge() === movingBadge)

        resumed.resolveDay = { canCommit, finish in loaded.advanceDay(while: canCommit, completion: finish) }
        resumed.playing = true
        for _ in 0..<160 {
            if loaded.engine?.state.armies[army.id]?.movement == nil { break }
            let turn = resumed.turn
            resumed.tick()
            if resumed.dayProgress >= 1 {
                for _ in 0..<200 {
                    if resumed.turn != turn { break }
                    try await Task.sleep(nanoseconds: 2_000_000)
                }
                try #require(resumed.turn == turn + 1)
            }
            try refresh(loaded, resumed)
        }
        #expect(loaded.engine?.state.armies[army.id]?.province == 3)
        #expect(loaded.engine?.state.armies[army.id]?.movement == nil)
        #expect(route.path == nil && confirmation.isHidden)
        #expect(try selectedBadge().position == territories[2].center)
        let arrived = try #require(loaded.engine)
        let supplyLine = try #require(orders.childNode(withName: "army.supply") as? SKShapeNode)
        loaded.toggleSupply()
        orders.updateRoute(using: arrived, player: loaded.player, selected: army.id, showsSupply: loaded.showsSupply)
        #expect(supplyLine.path != nil)
        loaded.toggleSupply()
        orders.updateRoute(using: arrived, player: loaded.player, selected: army.id, showsSupply: loaded.showsSupply)
        #expect(supplyLine.path == nil)
        loaded.observeProvince(nil)
        try refresh(loaded, resumed)
        #expect(markers.children.allSatisfy { $0.childNode(withName: "army.selection")?.isHidden == true })
    }
}
