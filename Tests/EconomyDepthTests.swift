#if DEBUG
import Foundation
import Testing
@testable import OttomanMap

/// Bina kimlikleri: azalan getiri, ticaretin savaş ve dostlukla değişmesi, atölye indirimi, kışla alay sınırı.
@MainActor
struct EconomyDepthTests {
    private func world(neighbor: Bool = true) -> MilitaryTheater {
        let land = MilitaryTerritory(id: 1, name: "Rumeli", owner: "ottoman", ownerName: "Osmanlı",
            center: MapProjection.point(longitude: 26.56, latitude: 41.68),
            population: 100, income: 8, terrain: .plains, fort: 2, isCapital: true)
        let other = MilitaryTerritory(id: 2, name: "Sınır", owner: "serbia", ownerName: "Sırbistan",
            center: .zero, population: 100, income: 8, terrain: .plains, fort: 0, isCapital: true)
        return .init(era: .historical, territories: neighbor ? [1: land, 2: other] : [1: land],
                     links: neighbor ? [1: [2], 2: [1]] : [:], provinceIDsByKey: ["anadolu": 1])
    }

    private func city(_ engine: MilitaryEngine) throws -> String {
        try #require(engine.theater.defaultCity(in: 1))
    }

    @Test func higherLevelsYieldLess() throws {
        var engine = MilitaryEngine(theater: world())
        let site = try city(engine)
        #expect(EconomicBuilding.cumulativeYield(0) == 0)
        #expect(EconomicBuilding.cumulativeYield(3) == 2.55)
        let base = engine.cityBuildingIncome(site).produced
        engine.state.cityBuildings = [site: [.tax: 1]]
        let one = engine.cityBuildingIncome(site).produced - base
        engine.state.cityBuildings = [site: [.tax: 2]]
        let two = engine.cityBuildingIncome(site).produced - base
        engine.state.cityBuildings = [site: [.tax: 3]]
        let three = engine.cityBuildingIncome(site).produced - base
        #expect(abs(one - 2) < 1e-9)
        #expect(abs(two - one - 1.7) < 1e-9)
        #expect(abs(three - two - 1.4) < 1e-9)
        // Bir sonraki seviyenin tahmini, gerçek ek geliri gösterir.
        engine.state.cityBuildings = [site: [.tax: 1]]
        #expect(abs(engine.constructionEstimate(.tax, in: 1, cityID: site).localDailyGain - 1.7) < 1e-9)
        #expect(abs(engine.treasuryBuildingIncome(.tax, in: 1) - 2) < 1e-9)
    }

    @Test func tradeHallsFollowWarAndFriendship() throws {
        var engine = MilitaryEngine(theater: world())
        let site = try city(engine)
        engine.state.cityBuildings = [site: [.trade: 1]]
        let peace = engine.treasuryBuildingIncome(.trade, in: 1)
        #expect(abs(peace - 3) < 1e-9)
        var friendly = engine
        var record = friendly.relationRecord(CountryPair("ottoman", "serbia"))
        record.score = 45
        friendly.setRelation(record, for: CountryPair("ottoman", "serbia"))
        #expect(abs(friendly.tradeFactor(for: "ottoman") - 1.1) < 1e-9)
        #expect(abs(friendly.treasuryBuildingIncome(.trade, in: 1) - 3.3) < 1e-9)
        var war = engine
        war.state.wars.insert(.init("ottoman", "serbia"))
        #expect(abs(war.treasuryBuildingIncome(.trade, in: 1) - 1.5) < 1e-9)
        #expect(war.treasuryProjection().accounts["ottoman"]!.centerShare < engine.treasuryProjection().accounts["ottoman"]!.centerShare)
        // Vergi dairesi savaştan etkilenmez.
        war.state.cityBuildings = [site: [.tax: 1]]
        #expect(abs(war.treasuryBuildingIncome(.tax, in: 1) - 2) < 1e-9)
    }

    @Test func workshopsCheapenRegimentsInTheirCity() throws {
        var engine = MilitaryEngine(theater: world())
        let site = try city(engine)
        _ = engine.adjustGold(for: "ottoman", by: 5_000, title: nil)
        let plain = engine.recruitmentQuote(.regular, cityID: site)
        engine.state.cityBuildings = [site: [.production: 2]]
        let cheaper = engine.recruitmentQuote(.regular, cityID: site)
        #expect(plain.issue == nil && cheaper.issue == nil)
        #expect(cheaper.gold == max(1, (plain.gold * 80 + 99) / 100))
        #expect(cheaper.gold < plain.gold)
    }

    @Test func barracksRaiseTheRegimentLimit() throws {
        var engine = MilitaryEngine(theater: world())
        let site = try city(engine)
        let limit = engine.regimentLimit("ottoman")
        let upkeep = engine.upkeep("ottoman")
        let income = engine.cityBuildingIncome(site).produced
        engine.state.cityBuildings = [site: [.barracks: 2]]
        #expect(engine.regimentLimit("ottoman") == limit + 4)
        #expect(engine.barracksRegiments("serbia") == 0)
        #expect(engine.upkeep("ottoman") <= upkeep)
        // Kışla gelir getirmez ve tahmini geri ödeme göstermez.
        #expect(engine.cityBuildingIncome(site).produced == income)
        #expect(engine.constructionEstimate(.barracks, in: 1, cityID: site).paybackDays == nil)
        // Kışlayı kaybeden ülke sınırı da kaybeder.
        engine.state.cityOwners = [site: "serbia"]
        #expect(engine.regimentLimit("ottoman") == limit)
        #expect(engine.barracksRegiments("serbia") == 4)
    }

    @Test func barracksCanBeBuiltAndSaved() throws {
        var engine = MilitaryEngine(theater: world())
        let site = try city(engine)
        _ = engine.adjustGold(for: "ottoman", by: 5_000, title: nil)
        #expect(engine.constructionIssue(.barracks, in: 1, cityID: site) == nil)
        _ = engine.construct(.barracks, in: 1, cityID: site)
        let days = engine.constructionEstimate(.barracks, in: 1, cityID: site).duration
        for _ in 0..<days { engine.advanceDay() }
        #expect(engine.cityBuildingLevels(site)[.barracks] == 1)
        let restored = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(engine.state))
        #expect(restored.cityBuildings?[site]?[.barracks] == 1)
    }

    /// Günlük hazine hesabı her ülke için çalışır; ticaret ve kışla hesapları onu ağırlaştırmamalı.
    /// En ağır durum: 2026 haritası (250 ülke), bir yıllık AI inşaatından sonra.
    @Test func treasuryProjectionStaysCheap() throws {
        for era in [MapScenario.historical, .modern] {
            let scene = MapScene(size: CGSize(width: 1100, height: 680))
            scene.baselineUseBundledMapData()
            scene.restoreSession(.init(scenario: era, center: .zero, zoom: 1, selection: nil))
            scene.prepareMap()
            var engine = try #require(scene.military.engine)
            for _ in 1...180 {
                engine.advanceDay(aiPolicy: .economy, diplomacy: true, warAI: true, distributedAI: true, ambitions: true)
            }
            let buildings = (engine.state.cityBuildings ?? [:]).values.reduce(0) { $0 + $1.values.reduce(0, +) }
            let rounds = 20
            let start = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<rounds { _ = engine.treasuryProjection() }
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6 / Double(rounds)
            print("TREASURY \(era) buildingLevels=\(buildings) owners=\(engine.state.treasuries.count) ms=\(String(format: "%.2f", ms))")
            #expect(ms < 40, "\(era): \(ms) ms")
        }
    }

    /// Tek bir "en iyi kurulum sırası" kalmadı: her bina en az bir ölçüde öne çıkar.
    @Test func everyBuildingHasAReasonToBeBuilt() throws {
        let tax = EconomicBuilding.tax, trade = EconomicBuilding.trade, production = EconomicBuilding.production
        func perGold(_ building: EconomicBuilding, factor: Double = 1) -> Double {
            building.incomePerLevel * factor / Double(building.cost(currentLevel: 0))
        }
        func perSlotDay(_ building: EconomicBuilding, factor: Double = 1) -> Double {
            building.incomePerLevel * factor / Double(building.constructionDays(currentLevel: 0))
        }
        // Dost üç komşulu barışçı ülkede ticaret hanı, gümrük vergisinden verimli.
        #expect(perGold(trade, factor: 1.3) > perGold(tax))
        // Atölye en yüksek tekil geliri verir (kapasitesi dar vilayette en iyisi).
        #expect(production.incomePerLevel > trade.incomePerLevel && trade.incomePerLevel > tax.incomePerLevel)
        // Vergi dairesi en hızlısıdır.
        #expect(perSlotDay(tax) > perSlotDay(trade) && perSlotDay(tax) > perSlotDay(production))
        #expect(EconomicBuilding.barracks.perk(level: 1, in: .historical) != nil)
    }
}
#endif
