import Foundation
import Testing
@testable import OttomanMap

struct StateAIEconomyTests {
    private func fixture(era: MapScenario = .historical, gold: Double = 210, income: Double = 9,
                         threatened: Bool = false, underSiege: Bool = false, damaged: Bool = true) throws -> MilitaryEngine {
        let player = era == .historical ? "ottoman" : "TUR"
        let owner = era == .historical ? "serbia" : "SRB"
        let territories = [1: player, 2: owner].map { id, power in
            MilitaryTerritory(id: id, name: power, owner: power, ownerName: power, center: .zero,
                              population: 3_000_000, income: id == 2 ? income : 14, terrain: .plains,
                              fort: 4, isCapital: true)
        }
        let theater = MilitaryTheater(era: era, territories: Dictionary(uniqueKeysWithValues: territories.map { ($0.id, $0) }),
                                      links: [1: [2], 2: [1]])
        var state = MilitaryEngine(theater: theater).state
        state.treasuries[owner] = .init(gold: gold, manpower: 1_000)
        let army = try #require(state.armies.values.first { $0.owner == owner })
        if damaged { state.armies[army.id]?.regiments[0].strength = 200 }
        if threatened || underSiege { state.wars.insert(CountryPair(player, owner)) }
        if underSiege {
            state.armies.removeValue(forKey: army.id)
            let invader = try #require(state.armies.values.first { $0.owner == player })
            state.armies[invader.id]?.province = 2
            state.sieges[2] = .init(attacker: player, progress: 1)
        }
        let engine = MilitaryEngine(theater: theater, saved: state)
        try #require(engine.restoredFromSave)
        return engine
    }

    @Test func equalBudgetsYieldInvestmentOrPaidReinforcement() throws {
        let owner = "serbia"
        var secure = try fixture()
        var threatened = try fixture(threatened: true)
        let opening = try #require(secure.state.treasuries[owner])
        #expect(opening.gold == threatened.state.treasuries[owner]?.gold)
        #expect(opening.manpower == threatened.state.treasuries[owner]?.manpower)
        #expect(secure.upkeep(owner) == 2.4 && secure.regionalRevenue(in: 2).treasury == 9)
        secure.advanceDay(aiPolicy: .economy)
        threatened.advanceDay(aiPolicy: .economy)
        let invested = try #require(secure.state.treasuries[owner])
        let defended = try #require(threatened.state.treasuries[owner])
        #expect(abs(invested.gold - 136.6) < 0.000001 && invested.manpower == 1_020)
        #expect(abs(defended.gold - 190.2) < 0.000001 && defended.manpower == 720)
        #expect(secure.constructionProject(.tax, in: 2)?.remainingDays == 8)
        #expect(secure.buildingLevels(in: 2).isEmpty && secure.regionalRevenue(in: 2).treasury == 9)
        #expect(threatened.constructionProject(.tax, in: 2) == nil)
        #expect(threatened.state.armies.values.first { $0.owner == owner }?.strength == 1_000)
        #expect(threatened.upkeep(owner) == 2.4 && threatened.regionalRevenue(in: 2).treasury == 9)
        #expect(secure.state.treasuryDay == threatened.state.treasuryDay)
        print("AI safe: \(opening.gold)/\(opening.manpower) -> \(invested.gold)/\(invested.manpower), upkeep 2.4 -> 2.4, revenue 9")
        print("AI threatened: \(opening.gold)/\(opening.manpower) -> \(defended.gold)/\(defended.manpower), upkeep 2.4 -> 2.4, revenue 9")

        let save = GameSnapshot(map: .init(scenario: .historical, center: .zero, zoom: 1, selection: nil), turn: 2,
                                speed: 1, startDate: Date(timeIntervalSince1970: 0),
                                military: [.historical: secure.state])
        let decoded = try GameSnapshot.decode(save.encoded())
        var restored = MilitaryEngine(theater: secure.theater, saved: decoded.military?[.historical])
        #expect(restored.restoredFromSave)
        restored.evaluateStates(campaign: nil, policy: .economy)
        #expect(restored.state.treasuries[owner]?.gold == invested.gold)
        for _ in 2...8 {
            secure.advanceDay(aiPolicy: .economy)
            restored.advanceDay(aiPolicy: .economy)
        }
        #expect(restored.state.treasuries[owner]?.gold == secure.state.treasuries[owner]?.gold)
        #expect(restored.state.stateAI == secure.state.stateAI)
        #expect(secure.constructionProject(.tax, in: 2)?.remainingDays == 1)
        let beforeCompletion = try #require(secure.state.treasuries[owner]?.gold)
        secure.advanceDay(aiPolicy: .economy)
        let atCompletion = try #require(secure.state.treasuries[owner]?.gold)
        #expect(secure.buildingLevels(in: 2)[.tax] == 1)
        #expect(abs(atCompletion - beforeCompletion - 6.6) < 0.000001)
        secure.advanceDay(aiPolicy: .economy)
        let firstCollection = try #require(secure.state.treasuries[owner]?.gold)
        #expect(abs(firstCollection - atCompletion - 8.6) < 0.000001)
        print("AI house: day 9 collection \(atCompletion - beforeCompletion), day 10 collection \(firstCollection - atCompletion)")
    }

    @Test func keepsCashWhenPoorBesiegedOrUnableToFundTheArmy() throws {
        for (gold, income, siege, days) in [(-30.0, 9.0, false, 1), (210, 9, true, 8), (210, 0, false, 15)] {
            var engine = try fixture(gold: gold, income: income, threatened: true, underSiege: siege)
            let initial = engine.regimentCount("serbia")
            for _ in 0..<days { engine.advanceDay(aiPolicy: .economy) }
            #expect(engine.regimentCount("serbia") == initial)
            if income > 0 {
                #expect(engine.state.construction?[2] == nil)
                if gold < 0 && !siege {
                    #expect(engine.state.regionalCommitments?[2]?.kind == .advance)
                    #expect(engine.state.stateAI?["serbia"]?.lastOrderDay == 1)
                } else {
                    #expect(engine.state.regionalCommitments?[2] == nil)
                    #expect(engine.state.stateAI?["serbia"]?.lastOrderDay == nil)
                }
            }
            if siege { #expect(engine.state.sieges[2] != nil) }
            print("AI constraint (gold \(gold), siege \(siege), income \(income)): day \(days) cash \(engine.state.treasuries["serbia"]?.gold ?? 0), regiments \(initial) -> \(engine.regimentCount("serbia"))")
        }
    }

    @Test func modernRecruitmentPaysItsOwnUpkeepAndRespectsSmallStateTarget() throws {
        var engine = try fixture(era: .modern, threatened: true, damaged: false)
        engine.advanceDay(aiPolicy: .economy)
        let army = try #require(engine.state.armies.values.first { $0.owner == "SRB" })
        #expect(army.regiments.count == 3 && army.regiments.last?.kind == .infantry)
        #expect(abs(engine.upkeep("SRB") - 6.3) < 0.000001)
        #expect(engine.dailyBalance(for: "SRB") > 0)
        #expect(abs((engine.state.treasuries["SRB"]?.gold ?? 0) - 157.4) < 0.000001)
        for _ in 2...15 { engine.advanceDay(aiPolicy: .economy) }
        #expect(engine.regimentCount("SRB") == 3)
        #expect(engine.state.finance == nil)
    }
}
