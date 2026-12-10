import CoreGraphics
import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct ArmySupplyTests {
    #if DEBUG
    @Test func allHistoricalStarts() throws {
        let scene = MapScene(size: CGSize(width: 1000, height: 700))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let engine = try #require(scene.military.engine)
        let owners = Set(engine.state.owners.values)
        let sourceURL = try #require(Bundle.module.url(forResource: "scenario_1877", withExtension: "json"))
        let catalog = try JSONDecoder().decode(HistoricalMap.Source.self, from: Data(contentsOf: sourceURL))
        #expect(owners == Set(catalog.powers.map(\.id)))
        #expect(owners.count == 49)
        #expect(Set(engine.state.intelligence?.keys.map { $0 } ?? []) == owners)
        #expect(owners.allSatisfy { engine.observations(for: $0).isEmpty })
        #expect(engine.theater.territories.count == 67)
        for owner in owners {
            let army = try #require(engine.state.armies.values.first { $0.owner == owner })
            let report = try #require(engine.supply(for: owner)[army.id])
            #expect(report.route == [army.province])
            #expect(engine.state.owners[army.province] == owner)
            #expect(report.demand > 0 && report.received == report.demand)
            let controller = MilitaryController()
            controller.activate(.historical) { engine.theater }
            controller.observeProvince(army.province)
            #expect(controller.confirmCountry() && controller.player == owner)
        }
        for owner in owners {
            #expect(engine.limitedGoals(as: owner, against: owner).isEmpty)
            let friendly = Set(engine.held(by: owner).map(\.id))
            for other in owners where other != owner {
                let enemy = Set(engine.held(by: other).map(\.id))
                let expectedAttack = enemy.filter { !(engine.theater.links[$0] ?? []).isDisjoint(with: friendly) }
                let expectedDefense = friendly.filter { !(engine.theater.links[$0] ?? []).isDisjoint(with: enemy) }
                let options = engine.limitedGoals(as: owner, against: other)
                #expect(Set(options.filter { $0.kind == .capture }.map(\.province)) == expectedAttack)
                #expect(Set(options.filter { $0.kind == .defend }.map(\.province)) == expectedDefense)
                #expect(engine.peaceProposalIssue(with: other, campaign: nil) != nil)
            }
        }
        let oldURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("GraphicsBaseline/AI/historical-day120.json")
        let old = try #require(GameSnapshot.decode(Data(contentsOf: oldURL)).military?[.historical])
        let migrated = MilitaryEngine(theater: engine.theater, saved: old)
        #expect(migrated.restoredFromSave && migrated.state.day == 120)
        #expect(Set(migrated.state.intelligence?.keys.map { $0 } ?? []) == owners)
        #expect(old.owners.allSatisfy { migrated.state.owners[$0.key] == $0.value } && migrated.state.player == old.player)
        #expect(migrated.state.armies.values.allSatisfy { $0.supplyStock == 5 * $0.supplyDemand })
        let ottoman = try #require(engine.state.armies.values.first { $0.owner == "ottoman" })
        let anatolia = try #require(engine.theater.provinceIDsByKey["anadolu"])
        #expect(engine.supply(for: "ottoman", moving: ottoman.id, to: anatolia)[ottoman.id]?.route.last == anatolia)
        let serbia = try #require(engine.state.armies.values.first { $0.owner == "serbia" })
        #expect(engine.supply(for: "serbia")[serbia.id]?.demand == 10)
        let rumeli = try #require(engine.theater.provinceIDsByKey["osmanli-rumeli"])
        var reconnaissance = engine
        reconnaissance.switchPlayer(to: "serbia")
        let reconnaissanceOrderedScout = reconnaissance.orderScout(army: serbia.id, target: rumeli, campaign: nil)
        #expect(reconnaissanceOrderedScout)
        reconnaissance.advanceDay()
        reconnaissance.advanceDay()
        let rumeliReport = try #require(reconnaissance.observations(for: "serbia", in: rumeli).first)
        #expect(rumeliReport.id == ottoman.id && rumeliReport.strength == 1700 && rumeliReport.day == 2)
        let british = try #require(engine.state.armies.values.first { $0.owner == "britain" })
        let canada = try #require(engine.theater.provinceIDsByKey["kanada"])
        #expect(engine.supply(for: "britain", moving: british.id, to: canada)[british.id]?.route.isEmpty == true)
    }

    #endif

    @Test func allocationInterruptionRecoveryAndClock() throws {
        let land: [MilitaryTerritory] = (1...4).map { (id: Int) -> MilitaryTerritory in
            MilitaryTerritory(id: id, name: String(id), owner: id == 4 ? "b" : "a", ownerName: String(id),
                              center: .zero, population: 1000, income: 5, terrain: .plains, fort: 1, isCapital: id == 1)
        }
        let theater = MilitaryTheater(era: .historical, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }),
                                      links: [1: [2], 2: [1, 3], 3: [2, 4], 4: [3]])
        let fresh = MilitaryEngine(theater: theater)
        var saved = fresh.state
        saved.armies[1]?.regiments = Array(repeating: Regiment(.regular), count: 6)
        saved.armies[1]?.province = 3
        saved.armies[1]?.supplyStock = nil
        saved.supplyCenters = nil
        let map = MapSessionState(scenario: .historical, center: .zero, zoom: 1, selection: nil)
        let snapshot = GameSnapshot(map: map, turn: 1, speed: 1, startDate: Date(), military: [.historical: saved])
        let legacy = try #require(GameSnapshot.decode(snapshot.encoded()).military?[.historical])
        let whole = MilitaryEngine(theater: theater, saved: legacy)
        #expect(whole.restoredFromSave)
        let full = try #require(whole.supply(for: "a")[1])
        let fieldArmy = try #require(whole.state.armies[1])
        #expect(whole.criticalProvinces(for: fieldArmy, report: full) == [2])
        #expect(full.route == [1, 2, 3] && full.received == 20 && full.stock == 150)

        saved.armies[1]?.regiments.removeLast(3)
        saved.armies[3] = MilitaryArmy(id: 3, owner: "a", province: 1, regiments: Array(repeating: Regiment(.regular), count: 3))
        saved.nextArmy = 4
        let split = MilitaryEngine(theater: theater, saved: saved)
        #expect(split.supply(for: "a").values.map(\.received).sorted() == [10, 10])
        var swapped = split.state
        swapped.armies = Dictionary(uniqueKeysWithValues: swapped.armies.sorted { $0.key > $1.key }.map { ($0.key, $0.value) })
        var swappedEngine = MilitaryEngine(theater: theater, saved: swapped)
        var orderedEngine = split
        swappedEngine.advanceDay()
        orderedEngine.advanceDay()
        #expect(swappedEngine.state.armies.mapValues(\.supplyStock) == orderedEngine.state.armies.mapValues(\.supplyStock))
        saved = split.state
        saved.owners[2] = "b"
        let isolated = MilitaryEngine(theater: theater, saved: saved)
        let cut = try #require(isolated.supply(for: "a")[1])
        #expect(cut.route.isEmpty && cut.remainingDays == 5)
        func afterSixDays(speed: Int) -> MilitaryEngine {
            var engine = isolated
            let clock = StrategyClock(scenario: .historical)
            while clock.speed < speed { clock.cycleSpeed() }
            clock.resolveDay = { _, finish in engine.advanceDay(); finish(true) }
            clock.playing = true
            while clock.turn <= 6 { clock.tick() }
            return engine
        }
        let slow = afterSixDays(speed: 1)
        let fast = afterSixDays(speed: 3)
        #expect(slow.state.day == fast.state.day && slow.state.day == 6)
        #expect(slow.state.armies.mapValues(\.supplyStock) == fast.state.armies.mapValues(\.supplyStock))
        #expect(slow.supply(for: "a")[1]?.coverage == 0)
        var damaged = slow.state
        damaged.armies[1]?.regiments[0].strength = 200
        let hungry = MilitaryEngine(theater: theater, saved: damaged)
        #expect(hungry.reinforcementPlan(1, as: "a")?.soldiers == 0)
        damaged.armies[1]?.supplyStock = 60
        let provisioned = MilitaryEngine(theater: theater, saved: damaged)
        #expect((provisioned.reinforcementPlan(1, as: "a")?.soldiers ?? 0) > 0)
        damaged.owners[3] = "b"
        damaged.wars.insert(CountryPair("a", "b"))
        var supportedSiege = MilitaryEngine(theater: theater, saved: damaged)
        damaged.armies[1]?.supplyStock = 0
        var hungrySiege = MilitaryEngine(theater: theater, saved: damaged)
        supportedSiege.advanceDay()
        hungrySiege.advanceDay()
        let supportedProgress = try #require(supportedSiege.state.sieges[3]?.progress)
        let hungryProgress = try #require(hungrySiege.state.sieges[3]?.progress)
        #expect(hungryProgress < supportedProgress)
        var switched = slow
        switched.switchPlayer(to: "b")
        var aiSave = switched.state
        aiSave.wars.insert(CountryPair("a", "b"))
        aiSave.armies[1]?.movement = ArmyMovement(destination: 2, days: 2, remaining: 2, route: [])
        var ai = MilitaryEngine(theater: theater, saved: aiSave)
        var actions: [StateAI.Action] = []
        ai.advanceDay(warAI: true, trace: { actions.append($0) })
        #expect(ai.state.armies[1]?.movement == nil)
        #expect(actions.contains { $0.owner == "a" && $0.kind == .supplyHold && $0.province == 2 })
        saved = slow.state
        saved.owners[2] = "a"
        saved.armies.removeValue(forKey: 3)
        var restored = MilitaryEngine(theater: theater, saved: saved)
        let open = try #require(restored.supply(for: "a")[1])
        #expect(open.route == [1, 2, 3] && open.dailyChange == 5)
        restored.advanceDay()
        #expect(restored.state.armies[1]?.supplyStock == 5)
    }
}
