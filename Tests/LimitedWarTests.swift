import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct LimitedWarTests {
    private func fixture() -> MilitaryEngine {
        let land: [MilitaryTerritory] = (1...4).map { (id: Int) -> MilitaryTerritory in
            let owner = id == 1 ? "small" : id == 4 ? "east" : "large"
            return MilitaryTerritory(id: id, name: "Vilayet \(id)", owner: owner, ownerName: owner,
                                     center: .zero, population: id == 1 ? 1000 : 12_000_000,
                                     income: 10, terrain: .plains, fort: 1, isCapital: id != 3)
        }
        return MilitaryEngine(theater: MilitaryTheater(era: .historical, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }),
                                                       links: [1: [2, 4], 2: [1, 3], 3: [2], 4: [1]]))
    }

    @Test func defenseChangesTheAnswerAndPeaceOnlyClosesOneFront() throws {
        var engine = fixture()
        engine.switchPlayer(to: "small")
        let defense = try #require(engine.limitedGoals(as: "small", against: "large").first { $0.kind == .defend })
        let eastern = try #require(engine.limitedGoals(as: "small", against: "east").first { $0.kind == .defend })
        _ = engine.setWar(with: "large", declared: true, goal: defense)
        _ = engine.setWar(with: "east", declared: true, goal: eastern)
        let westArmy = try #require(engine.state.armies.values.first { $0.owner == "large" }?.id)
        let eastArmy = try #require(engine.state.armies.values.first { $0.owner == "east" }?.id)
        _ = engine.order(westArmy, to: 1, as: "large")
        _ = engine.order(eastArmy, to: 1, as: "east")
        var pending = engine
        let first = pending.proposePeace(from: "large", to: "small", reason: .pursuing)
        let duplicate = pending.proposePeace(from: "large", to: "small", reason: .pursuing)
        #expect(first != nil && duplicate == nil)
        #expect(pending.peaceProposalIssue(with: "large", campaign: nil)?.contains("yanıt bekleyen") == true)
        var early = engine
        let rejected = early.negotiatePeace(with: "large", campaign: nil)
        #expect(rejected.contains("Barış reddedildi") && early.hostile("small", "large"))
        #expect(early.peaceProposalIssue(with: "large", campaign: nil)?.contains("bekle") == true)
        // Withdraw both attack orders so this branch represents a successfully held front.
        var saved = engine.state
        saved.armies[westArmy]?.movement = nil
        saved.armies[eastArmy]?.movement = nil
        engine = MilitaryEngine(theater: engine.theater, saved: saved)
        for _ in 0..<LimitedWarGoal.duration { engine.advanceDay() }
        #expect(engine.limitedGoal(as: "small", against: "large")?.achieved == true)
        #expect(engine.limitedGoal(as: "small", against: "east")?.achieved == true)
        let encoded = try JSONEncoder().encode(engine.state)
        let reload = try JSONDecoder().decode(MilitaryState.self, from: encoded)
        engine = MilitaryEngine(theater: engine.theater, saved: reload)
        #expect(engine.restoredFromSave)
        _ = engine.order(westArmy, to: 1, as: "large")
        _ = engine.order(eastArmy, to: 1, as: "east")
        let accepted = engine.negotiatePeace(with: "large", campaign: nil)
        #expect(accepted.contains("Barış kabul edildi") && accepted.contains("üç gün"))
        #expect(!engine.hostile("small", "large") && engine.hostile("small", "east"))
        #expect(engine.state.armies[westArmy]?.movement == nil && engine.state.armies[eastArmy]?.movement != nil)
        #expect(engine.warRestriction(as: "small", against: "large", campaign: nil)?.contains("Ateşkes") == true)
        #expect(engine.peaceProposalIssue(with: "large", campaign: nil) != nil)
        print(rejected)
        print(accepted)
        #expect(engine.order(westArmy, to: 1, as: "large") == .rejected("Geçerli rota yok. Dost veya savaş hâlindeki bölgeyi seç."))
    }

    @Test func captureMustBeHeldAndCannotBeChanged() throws {
        var engine = fixture()
        engine.switchPlayer(to: "large")
        let goal = try #require(engine.limitedGoals(as: "large", against: "small").first { $0.kind == .capture })
        _ = engine.setWar(with: "small", declared: true, goal: goal)
        let defense = try #require(engine.limitedGoals(as: "large", against: "small").first { $0.kind == .defend })
        let changed = engine.chooseLimitedGoal(defense, as: "large", against: "small")
        #expect(!changed)
        var saved = engine.state
        saved.owners[goal.province] = "large"
        engine = MilitaryEngine(theater: engine.theater, saved: saved)
        engine.advanceDay()
        #expect(engine.limitedGoal(as: "large", against: "small")?.heldDays == 0)
        saved = engine.state
        saved.armies = saved.armies.filter { $0.value.owner != "small" }
        saved.sieges.removeValue(forKey: goal.province)
        engine = MilitaryEngine(theater: engine.theater, saved: saved)
        engine.advanceDay()
        #expect(engine.limitedGoal(as: "large", against: "small")?.heldDays == 1)
        saved = engine.state
        saved.owners[goal.province] = "small"
        engine = MilitaryEngine(theater: engine.theater, saved: saved)
        engine.advanceDay()
        #expect(engine.limitedGoal(as: "large", against: "small")?.heldDays == 0)
    }
}
