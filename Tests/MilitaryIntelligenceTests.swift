import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct MilitaryIntelligenceTests {
    @Test func reportsFollowObserversAndSurviveSaveAndLossOfContact() throws {
        let land: [MilitaryTerritory] = (1...4).map { (id: Int) -> MilitaryTerritory in
            let owner = id == 1 ? "a" : id == 3 ? "c" : "b"
            return MilitaryTerritory(id: id, name: "Vilayet \(id)", owner: owner, ownerName: owner,
                                     center: .zero, population: 1000, income: 5, terrain: .plains, fort: 2,
                                     isCapital: id != 4)
        }
        let theater = MilitaryTheater(era: .historical, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }),
                                      links: [1: [3], 2: [4], 3: [1, 4], 4: [2, 3]], provinceIDsByKey: ["test": 3])
        var engine = MilitaryEngine(theater: theater)
        let scout = try #require(engine.state.armies.values.first { $0.owner == "a" }?.id)
        let enemy = try #require(engine.state.armies.values.first { $0.owner == "c" }?.id)
        #expect(engine.observations(for: "a").isEmpty)
        let engineOrderedScout = engine.orderScout(army: scout, target: 3, campaign: nil)
        #expect(engineOrderedScout)
        #expect(engine.order(scout, to: 3) == .rejected("Ordu keşifle meşgul."))
        engine.advanceDay()
        #expect(engine.hasScout(scout) && engine.observations(for: "a").isEmpty)
        let pending = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(engine.state))
        engine = MilitaryEngine(theater: theater, saved: pending)
        #expect(engine.restoredFromSave && engine.hasScout(scout))
        let before = engine
        engine.advanceDay()
        let first = try #require(engine.observations(for: "a").first)
        #expect(first.province == 3 && first.day == 2 && first.source == .scouting && first.strength == 1000)
        #expect(engine.observations(for: "b").isEmpty)
        #expect(DispatchNotice.issued(between: before, and: engine).contains { $0.provinceKey == "test" && $0.day == 2 })

        engine.switchPlayer(to: "c")
        _ = engine.setWar(with: "b", declared: true)
        guard case let .accepted(days) = engine.order(enemy, to: 4) else {
            Issue.record("Düşman yürüyüşü başlatılamadı")
            return
        }
        for _ in 0..<days { engine.advanceDay() }
        #expect(engine.observations(for: "a") == [first])
        let second = try #require(engine.observations(for: "b").first)
        #expect(second.id == first.id && second.province == 4 && second.day > first.day && second.source == .contact)
        engine.switchPlayer(to: "b")
        #expect(engine.observations(for: engine.state.player) == [second])

        var lost = engine.state
        lost.armies.removeValue(forKey: enemy)
        let snapshot = GameSnapshot(map: .init(scenario: .historical, center: .zero, zoom: 1, selection: nil),
                                    turn: lost.day + 1, speed: 1, startDate: Date(), military: [.historical: lost])
        let saved = try #require(GameSnapshot.decode(snapshot.encoded()).military?[.historical])
        var loaded = MilitaryEngine(theater: theater, saved: saved)
        #expect(loaded.restoredFromSave && loaded.observations(for: "a") == [first])
        loaded.advanceDay()
        #expect(loaded.observations(for: "b").isEmpty && loaded.observations(for: "a") == [first])
        loaded.switchPlayer(to: "a")
        let loadedOrderedScout = loaded.orderScout(army: scout, target: 3, campaign: nil)
        #expect(loadedOrderedScout)
        loaded.advanceDay()
        loaded.advanceDay()
        #expect(loaded.observations(for: "a").isEmpty)
        #expect(loaded.state.intelligence?["a"]?.provinces[3]?.source == .scouting)
        #expect(loaded.state.scoutNotices?.first?.body.contains("Yabancı ordu görülmedi") == true)

        let modern = MilitaryEngine(theater: MilitaryTheater(era: .modern, territories: theater.territories, links: theater.links))
        #expect(modern.state.intelligence == nil && modern.state.scouts == nil)
    }
}
