import Foundation
import Testing
@testable import OttomanMap

struct CityWarfareTests {
    private func theater(_ terrain: MilitaryTerrain = .plains) -> MilitaryTheater {
        let rumeli = MilitaryTerritory(id: 1, name: "Rumeli", owner: "ottoman", ownerName: "Osmanlı",
                                      center: .zero, population: 1000, income: 20, terrain: terrain, fort: 0, isCapital: true)
        let neighbor = MilitaryTerritory(id: 2, name: "Karadağ", owner: "montenegro", ownerName: "Karadağ",
                                         center: .init(x: -20, y: 0), population: 1000, income: 5, terrain: .mountains, fort: 0, isCapital: true)
        return .init(era: .historical, territories: [1: rumeli, 2: neighbor], links: [1: [2], 2: [1]],
                     provinceIDsByKey: ["osmanli-rumeli": 1, "karadag": 2])
    }

    @Test func fortLevelsAndLocalCaptureConserveTax() throws {
        let theater = theater()
        let edirne = "city-0010"
        let filibe = "city-0011"
        let third = try #require(theater.cities(in: 1).first { ![edirne, filibe].contains($0.id) })
        var durations: [Int] = []
        for level in 1...3 {
            var engine = MilitaryEngine(theater: theater)
            engine.state.armies = [1: .init(id: 1, owner: "montenegro", province: 1,
                                          regiments: [.init(.regular), .init(.siegeGun)], stationCity: edirne)]
            engine.state.armies[1]?.regiments[1].strength = 213
            engine.state.wars = [.init("ottoman", "montenegro")]
            engine.state.cityForts = [edirne: level]
            let before = engine.treasuryProjection().accounts
            for day in 1...30 {
                engine.resolveCitySieges(coverage: [1: 1])
                if engine.cityOwner(edirne) == "montenegro" {
                    durations.append(day)
                    break
                }
            }
            #expect(engine.cityOwner(edirne) == "montenegro")
            #expect(engine.cityOwner(filibe) == "ottoman" && engine.cityOwner(third.id) == "ottoman")
            #expect(engine.cityFortLevel(edirne) == level && engine.state.citySieges?[edirne] == nil)
            #expect(engine.recruitmentQuote(.redif, cityID: edirne).issue != nil)
            #expect(engine.recruitmentQuote(.redif, cityID: filibe).issue == nil)
            #expect(engine.constructionIssue(.trade, in: 1, cityID: edirne) != nil)
            #expect(engine.constructionIssue(.trade, in: 1, cityID: filibe) == nil)
            let after = engine.treasuryProjection().accounts
            let beforeTotal = before.values.reduce(0.0) { $0 + $1.centerShare }
            let afterTotal = after.values.reduce(0.0) { $0 + $1.centerShare }
            // Karadağ (kendi geliri 5) Edirne'nin vergi payını (427 şehirlik bölgelerde ≈ 0,87) işgal asayişi oranında alır:
            // yabancı yönetim, farklı inanç ve savaş → asayiş 28 → %78 (Stability.swift). Kalanı savaşta kaybolur.
            let calm = engine.occupiedCityIncomeFactor(edirne, controller: "montenegro")
            #expect(abs(calm - 0.78) < 1e-9)
            let gained = (after["montenegro"]?.centerShare ?? 0) - (before["montenegro"]?.centerShare ?? 0)
            #expect(abs(gained - 0.8696 * calm) < 0.001)
            #expect(abs((beforeTotal - afterTotal) - gained / calm * (1 - calm)) < 0.00001)
        }
        #expect(durations == [6, 9, 12])
        var infantry = MilitaryEngine(theater: theater)
        infantry.state.armies = [1: .init(id: 1, owner: "montenegro", province: 1,
                                         regiments: [.init(.regular)], stationCity: edirne)]
        infantry.state.wars = [.init("ottoman", "montenegro")]
        var withoutArtillery = 0
        for day in 1...30 {
            infantry.resolveCitySieges(coverage: [1: 1])
            if infantry.cityOwner(edirne) == "montenegro" { withoutArtillery = day; break }
        }
        #expect(withoutArtillery == 13)
        print("Edirne fort durations: \(durations) with artillery, \(withoutArtillery) without at level 1.")
    }

    @Test func twoSiegesAndReliefRemainIndependentAfterReload() throws {
        let map = theater()
        let edirne = "city-0010", filibe = "city-0011"
        var engine = MilitaryEngine(theater: map)
        var weak = Regiment(.redif)
        weak.strength = 3
        engine.state.armies = [
            1: .init(id: 1, owner: "montenegro", province: 1, regiments: [weak], stationCity: edirne),
            2: .init(id: 2, owner: "montenegro", province: 1, regiments: [.init(.regular)], stationCity: filibe)
        ]
        engine.state.nextArmy = 3
        engine.state.wars = [.init("ottoman", "montenegro")]
        engine.resolveCitySieges(coverage: [1: 1, 2: 1])
        #expect(engine.state.citySieges?.count == 2)
        engine.state.armies[3] = .init(id: 3, owner: "ottoman", province: 1,
            regiments: [.init(.guardInfantry), .init(.guardInfantry)], stationCity: edirne)
        engine.state.nextArmy = 4
        let saved = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(engine.state))
        var reloaded = MilitaryEngine(theater: map, saved: saved)
        let previous = try #require(engine.state.citySieges?[filibe]?.progress)
        engine.resolveCitySieges(coverage: [1: 1, 2: 1])
        reloaded.resolveCitySieges(coverage: [1: 1, 2: 1])
        #expect(engine.state.citySieges?[edirne] == nil)
        #expect(engine.state.cityBattles?[edirne]?.winner == "ottoman")
        #expect(engine.state.citySieges?[filibe]?.progress == previous + 8)
        #expect(engine.state.citySieges?[filibe]?.progress == reloaded.state.citySieges?[filibe]?.progress)
    }

    @Test func cityMarchChecksPeaceAndWater() throws {
        var engine = MilitaryEngine(theater: theater())
        engine.switchPlayer(to: "montenegro")
        let attacker = try #require(engine.state.armies.values.first { $0.owner == "montenegro" })
        let edirne = "city-0010"
        #expect(engine.cityMarchPlan(attacker, to: edirne) == nil)
        engine.state.wars = [.init("ottoman", "montenegro")]
        let order = engine.orderCity(attacker.id, to: edirne)
        guard case .accepted = order else {
            Issue.record("Açık kara bağlantısı reddedildi")
            return
        }
        engine.state.wars = []
        engine.advanceDay()
        #expect(engine.state.armies[attacker.id]?.cityMarch == nil && engine.cityOwner(edirne) == "ottoman")
        var local = MilitaryEngine(theater: theater())
        let army = try #require(local.state.armies.values.first { $0.owner == "ottoman" })
        local.state.armies[army.id]?.stationCity = edirne
        let stationed = try #require(local.state.armies[army.id])
        #expect(local.cityMarchPlan(stationed, to: "city-0029") == nil)
    }

    @MainActor @Test func siegeDayMatchesAtOneAndThreeSpeed() async throws {
        let map = theater()
        let city = "city-0010"
        var fixture = MilitaryEngine(theater: map).state
        fixture.armies = [1: .init(id: 1, owner: "montenegro", province: 1,
                                regiments: [.init(.regular), .init(.siegeGun)], stationCity: city)]
        fixture.nextArmy = 2
        fixture.wars = [.init("ottoman", "montenegro")]
        var states: [MilitaryState] = []
        for speed in [1, 3] {
            let controller = MilitaryController(restored: [.historical: fixture], confirmedEras: [.historical])
            controller.activate(.historical) { map }
            let clock = StrategyClock(scenario: .historical, secondsPerDay: 1)
            if speed == 3 { clock.cycleSpeed(); clock.cycleSpeed() }
            clock.resolveDay = { controller.advanceDay(while: $0, completion: $1) }
            clock.playing = true
            for _ in 0..<100 where controller.day < 8 {
                let day = controller.day
                clock.tick()
                if clock.dayProgress == 1 {
                    for _ in 0..<250 where controller.day == day { try await Task.sleep(nanoseconds: 1_000_000) }
                }
            }
            #expect(controller.day == 8)
            states.append(try #require(controller.engine?.state))
        }
        #expect(states[0].cityOwners == states[1].cityOwners)
        #expect(states[0].citySieges?[city]?.progress == states[1].citySieges?[city]?.progress)
        #expect(states[0].treasuries["ottoman"]?.gold == states[1].treasuries["ottoman"]?.gold)
    }

    @Test func unfortifiedCityAndUpgradePause() {
        let edirne = "city-0010"
        #expect(CityFortBalance.baselineLevel(terrain: .plains, glacial: true) == 0)
        let coast = "city-0077"
        let desertMap = theater(.desert)
        let local = MilitaryTheater(era: .historical, territories: desertMap.territories, links: desertMap.links,
                                    provinceIDsByKey: ["trablusgarp-ana": 1, "karadag": 2])
        var desert = MilitaryEngine(theater: local)
        #expect(desert.cityFortLevel(coast) == 0)
        #expect(desert.fortUpgradeIssue(coast, owner: "ottoman") != nil)
        desert.state.armies = [1: .init(id: 1, owner: "montenegro", province: 1,
                                      regiments: [.init(.regular)], stationCity: coast)]
        desert.state.wars = [.init("ottoman", "montenegro")]
        desert.resolveCitySieges(coverage: [1: 1])
        #expect(desert.cityOwner(coast) == "montenegro")
        var engine = MilitaryEngine(theater: theater())
        _ = engine.upgradeCityFort(edirne)
        let balance = engine.state.treasuries["ottoman"]?.gold
        _ = engine.upgradeCityFort(edirne)
        #expect(engine.state.treasuries["ottoman"]?.gold == balance)
        engine.state.citySieges = [edirne: .init(attacker: "montenegro", progress: 4)]
        engine.advanceCityForts()
        #expect(engine.state.cityFortProjects?[edirne]?.remaining == 10)
        engine.state.citySieges = nil
        for _ in 0..<10 { engine.advanceCityForts() }
        #expect(engine.cityFortLevel(edirne) == 2)
    }
}
