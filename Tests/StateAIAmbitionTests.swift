import Foundation
import Testing
@testable import OttomanMap

@MainActor @Suite(.serialized)
struct StateAIAmbitionTests {
    private func opening(player: String) throws -> MilitaryEngine {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        try #require(engine.state.treasuries[player] != nil)
        engine.switchPlayer(to: player)
        return engine
    }

    private func advance(_ engine: inout MilitaryEngine, trace: StateAI.TraceSink? = nil) {
        engine.advanceDay(aiPolicy: .economy, diplomacy: true, warAI: true, distributedAI: true,
                          ambitions: true, trace: trace)
    }

    @Test func everyClaimNamesARealCountryAndProvince() throws {
        let engine = try opening(player: "swiss")
        #expect(!StateAI.Ambition.historical.isEmpty)
        for (owner, ambition) in StateAI.Ambition.historical {
            #expect(engine.state.treasuries[owner] != nil, "\(owner)")
            for (other, provinces) in ambition.claims {
                #expect(engine.state.treasuries[other] != nil, "\(owner) → \(other)")
                for key in provinces {
                    #expect(engine.theater.provinceIDsByKey[key] != nil, "\(owner) → \(key)")
                }
            }
        }
    }

    @Test func theWorldStaysBusyForAYear() throws {
        var engine = try opening(player: "swiss")
        let startOwners = engine.state.owners
        var declared: [String] = []
        var attackers = Set<String>()
        var recruits = 0
        var projects = 0
        var peaces = 0
        var mostWars = 0
        for _ in 1...365 {
            let before = engine.state.wars
            advance(&engine) { action in
                if action.kind == .recruit { recruits += 1 }
                if action.kind == .building { projects += 1 }
            }
            for pair in engine.state.wars.subtracting(before) {
                let plan = engine.relationRecord(pair).warPlan
                let attacker = plan?.attacker ?? pair.first
                attackers.insert(attacker)
                declared.append("g\(engine.state.day) \(attacker) → \(attacker == pair.first ? pair.second : pair.first)")
            }
            peaces += before.subtracting(engine.state.wars).count
            mostWars = max(mostWars, engine.state.wars.count)
        }
        let provinces = engine.state.owners.filter { startOwners[$0.key] != $0.value }.count
        let cities = (engine.state.cityOwners ?? [:]).filter { id, owner in
            engine.theater.province(forCity: id).flatMap { startOwners[$0] } != owner
        }.count
        let regiments = engine.state.armies.values.reduce(0) { $0 + $1.regiments.count }
        let gold = engine.state.treasuries.filter { ["ottoman", "russia", "britain", "france"].contains($0.key) }
            .map { "\($0.key)=\(Int($0.value.gold))" }.sorted()
        print("AMBITION wars=\(declared.count) peaces=\(peaces) mostAtOnce=\(mostWars) provinces=\(provinces) cities=\(cities) recruits=\(recruits) regiments=\(regiments) projects=\(projects) gold=\(gold)")
        for line in declared { print("AMBITION \(line)") }
        #expect(declared.count >= 8)
        #expect(attackers.count >= 5)
        #expect(peaces >= 5)
        #expect(mostWars <= StateAI.AmbitionRules.maximumWars + 2)
        #expect(cities + provinces >= 3)
        #expect(recruits >= 80)
    }

    @Test func playerGetsAPreparationPeriodAndReplaysMatch() throws {
        var first = try opening(player: "ottoman")
        var second = first
        for day in 1...150 {
            advance(&first)
            advance(&second)
            if day < StateAI.AmbitionRules.playerGrace {
                let attacked = first.state.wars.contains { pair in
                    (pair.first == "ottoman" || pair.second == "ottoman")
                        && first.relationRecord(pair).warPlan?.objective == .ambition
                }
                #expect(!attacked, "gün \(day)")
            }
        }
        #expect(first.state.wars == second.state.wars)
        #expect(first.state.owners == second.state.owners)
        #expect(first.state.treasuries.mapValues(\.gold) == second.state.treasuries.mapValues(\.gold))
    }
}
