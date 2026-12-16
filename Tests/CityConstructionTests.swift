#if DEBUG
import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct CityConstructionTests {
    private static let catalog = HistoricalCityAtlas.citiesByID

    private func world() throws -> MilitaryTheater {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        return try #require(scene.military.engine?.theater)
    }

    private func snapshot(_ engine: MilitaryEngine) throws -> Data {
        try GameSnapshot(map: .init(scenario: .historical, center: .zero, zoom: 1, selection: nil),
                         turn: engine.state.day + 1, speed: 1, startDate: Date(timeIntervalSince1970: 0),
                         military: [.historical: engine.state], continuedCampaignID: engine.financeDefinition?.id).encoded()
    }

    private func savedState(_ data: Data) throws -> MilitaryState {
        try #require(GameSnapshot.decode(data).military?[.historical])
    }

    @Test func worldwideTargetsRevenueAndMidBuildReload() throws {
        let theater = try world()
        let free = MilitaryEngine(theater: theater)
        #expect(Set(free.state.owners.values).count == 49)
        let allCities = theater.territories.keys.flatMap { theater.cities(in: $0) }
        #expect(allCities.count == 427)
        for city in allCities {
            let province = try #require(theater.province(forCity: city.id))
            let owner = try #require(free.state.owners[province])
            #expect(free.state.treasuries[owner] != nil)
            for kind in RegimentKind.allCases where kind.era == .historical {
                let quote = free.recruitmentQuote(kind, cityID: city.id, as: owner)
                #expect(quote.province == province && quote.owner == owner && quote.issue == nil)
                #expect(quote.trainingDays > 0 && quote.terrain != nil)
            }
        }
        for owner in free.state.treasuries.keys.sorted() {
            var engine = free
            let province = try #require(engine.held(by: owner).first?.id)
            let city = try #require(theater.defaultCity(in: province))
            _ = engine.construct(.tax, in: province, as: owner)
            #expect(engine.state.cityConstruction?[city]?[.tax] != nil)
            #expect(engine.state.construction == nil)
        }

        let campaign = try CampaignDefinition.load(id: CampaignDefinition.featuredID)
        // Rumeli applies the campaign specialty. Free-play Egypt retains the historic remittance.
        for (city, neighbor, duration, gain, share, definition) in [
            ("city-0010", "city-0011", 7, 4.5, 1.0, campaign as CampaignDefinition?),
            ("city-0068", "city-0069", 14, 3.0, 0.4, nil)
        ] {
            let province = try #require(theater.province(forCity: city))
            #expect(theater.province(forCity: neighbor) == province)
            var engine = MilitaryEngine(theater: theater, campaign: definition)
            var control = engine
            let owner = "ottoman"
            let gold = try #require(engine.state.treasuries[owner]?.gold)
            let base = try #require(theater.territories[province]?.income)
            let cost = duration * 10
            let quote = engine.constructionEstimate(.trade, in: province, cityID: city)
            #expect(quote.duration == duration && quote.cost == cost)
            #expect(abs(quote.treasuryDailyGain - gain * share) < 0.000001)
            #expect(engine.constructionIssue(.trade, in: province, cityID: "unknown") != nil)
            #expect(engine.constructionIssue(.trade, in: province, cityID: city, as: "serbia") != nil)
            if let definition {
                let opening = CampaignRun(definition: definition)
                #expect(engine.constructionIssue(.trade, in: province, cityID: city, campaign: opening)?.contains("açılış") == true)
            }
            var restricted = engine.state
            restricted.treasuries[owner]?.gold = 0
            restricted.cityBuildings = [city: [.tax: EconomicBuilding.maximumLevel]]
            let limited = MilitaryEngine(theater: theater, saved: restricted, campaign: definition)
            #expect(limited.constructionIssue(.trade, in: province, cityID: city)?.contains("yetersiz") == true)
            #expect(limited.constructionIssue(.tax, in: province, cityID: city)?.contains("En yüksek") == true)
            restricted.battles[province] = .init(province: province, attacker: "serbia", defender: owner)
            let battle = MilitaryEngine(theater: theater, saved: restricted, campaign: definition)
            #expect(battle.constructionIssue(.trade, in: province, cityID: city)?.contains("Muharebe") == true)

            _ = engine.construct(.trade, in: province, cityID: city)
            _ = engine.construct(.trade, in: province, cityID: city)
            #expect(engine.state.treasuries[owner]?.gold == gold - Double(cost))
            #expect(engine.state.cityConstruction?[city]?[.trade]?.paidGold == cost)
            #expect(engine.state.cityConstruction?[neighbor] == nil)
            #expect(engine.cityBuildingLevels(city).isEmpty && engine.cityBuildingLevels(neighbor).isEmpty)
            #expect(engine.regionalRevenue(in: province).produced == base)
            print("CITY \(Self.catalog[city]?.name ?? city) | day 0 | levels 0/0 | production \(base) | cash \(gold - Double(cost)) expected \(gold - Double(cost))")

            var resumed: MilitaryEngine?
            for day in 1...(duration + 1) {
                let beforeDay = engine
                engine.advanceDay()
                control.advanceDay()
                if day == duration {
                    let notices = DispatchNotice.issued(between: beforeDay, and: engine)
                    #expect(notices.contains { $0.title == "İnşaat tamamlandı" && $0.body.contains(Self.catalog[city]?.name ?? city) })
                }
                if day == 2 {
                    let data = try snapshot(engine)
                    let reload = MilitaryEngine(theater: theater, saved: try savedState(data), campaign: definition)
                    #expect(reload.restoredFromSave)
                    #expect(reload.state.cityConstruction == engine.state.cityConstruction)
                    resumed = reload
                } else if day > 2 {
                    resumed?.advanceDay()
                    #expect(resumed?.state.cityBuildings == engine.state.cityBuildings)
                    #expect(resumed?.state.cityConstruction == engine.state.cityConstruction)
                    #expect(resumed?.state.treasuries[owner]?.gold == engine.state.treasuries[owner]?.gold)
                }
                let level = day >= duration ? 1 : 0
                #expect(engine.cityBuildingLevels(city)[.trade, default: 0] == level)
                #expect(engine.cityBuildingLevels(neighbor).isEmpty)
                let expectedProduction = base + Double(level) * gain
                #expect(abs(engine.regionalRevenue(in: province).produced - expectedProduction) < 0.000001)
                let actual = try #require(engine.state.treasuries[owner]?.gold)
                let withoutOrder = try #require(control.state.treasuries[owner]?.gold)
                let expected = withoutOrder - Double(cost) + (day > duration ? gain * share : 0)
                #expect(abs(actual - expected) < 0.000001)
                if day >= duration {
                    print("CITY \(Self.catalog[city]?.name ?? city) | day \(day) | levels \(level)/0 | production \(engine.regionalRevenue(in: province).produced) expected \(expectedProduction) | cash \(actual) expected \(expected)")
                }
            }
        }
    }

    @Test func modernAndUnmappedLocationsStillUseProvinceConstruction() throws {
        let area = MilitaryTerritory(id: 1, name: "Bölge", owner: "a", ownerName: "A", center: .zero,
                                     population: 100, income: 10, terrain: .plains, fort: 0, isCapital: true)
        for era in [MapScenario.historical, .modern] {
            let keys = era == .modern ? ["osmanli-rumeli": 1] : [:]
            let theater = MilitaryTheater(era: era, territories: [1: area], links: [:], provinceIDsByKey: keys)
            var engine = MilitaryEngine(theater: theater)
            #expect(theater.cities(in: 1).isEmpty)
            _ = engine.construct(.tax, in: 1)
            #expect(engine.state.cityConstruction == nil)
            #expect(engine.state.construction?[1]?[.tax]?.remainingDays == 8)
            for _ in 0..<8 { engine.advanceDay() }
            #expect(engine.state.buildings?[1]?[.tax] == 1)
        }
    }

    @Test func legacyProjectAndCitySurviveRepeatedLoadAndOccupation() throws {
        let theater = try world()
        let province = try #require(theater.province(forCity: "city-0068"))
        let city = "city-0068"
        let start = MilitaryEngine(theater: theater)
        var legacy = start.state
        legacy.buildings = [province: [.trade: 1]]
        legacy.construction = [province: [.trade: .init(remainingDays: 2, scheduledDays: 21)]]
        legacy.treasuries["ottoman"]?.gold = 240
        let oldData = try snapshot(MilitaryEngine(theater: theater, saved: legacy))
        #expect(!String(decoding: oldData, as: UTF8.self).contains("cityConstruction"))
        var engine = MilitaryEngine(theater: theater, saved: try savedState(oldData))
        #expect(engine.restoredFromSave)
        #expect(engine.state.treasuries["ottoman"]?.gold == 240)
        #expect(engine.projectAtSite(.trade, in: province, cityID: nil)?.remainingDays == 2)
        #expect(engine.buildingIncome(in: province) == 3)
        _ = engine.construct(.trade, in: province, cityID: city)
        engine.advanceDay()
        let midway = try snapshot(engine)
        let twice = MilitaryEngine(theater: theater, saved: try savedState(midway))
        #expect(twice.state.cityConstruction == engine.state.cityConstruction)
        #expect(twice.state.construction == engine.state.construction)
        #expect(twice.state.treasuries["ottoman"]?.gold == engine.state.treasuries["ottoman"]?.gold)
        engine = twice
        engine.advanceDay()
        #expect(engine.state.buildings?[province]?[.trade] == 2)
        #expect(engine.state.construction == nil && engine.cityBuildingLevels(city).isEmpty)
        // 2. seviye azalan getirili: 3 × (1 + 0,85).
        #expect(abs(engine.buildingIncome(in: province) - 3 * EconomicBuilding.cumulativeYield(2)) < 1e-9)

        var siege = engine.state
        siege.cityBuildings = [city: [.trade: 1]]
        siege.wars.insert(CountryPair("ottoman", "serbia"))
        let army = try #require(siege.armies.values.first { $0.owner == "serbia" }?.id)
        siege.armies[army]?.province = province
        siege.sieges[province] = .init(attacker: "serbia", progress: 99.9)
        var attacked = MilitaryEngine(theater: theater, saved: siege)
        #expect(attacked.restoredFromSave)
        #expect(attacked.constructionIssue(.production, in: province, cityID: city)?.contains("kuşatma") == true)
        let captureDay = attacked.treasuryProjection()
        attacked.advanceDay()
        #expect(attacked.state.owners[province] == "serbia")
        #expect(attacked.state.treasuries["ottoman"]?.gold == captureDay.cash["ottoman"])
        #expect(attacked.state.treasuries["serbia"]?.gold == captureDay.cash["serbia"])
        let next = attacked.treasuryProjection()
        let production = attacked.regionalRevenue(in: province).produced
        #expect(abs((captureDay.accounts["ottoman"]!.centerShare - next.accounts["ottoman"]!.centerShare) - production * 0.4) < 0.000001)
        // Fetih sarsıntısı: yeni sahip vilayetin üretimini asayiş oranında alır (Stability.swift).
        let calm = attacked.stabilityIncomeFactor(in: province)
        #expect(calm < 1 && calm >= 0.5)
        #expect(abs((next.accounts["serbia"]!.centerShare - captureDay.accounts["serbia"]!.centerShare) - production * calm) < 0.000001)
        #expect(attacked.constructionIssue(.production, in: province, cityID: city) != nil)
        #expect(attacked.state.cityConstruction?[city]?[.trade] != nil)
    }
}
#endif
