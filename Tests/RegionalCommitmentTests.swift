import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct RegionalCommitmentTests {
    #if DEBUG
    @Test func mapCountriesAndBothChoicesUseActualRevenue() throws {
        let scene = MapScene(size: CGSize(width: 1000, height: 700))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let world = try #require(scene.military.engine)
        let owners = Set(world.state.owners.values)
        #expect(owners.count == 49)
        for owner in owners.sorted() {
            let province = try #require(world.held(by: owner).first?.id)
            let advance = world.regionalOption(.advance, province: province, owner: owner)
            let local = world.regionalOption(.investment, province: province, owner: owner)
            #expect(advance.quote != nil || advance.issue != nil)
            #expect(local.quote == nil && local.issue?.contains("inşaat") == true)
        }
        for (key, owner) in [("sirbistan", "serbia"), ("anadolu", "ottoman"), ("misir", "ottoman")] {
            let province = try #require(world.theater.provinceIDsByKey[key])
            var start = world
            start.switchPlayer(to: owner)
            if key == "misir" {
                #expect(start.remittance(in: province)?.treasuryPercent == 40)
                let revenue = start.regionalRevenue(in: province)
                #expect(abs(revenue.treasury - revenue.produced * 0.4) < 0.000001)
            }
            _ = start.construct(.trade, in: province)
            let before = try #require(start.state.treasuries[owner]?.gold)
            let quote = try #require(start.regionalOption(.advance, province: province, owner: owner).quote)
            let work = try #require(start.regionalOption(.investment, province: province, owner: owner).quote)
            #expect(quote.dailyGold <= start.regionalRevenue(in: province).treasury * 0.4 + 0.000001)
            var central = start
            var local = start
            central.commitRegionalPriority(.advance, province: province, as: owner)
            local.commitRegionalPriority(.investment, province: province, as: owner)
            #expect(central.regionalOption(.investment, province: province, owner: owner).quote == nil)
            #expect(local.regionalOption(.advance, province: province, owner: owner).quote == nil)
            let centralNow = try #require(central.state.treasuries[owner]?.gold)
            let localNow = try #require(local.state.treasuries[owner]?.gold)
            #expect(abs(centralNow - before - quote.advance) < 0.00001 && localNow == before)
            let projected = try #require(central.treasuryProjection().cash[owner])
            #expect(central.treasuryProjection().cash[owner] == projected)
            let map = MapSessionState(scenario: .historical, center: .zero, zoom: 1, selection: nil)
            let save = GameSnapshot(map: map, turn: 1, speed: 1, startDate: Date(), military: [.historical: local.state])
            local = MilitaryEngine(theater: start.theater, saved: try #require(GameSnapshot.decode(save.encoded()).military?[.historical]))
            #expect(local.restoredFromSave)
            let alternate = try #require(owners.first { $0 != owner })
            local.switchPlayer(to: alternate)
            #expect(local.state.regionalCommitments?[province]?.owner == owner)
            #expect(local.regionalStatus(in: province, observer: alternate) == nil)
            local.switchPlayer(to: owner)
            var firstCentral = 0.0
            var firstLocal = 0.0
            for day in 1...RegionalCommitment.duration {
                central.advanceDay()
                local.advanceDay()
                #expect(central.state.treasuryDay?.reconciles == true && local.state.treasuryDay?.reconciles == true)
                if day == 1 {
                    firstCentral = try #require(central.state.treasuries[owner]?.gold)
                    firstLocal = try #require(local.state.treasuries[owner]?.gold)
                    #expect(abs(firstCentral - projected) < 0.00001)
                }
            }
            let centralEnd = try #require(central.state.treasuries[owner]?.gold)
            let localEnd = try #require(local.state.treasuries[owner]?.gold)
            #expect(abs(centralEnd - localEnd - quote.advance) < 0.00001)
            let plainDays = try #require(central.constructionProject(.trade, in: province)?.remainingDays)
            let localDays = local.constructionProject(.trade, in: province)?.remainingDays ?? 0
            #expect(plainDays - localDays == start.expectedRegionalWork(work))
            print("REGION \(key) | day 1 \(firstCentral) / \(firstLocal) | day 6 \(centralEnd) / \(localEnd) | construction \(plainDays) / \(localDays)")
            #expect(local.state.regionalOutcomes?.count == 1 && central.state.regionalOutcomes?.count == 1)
            let mature = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(local.state))
            local = MilitaryEngine(theater: start.theater, saved: mature)
            local.advanceDay()
            #expect(local.state.regionalOutcomes?.count == 1 && local.state.regionalCommitments?.isEmpty == true)
        }
    }
    #endif

    @Test func captureCancelsAndLowIncomeExplainsMissingOption() throws {
        let land = [
            MilitaryTerritory(id: 1, name: "Sınır", owner: "a", ownerName: "A", center: .zero, population: 100,
                              income: 8, terrain: .plains, fort: 0, isCapital: true),
            MilitaryTerritory(id: 2, name: "Kıyı", owner: "b", ownerName: "B", center: .zero, population: 100,
                              income: 0, terrain: .plains, fort: 0, isCapital: true)
        ]
        let theater = MilitaryTheater(era: .historical, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }), links: [1: [2], 2: [1]])
        var engine = MilitaryEngine(theater: theater)
        #expect(engine.regionalOption(.advance, province: 2, owner: "b").issue?.contains("yetersiz") == true)
        let healthy = try #require(engine.treasuryProjection().accounts["a"])
        #expect(engine.regionalAIDecision(for: "a", account: healthy, campaign: nil) == nil)
        var strainedState = engine.state
        strainedState.treasuries["a"]?.gold = 1
        var strained = MilitaryEngine(theater: theater, saved: strainedState)
        _ = strained.setWar(with: "b", declared: true)
        #expect(strained.regionalAIDecision(for: "a", account: healthy, campaign: nil)?.kind == .advance)
        engine.commitRegionalPriority(.advance, province: 1, as: "a")
        var saved = engine.state
        saved.owners[1] = "b"
        engine = MilitaryEngine(theater: theater, saved: saved)
        #expect(engine.restoredFromSave)
        #expect(engine.treasuryProjection().accounts["a"]?.regionalDeductions == 0)
        #expect(engine.treasuryProjection().accounts["b"]?.centerShare == 8)
        engine.advanceDay()
        #expect(engine.state.regionalCommitments?.isEmpty == true)
        #expect(engine.state.regionalOutcomes?.last?.text.contains("Kontrol değişti") == true)
        let report = try #require(engine.state.treasuryDay)
        #expect(report.reconciles)
        #expect(report.movements.contains { $0.title.contains("Kontrol değişti") && $0.gold == 0 })
    }
}
