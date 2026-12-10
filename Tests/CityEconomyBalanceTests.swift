#if DEBUG
import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct CityEconomyBalanceTests {
    private func world(_ key: String, secondOwner: Bool = false) -> MilitaryTheater {
        let land = MilitaryTerritory(id: 1, name: key, owner: "ottoman", ownerName: "Osmanlı",
            center: MapProjection.point(longitude: 26.56, latitude: 41.68),
            population: 100, income: 8, terrain: .plains, fort: 2, isCapital: true)
        let neighbor = MilitaryTerritory(id: 2, name: "Sınır", owner: "serbia", ownerName: "Sırbistan",
            center: .zero, population: 100, income: 8, terrain: .plains, fort: 0, isCapital: true)
        return .init(era: .historical, territories: secondOwner ? [1: land, 2: neighbor] : [1: land],
                     links: secondOwner ? [1: [2], 2: [1]] : [:], provinceIDsByKey: [key: 1])
    }

    @Test func identicalBudgetAndDailySettlement() throws {
        let before = ProcessInfo.processInfo.environment["OTTOMAN_ECONOMY_BEFORE"] == "1"
        for key in ["osmanli-rumeli", "anadolu", "karadag", "misir"] {
            let mapped = MilitaryEngine(theater: world(key))
            var withoutCities = mapped.theater
            withoutCities.provinceIDsByKey = [:]
            let legacy = MilitaryEngine(theater: withoutCities)
            let share = key == "misir" ? 0.4 : 1.0
            let revenue = mapped.regionalRevenue(in: 1)
            #expect(revenue.produced == 8 && revenue.treasury == 8 * share)
            if key != "misir" { #expect(mapped.treasuryProjection().cash == legacy.treasuryProjection().cash) }
            let opening = mapped.state.treasuries["ottoman"]!.gold
            #expect(abs(mapped.treasuryProjection().cash["ottoman"]! - (opening + 8 * share - 2.4)) < 0.000001)
            print("BASE \(key) \(mapped.theater.cities(in: 1).count) \(revenue.produced) \(revenue.treasury) \(mapped.treasuryProjection().cash["ottoman"] ?? 0)")
        }

        for (key, spread) in [("karadag", false), ("osmanli-rumeli", false), ("osmanli-rumeli", true)] {
            let theater = world(key)
            let cities = theater.cities(in: 1)
            let candidates = spread ? cities : Array(cities.prefix(1))
            var game = MilitaryEngine(theater: theater)
            var control = game
            _ = game.adjustGold(for: "ottoman", by: 900 - game.state.treasuries["ottoman"]!.gold, title: nil)
            control = game
            var spent = 0.0
            var peakProjects = 0
            for day in 1...90 {
                let ordered = candidates.sorted {
                    (game.cityBuildingLevels($0.id)[.tax, default: 0], $0.id)
                    < (game.cityBuildingLevels($1.id)[.tax, default: 0], $1.id)
                }
                for city in ordered where game.constructionIssue(.tax, in: 1, cityID: city.id) == nil {
                    spent += Double(game.constructionEstimate(.tax, in: 1, cityID: city.id).cost)
                    _ = game.construct(.tax, in: 1, cityID: city.id)
                }
                peakProjects = max(peakProjects, game.ongoingInvestments(in: 1).count)
                game.advanceDay()
                control.advanceDay()
                if day == 30 || day == 90 {
                    let net = game.state.treasuries["ottoman"]!.gold - control.state.treasuries["ottoman"]!.gold
                    print("BALANCE \(key) spread=\(spread) day=\(day) spent=\(spent) net=\(net) open=\(game.ongoingInvestments(in: 1).count) peak=\(peakProjects) levels=\(game.buildingLevels(in: 1)[.tax, default: 0])")
                }
            }
            if !before { #expect(peakProjects == 1) }
        }

        let campaign = try CampaignDefinition.load(id: CampaignDefinition.featuredID)
        let theater = world("osmanli-rumeli")
        var game = MilitaryEngine(theater: theater, campaign: campaign)
        let edirne = "city-0010", filibe = "city-0011"
        let start = game.state.treasuries["ottoman"]!.gold
        let quote = game.constructionEstimate(.trade, in: 1, cityID: edirne)
        _ = game.construct(.trade, in: 1, cityID: edirne)
        #expect(game.state.treasuries["ottoman"]!.gold == start - 70)
        if !before { #expect(game.constructionIssue(.tax, in: 1, cityID: filibe)?.contains("kapasitesi") == true) }
        for _ in 0..<quote.duration { game.advanceDay() }
        #expect(game.cityBuildingIncome(edirne).produced == 4.5)
        #expect(game.regionalRevenue(in: 1).treasury == 12.5)
        _ = game.construct(.tax, in: 1, cityID: filibe)
        for _ in 0..<8 { game.advanceDay() }
        #expect(game.cityBuildingsIncome(in: 1) == 6.5)
        let ledger = try #require(game.treasuryProjection().accounts["ottoman"])
        #expect(ledger.localProduction == 14.5 && ledger.centerShare == 14.5)
        let cash = try #require(game.treasuryProjection().cash["ottoman"])
        game.advanceDay()
        #expect(game.state.treasuries["ottoman"]?.gold == cash)
        print("LEDGER Edirne=4.5 Filibe=2 base=8 total=14.5 upkeep=\(ledger.upkeep) net=\(ledger.cashChange) cash=\(cash)")
    }

    @Test func aiMovesPastMaximumAndSkipsBlockedReviews() throws {
        let theater = world("osmanli-rumeli", secondOwner: true)
        let initial = MilitaryEngine(theater: theater)
        var state = initial.state
        state.player = "serbia"
        state.treasuries["ottoman"]?.gold = 900
        let preferred = try #require(theater.defaultCity(in: 1))
        state.cityBuildings = [preferred: [.tax: 3, .trade: 3, .production: 3]]
        state.day = 1
        var engine = MilitaryEngine(theater: theater, saved: state)
        engine.evaluateStates(campaign: nil, policy: .economy)
        let project = try #require(engine.ongoingInvestments(in: 1).first)
        #expect(project.cityID != preferred)
        #expect(engine.ongoingInvestments(in: 1).count == 1)
        let balance = engine.state.treasuries["ottoman"]?.gold
        engine.evaluateStates(campaign: nil, policy: .economy)
        #expect(engine.state.treasuries["ottoman"]?.gold == balance)
        let observation = try #require(engine.stateObservation(for: "ottoman",
            memory: .init(goal: .stability, lastEvaluatedDay: 1, lastOrderDay: 1)))
        #expect(observation.localEconomies[1]?.estimates.isEmpty == true)

        state.treasuries["ottoman"]?.gold = 1
        var poor = MilitaryEngine(theater: theater, saved: state)
        poor.evaluateStates(campaign: nil, policy: .economy)
        #expect(poor.ongoingInvestments(in: 1).isEmpty)
        #expect(poor.state.stateAI?["ottoman"]?.lastOrderDay == nil)
    }

    @Test func pausedProjectAndClockReplay() throws {
        let theater = world("osmanli-rumeli", secondOwner: true)
        var game = MilitaryEngine(theater: theater)
        let city = "city-0010"
        _ = game.construct(.tax, in: 1, cityID: city)
        game.advanceDay()
        let project = game.state.cityConstruction
        game.switchPlayer(to: "serbia")
        #expect(game.state.cityConstruction == project)
        #expect(game.constructionIssue(.tax, in: 1, cityID: city)?.contains("kendi kontrolündeki") == true)
        game.switchPlayer(to: "ottoman")
        var threatened = game.state
        threatened.wars.insert(.init("ottoman", "serbia"))
        let attacker = try #require(threatened.armies.values.first { $0.owner == "serbia" }?.id)
        threatened.armies[attacker]?.province = 1
        threatened.armies = threatened.armies.filter { $0.value.owner == "serbia" }
        threatened.sieges[1] = .init(attacker: "serbia", progress: 0)
        var siege = MilitaryEngine(theater: theater, saved: threatened)
        siege.advanceDay()
        #expect(siege.state.sieges[1] != nil)
        #expect(siege.state.cityConstruction == game.state.cityConstruction)
        var lifted = siege.state
        lifted.armies[attacker]?.province = 2
        lifted.sieges = [:]
        let start = MilitaryEngine(theater: theater, saved: lifted)
        let snapshot = GameSnapshot(map: .init(scenario: .historical, center: .zero, zoom: 1, selection: nil),
            turn: start.state.day + 1, speed: 1, startDate: Date(timeIntervalSince1970: 0), military: [.historical: start.state])
        let loaded = try #require(GameSnapshot.decode(snapshot.encoded()).military?[.historical])
        func run(_ initial: MilitaryEngine, speed: Int) -> MilitaryEngine {
            let clock = StrategyClock(snapshot: snapshot, secondsPerDay: 1)
            for _ in 1..<speed { clock.cycleSpeed() }
            var engine = initial
            clock.onDay = { engine.advanceDay() }
            clock.playing = true
            while clock.turn < snapshot.turn + 12 { clock.tick(elapsed: 0.25) }
            return engine
        }
        let normal = run(start, speed: 1)
        let replay = run(MilitaryEngine(theater: theater, saved: loaded), speed: 3)
        #expect(normal.state.day == replay.state.day)
        #expect(normal.state.cityBuildings == replay.state.cityBuildings)
        #expect(normal.state.cityConstruction == replay.state.cityConstruction)
        #expect(normal.state.treasuries["ottoman"]?.gold == replay.state.treasuries["ottoman"]?.gold)
        #expect(normal.cityBuildingLevels(city)[.tax] == 1)
    }
}
#endif
