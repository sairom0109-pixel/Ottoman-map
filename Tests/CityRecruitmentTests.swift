import Foundation
import Testing
@testable import OttomanMap

struct CityRecruitmentTests {
    private func theater(_ terrain: MilitaryTerrain, era: MapScenario = .historical) -> MilitaryTheater {
        let home = MilitaryTerritory(id: 1, name: "Rumeli", owner: "ottoman", ownerName: "Osmanlı",
            center: .zero, population: 1_000, income: 8, terrain: terrain, fort: 0, isCapital: true)
        let other = MilitaryTerritory(id: 2, name: "Karadağ", owner: "montenegro", ownerName: "Karadağ",
            center: .zero, population: 1_000, income: 8, terrain: .mountains, fort: 0, isCapital: true)
        return MilitaryTheater(era: era, territories: [1: home, 2: other], links: [1: [2], 2: [1]],
                               provinceIDsByKey: ["osmanli-rumeli": 1, "karadag": 2])
    }

    @Test func pricesAndTrainingTable() {
        let durations: [(RegimentKind, Int)] = [(.redif, 3), (.regular, 5), (.guardInfantry, 7),
            (.scouts, 4), (.cavalry, 6), (.fieldGun, 7), (.siegeGun, 9)]
        for (terrain, gold, extra) in [
            (MilitaryTerrain.plains, [0, 0, 0], [0, 0, 0]),
            (.hills, [5, 10, 15], [0, 0, 1]),
            (.mountains, [10, 25, 35], [0, 1, 2]),
            (.desert, [15, 15, 25], [0, 0, 0])
        ] {
            let engine = MilitaryEngine(theater: theater(terrain))
            for (kind, days) in durations {
                let role = kind.stats.role == .front ? 0 : kind.stats.role == .flank ? 1 : 2
                let quote = engine.recruitmentQuote(kind, cityID: "city-0010")
                #expect(quote.issue == nil && quote.terrain == terrain && !quote.usesCityTerrain)
                #expect(quote.terrainPercent == gold[role] && quote.capacityPercent == 0)
                #expect(quote.gold == (kind.stats.gold * (100 + gold[role]) + 99) / 100)
                #expect(quote.trainingDays == days + extra[role] && quote.manpower == kind.stats.manpower)
                #expect(quote.gold == engine.recruitmentQuote(kind, cityID: "city-0011").gold)
            }
        }
        let plains = MilitaryEngine(theater: theater(.plains))
        let mountains = MilitaryEngine(theater: theater(.mountains))
        #expect(plains.recruitmentQuote(.redif, cityID: "city-0010").gold == 31)
        #expect(mountains.recruitmentQuote(.redif, cityID: "city-0010").gold == 35)
        #expect(plains.recruitmentQuote(.siegeGun, cityID: "city-0010").gold == 83)
        #expect(mountains.recruitmentQuote(.siegeGun, cityID: "city-0010").gold == 113)
        #expect(plains.recruitmentQuote(.redif, cityID: "bad-id").issue != nil)
        let foreign = plains.recruitmentQuote(.redif, cityID: "city-0003")
        #expect(foreign.owner == "montenegro" && foreign.issue != nil)
        #expect(plains.recruitmentQuote(.redif, cityID: "city-0003", as: "montenegro").issue == nil)
    }

    @Test func queueCapacityPaymentSaveAndReinforcement() throws {
        let map = theater(.mountains)
        var state = MilitaryEngine(theater: map).state
        let army = try #require(state.armies.values.first { $0.owner == "ottoman" }?.id)
        state.armies[army]?.regiments = Array(repeating: Regiment(.regular), count: 4)
        state.armies[army]?.regiments[0].strength = 400
        state.treasuries["ottoman"] = .init(gold: 500, manpower: 2_000)
        var engine = MilitaryEngine(theater: map, saved: state)
        let upkeep = engine.upkeep("ottoman")
        let replacement = try #require(engine.reinforcementPlan(army, as: "ottoman")).gold
        _ = engine.recruit(.redif, province: 1, cityID: "city-0010", quotedGold: 35)
        #expect(engine.regimentCount("ottoman") == 4 && engine.recruitmentCapacityUsed("ottoman") == 5)
        #expect(engine.upkeep("ottoman") == upkeep)
        #expect(engine.reinforcementPlan(army, as: "ottoman")?.gold == replacement)
        let next = engine.recruitmentQuote(.siegeGun, cityID: "city-0011")
        #expect(next.capacityPercent == 65 && next.gold == 185)
        let paid = engine.state.treasuries["ottoman"]?.gold
        #expect(engine.recruit(.siegeGun, province: 1, cityID: "city-0011", quotedGold: 113).contains("185"))
        #expect(engine.state.treasuries["ottoman"]?.gold == paid && engine.state.regimentTraining?.count == 1)
        engine.advanceDay()
        let saved = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(engine.state))
        var resumed = MilitaryEngine(theater: map, saved: saved)
        #expect(resumed.restoredFromSave)
        for _ in 0..<2 { engine.advanceDay(); resumed.advanceDay() }
        #expect(resumed.state.regimentTraining == nil && engine.state.regimentTraining == nil)
        #expect(resumed.regimentCount("ottoman") == 5 && resumed.upkeep("ottoman") > upkeep)
        #expect(resumed.state.treasuries["ottoman"]?.gold == engine.state.treasuries["ottoman"]?.gold)
        let beforeParallel = engine.recruitmentQuote(.redif, cityID: "city-0011")
        _ = engine.recruit(.redif, province: 1, cityID: "city-0010")
        let parallel = engine.recruitmentQuote(.redif, cityID: "city-0011")
        _ = engine.recruit(.redif, province: 1, cityID: "city-0011", quotedGold: parallel.gold)
        #expect(engine.state.regimentTraining?.count == 2 && parallel.capacityPercent == beforeParallel.capacityPercent + 65 && parallel.gold > beforeParallel.gold)
        print("Paralel: aynı şehir teklifi \(beforeParallel.gold) → \(parallel.gold) altın, kapasite +%\(beforeParallel.capacityPercent) → +%\(parallel.capacityPercent).")
    }

    @Test func trainingReceiptMakesDuplicateOrdersAndRefundsIdempotent() throws {
        let map = theater(.plains)
        var engine = MilitaryEngine(theater: map)
        let city = "city-0010"
        let quote = engine.recruitmentQuote(.redif, cityID: city)
        let initial = try #require(engine.state.treasuries["ottoman"])
        _ = engine.recruit(.redif, province: 1, cityID: city, orderToken: quote.orderToken)
        _ = engine.recruit(.redif, province: 1, cityID: city, orderToken: quote.orderToken)
        let order = try #require(engine.state.regimentTraining?.first)
        let id = try #require(order.id)
        #expect(engine.state.regimentTraining?.count == 1)
        #expect(order.province == 1 && order.paidGold == 31 && order.reservedManpower == 500)
        #expect(order.remainingDays == 3 && order.totalDays == 3)
        #expect(engine.state.treasuries["ottoman"]?.gold == initial.gold - 31)
        #expect(engine.state.treasuries["ottoman"]?.manpower == initial.manpower - 500)
        #expect(engine.recruitmentCity(in: 1) != city)
        engine.advanceDay()
        var saved = engine.state
        saved.treasuries["ottoman"]?.manpower = engine.manpowerCapacity("ottoman") - 7
        var nearCap = MilitaryEngine(theater: map, saved: saved)
        let refund = try #require(nearCap.trainingRefund(for: id, as: "ottoman"))
        #expect(refund == TrainingRefund(gold: 20, manpower: 7))
        let foreignCancellation = nearCap.cancelTraining(id, as: "montenegro", expected: refund)
        #expect(!foreignCancellation)
        let gold = try #require(nearCap.state.treasuries["ottoman"]?.gold)
        let cancelled = nearCap.cancelTraining(id, as: "ottoman", expected: refund)
        let repeated = nearCap.cancelTraining(id, as: "ottoman", expected: refund)
        #expect(cancelled && !repeated)
        #expect(nearCap.state.treasuries["ottoman"]?.gold == gold + 20)
        #expect(nearCap.state.treasuries["ottoman"]?.manpower == nearCap.manpowerCapacity("ottoman"))
        _ = nearCap.recruit(.redif, province: 1, cityID: city, orderToken: quote.orderToken)
        #expect(nearCap.state.regimentTraining == nil)
        #expect(nearCap.state.treasuries["ottoman"]?.gold == gold + 20)
    }

    @Test func siegePausesAndCaptureRefundsOriginalOwner() throws {
        let map = theater(.plains)
        var engine = MilitaryEngine(theater: map)
        _ = engine.recruit(.redif, province: 1, cityID: "city-0010")
        engine.advanceDay()
        var state = engine.state
        let attacker = try #require(state.armies.values.first { $0.owner == "montenegro" }?.id)
        state.armies = state.armies.filter { $0.value.owner == "montenegro" }
        state.armies[attacker]?.province = 1
        state.wars.insert(.init("ottoman", "montenegro"))
        state.sieges[1] = .init(attacker: "montenegro", progress: 0)
        var besieged = MilitaryEngine(theater: map, saved: state)
        besieged.advanceDay()
        #expect(besieged.trainingPauseReason(in: 1, owner: "ottoman") == "Kuşatma")
        #expect(besieged.state.regimentTraining?.first?.remainingDays == 2)

        var lifted = besieged.state
        lifted.armies[attacker]?.province = 2
        lifted.sieges = [:]
        var safe = MilitaryEngine(theater: map, saved: lifted)
        safe.advanceDay()
        #expect(safe.state.regimentTraining?.first?.remainingDays == 1)
        safe.advanceDay()
        #expect(safe.regimentCount("ottoman") == 1)

        var imminent = besieged.state
        imminent.sieges[1] = .init(attacker: "montenegro", progress: 99.99)
        var captured = MilitaryEngine(theater: map, saved: imminent)
        var noRefund = imminent
        noRefund.regimentTraining = nil
        var captureControl = MilitaryEngine(theater: map, saved: noRefund)
        captureControl.advanceDay()
        let projected = try #require(captured.treasuryProjection().cash["ottoman"])
        captured.advanceDay()
        #expect(captured.state.owners[1] == "montenegro" && captured.state.regimentTraining == nil)
        #expect(captured.state.treasuries["ottoman"]?.gold == projected + 20)
        #expect(captured.manpowerCapacity("ottoman") == 0)
        #expect(captured.state.treasuries["ottoman"]?.manpower == captureControl.state.treasuries["ottoman"]?.manpower)
        #expect(captured.regimentCount("montenegro") == besieged.regimentCount("montenegro"))
        let second = captured.treasuryProjection().cash["ottoman"]
        captured.advanceDay()
        #expect(captured.state.treasuries["ottoman"]?.gold == second)
    }

    @Test func departingArmyAndDeploymentWaitSurviveReload() throws {
        let map = theater(.plains)
        var initial = MilitaryEngine(theater: map).state
        initial.owners[2] = "ottoman"
        initial.armies = initial.armies.filter { $0.value.owner == "ottoman" }
        let previousID = try #require(initial.armies.keys.first)
        initial.nextArmy = 9_999_999
        var engine = MilitaryEngine(theater: map, saved: initial)
        _ = engine.recruit(.redif, province: 1, cityID: "city-0010")
        _ = engine.order(previousID, to: 2)
        for _ in 0..<3 { engine.advanceDay() }
        let waiting = try #require(engine.state.regimentTraining?.first)
        #expect(waiting.remainingDays == 0 && engine.state.armies.count == 1)
        #expect(engine.state.armies[previousID]?.regiments.count == initial.armies[previousID]?.regiments.count)
        var saved = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(engine.state))
        saved.nextArmy = 10
        var reloaded = MilitaryEngine(theater: map, saved: saved)
        #expect(reloaded.restoredFromSave && reloaded.state.regimentTraining?.first == waiting)
        reloaded.advanceDay()
        #expect(reloaded.state.regimentTraining == nil && reloaded.state.armies.count == 2)
        #expect(reloaded.state.armies[10]?.province == 1)
        #expect(reloaded.state.armies[10]?.regiments.first?.foundingCityID == "city-0010")
        let count = reloaded.regimentCount("ottoman")
        reloaded.advanceDay()
        #expect(reloaded.regimentCount("ottoman") == count)
    }

    @Test func legacyOrdersReceiveStableReceiptsWithoutSecondCharge() throws {
        let map = theater(.plains)
        var state = MilitaryEngine(theater: map).state
        state.regimentTraining = [.init(cityID: "city-0010", owner: "ottoman", kind: .redif, remainingDays: 2)]
        var engine = MilitaryEngine(theater: map, saved: state)
        let receipt = try #require(engine.state.regimentTraining?.first)
        #expect(receipt.id == 1 && receipt.province == 1 && receipt.paidGold == 0 && receipt.totalDays == 3)
        #expect(engine.state.treasuries["ottoman"]?.gold == state.treasuries["ottoman"]?.gold)
        let decoded = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(engine.state))
        engine = MilitaryEngine(theater: map, saved: decoded)
        #expect(engine.state.regimentTraining?.first == receipt && engine.state.nextTrainingID == 2)
    }

    @Test func continuationAndCountrySwitchKeepOrderWithOriginalCountry() throws {
        let map = theater(.plains)
        var engine = MilitaryEngine(theater: map)
        let opening = try #require(CampaignDefinition.load(id: CampaignDefinition.featuredID).opening)
        let stationed = engine.regimentCount("ottoman")
        let quote = opening.quote(for: .preparation, using: engine)
        #expect(quote.benefit.contains("3 günlük eğitim emri"))
        let decision = try #require(opening.apply(.preparation, using: &engine, usesDispatches: true))
        #expect(decision.paidGold == 31 && engine.regimentCount("ottoman") == stationed)
        let order = try #require(engine.state.regimentTraining?.first)
        let id = try #require(order.id)
        var progress = CampaignProgress(id: CampaignDefinition.featuredID)
        progress.outcome = .success
        let snapshot = GameSnapshot(map: .init(scenario: .historical, center: .zero, zoom: 1, selection: nil),
            turn: 1, speed: 1, startDate: Date(timeIntervalSince1970: 0),
            military: [.historical: engine.state], campaign: progress)
        let continued = try #require(snapshot.continuingAfterCampaign())
        let decoded = try GameSnapshot.decode(continued.encoded())
        var restored = MilitaryEngine(theater: map, saved: decoded.military?[.historical])
        #expect(restored.restoredFromSave && restored.state.regimentTraining?.first == order)
        restored.switchPlayer(to: "montenegro")
        #expect(restored.trainingRefund(for: id, as: restored.state.player) == nil)
        #expect(restored.state.regimentTraining?.first?.owner == "ottoman")
        for _ in 0..<3 { restored.advanceDay() }
        #expect(restored.state.regimentTraining == nil && restored.regimentCount("ottoman") == 3)
    }

    @Test func stateAIUsesTheCityQuote() throws {
        let map = theater(.mountains)
        var engine = MilitaryEngine(theater: map)
        engine.switchPlayer(to: "montenegro")
        let memory = StateAIMemory(goal: .stability, lastEvaluatedDay: 0, lastOrderDay: nil)
        let view = try #require(engine.stateObservation(for: "ottoman", memory: memory))
        let quote = try #require(view.budget.recruitment[1])
        #expect(quote.gold == 35 && quote.trainingDays == 3 && quote.issue == nil)
        let before = try #require(engine.treasuryProjection().cash["ottoman"])
        let policy = StateAI.Policy { _ in [.init(score: 1, order: .recruit(.redif, province: 1))] }
        engine.advanceDay(aiPolicy: policy)
        #expect(engine.state.regimentTraining?.first?.cityID == quote.cityID)
        #expect(engine.state.regimentTraining?.first?.remainingDays == 3)
        #expect(abs((engine.state.treasuries["ottoman"]?.gold ?? 0) - (before - 35)) < 0.000001)
        for _ in 0..<3 {
            let previous = engine
            engine.advanceDay()
            #expect(DispatchNotice.issued(between: previous, and: engine).allSatisfy { $0.armyID == nil })
        }
        #expect(engine.state.regimentTraining == nil)
    }

    @Test func aiTradesGoldForReadinessAndWaitsForItsCurrentOrder() throws {
        let regions = [
            MilitaryTerritory(id: 1, name: "Rumeli", owner: "ottoman", ownerName: "Osmanlı", center: .zero,
                              population: 1_000, income: 25, terrain: .mountains, fort: 0, isCapital: true),
            MilitaryTerritory(id: 2, name: "Anadolu", owner: "ottoman", ownerName: "Osmanlı", center: .init(x: 200, y: 0),
                              population: 1_000, income: 25, terrain: .plains, fort: 0, isCapital: false),
            MilitaryTerritory(id: 3, name: "Karadağ", owner: "montenegro", ownerName: "Karadağ", center: .init(x: -20, y: 0),
                              population: 1_000, income: 5, terrain: .mountains, fort: 0, isCapital: true)
        ]
        let map = MilitaryTheater(era: .historical, territories: Dictionary(uniqueKeysWithValues: regions.map { ($0.id, $0) }),
            links: [1: [2, 3], 2: [1], 3: [1]], provinceIDsByKey: ["osmanli-rumeli": 1, "anadolu": 2, "karadag": 3])
        var initial = MilitaryEngine(theater: map).state
        initial.armies = [:]
        initial.treasuries["ottoman"] = .init(gold: 600, manpower: 2_000)
        initial.player = "montenegro"
        let memory = StateAIMemory(goal: .stability, lastEvaluatedDay: 0, lastOrderDay: nil)
        func candidates(_ engine: MilitaryEngine) throws -> [(Int, Int)] {
            let view = try #require(engine.stateObservation(for: "ottoman", memory: memory))
            return StateAI.Policy.economy.propose(view).compactMap { candidate in
                guard case .recruit(_, let province, _) = candidate.order else { return nil }
                return (province, candidate.score)
            }.sorted { $0.1 > $1.1 }
        }
        let peace = MilitaryEngine(theater: map, saved: initial)
        #expect(try candidates(peace).first?.0 == 2)
        initial.wars.insert(.init("ottoman", "montenegro"))
        var war = MilitaryEngine(theater: map, saved: initial)
        let view = try #require(war.stateObservation(for: "ottoman", memory: memory))
        #expect(try candidates(war).first?.0 == 1)
        #expect(view.budget.recruitmentTravel[1] == 0)
        let travel = try #require(view.budget.recruitmentTravel[2])
        #expect(travel > 0)
        print("AI: ova 31 altın / \(3 + travel) gün cepheye, dağ 35 altın / 3 gün cepheye.")
        _ = war.recruit(.redif, province: 1, as: "ottoman")
        #expect(try candidates(war).isEmpty)
    }

    @Test func cityTrainingCreatesIndependentNamedArmiesWithoutTouchingTheCapital() throws {
        let map = theater(.plains)
        var initial = MilitaryEngine(theater: map).state
        initial.owners[2] = "ottoman"
        initial.armies = initial.armies.filter { $0.value.owner == "ottoman" }
        initial.treasuries["ottoman"] = .init(gold: 1_000, manpower: 2_000)
        let capital = try #require(initial.armies.keys.first)
        initial.armies[capital]?.general = "maneuver"
        var engine = MilitaryEngine(theater: map, saved: initial)
        let cityID = "city-0010"
        let city = try #require(HistoricalCityAtlas.citiesByID[cityID])
        let first = engine.state.nextArmy
        let quote = engine.recruitmentQuote(.regular, cityID: cityID)
        #expect(quote.issue == nil)
        let gold = try #require(engine.state.treasuries["ottoman"]?.gold)
        _ = engine.recruit(.regular, province: 1, cityID: cityID)
        #expect(engine.state.treasuries["ottoman"]?.gold == gold - Double(quote.gold))
        #expect(engine.state.treasuries["ottoman"]?.manpower == 1_500)
        for _ in 0..<(quote.trainingDays - 1) { engine.advanceDay() }
        let opening = engine
        let saved = try JSONEncoder().encode(engine.state)
        var resumed = MilitaryEngine(theater: map, saved: try JSONDecoder().decode(MilitaryState.self, from: saved))
        let projectedGold = resumed.treasuryProjection().cash["ottoman"]
        resumed.advanceDay()
        engine.advanceDay()
        let army = try #require(resumed.state.armies[first])
        #expect(army.displayName == "1. Edirne Nizamiye Alayı")
        #expect(resumed.state.armies.count == initial.armies.count + 1)
        #expect(army.regiments.count == 1 && army.regiments.first?.kind == .regular && army.strength == 500)
        #expect(army.general == "field" && resumed.armyMapOrigin(army) == city.selectionPoint)
        #expect(resumed.state.armies[capital]?.general == "maneuver")
        #expect(resumed.state.armies[capital]?.regiments == initial.armies[capital]?.regiments)
        #expect(resumed.state.treasuries["ottoman"]?.gold == projectedGold)
        #expect(engine.state.armies[first]?.displayName == army.displayName)
        #expect(DispatchNotice.issued(between: opening, and: resumed).filter { $0.armyID == first }.count == 1)

        _ = resumed.recruit(.regular, province: 1, cityID: cityID)
        for _ in 0..<quote.trainingDays { resumed.advanceDay() }
        let second = try #require(resumed.state.armies[first + 1])
        #expect(second.displayName == "2. Edirne Nizamiye Alayı" && second.general != army.general)
        let generated = try #require(resumed.general(for: second))
        #expect(generated.id == "city-general-\(second.id)")
        let stored = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(resumed.state))
        resumed = MilitaryEngine(theater: map, saved: stored)
        #expect(resumed.state.armies[second.id]?.displayName == second.displayName)
        #expect(resumed.state.armies[second.id].flatMap { resumed.general(for: $0)?.name } == generated.name)

        let outcome = resumed.order(first, to: 2)
        guard case .accepted(let days) = outcome else {
            Issue.record("Bağımsız yürüyüş reddedildi")
            return
        }
        #expect(resumed.state.armies[first].flatMap { resumed.armyMapOrigin($0) } == city.selectionPoint)
        #expect(resumed.state.armies[second.id]?.movement == nil && resumed.state.armies[capital]?.movement == nil)
        for _ in 0..<days { resumed.advanceDay() }
        let moved = try #require(resumed.state.armies[first])
        #expect(moved.province == 2 && moved.commission?.cityID == cityID)
        #expect(moved.commission?.atFoundingCity == false && resumed.armyMapOrigin(moved) == map.territories[2]?.center)
        #expect(resumed.state.armies[second.id]?.province == 1)
    }

    @Test func cityQuotesShowBothShortages() {
        let map = theater(.plains)
        var state = MilitaryEngine(theater: map).state
        state.treasuries["ottoman"] = .init(gold: 20, manpower: 450)
        let engine = MilitaryEngine(theater: map, saved: state)
        let quote = engine.recruitmentQuote(.redif, cityID: "city-0010")
        #expect(quote.issue == "11 altın eksik. 50 insan gücü eksik.")
    }

    @Test func vacantProvinceAndModernFallback() throws {
        let map = theater(.plains)
        var emptyState = MilitaryEngine(theater: map).state
        emptyState.armies = [:]
        var historical = MilitaryEngine(theater: map, saved: emptyState)
        let quote = historical.recruitmentQuote(.redif, cityID: "city-0010")
        #expect(quote.issue == nil)
        let opening = try #require(historical.state.treasuries["ottoman"])
        _ = historical.recruit(.redif, province: 1, cityID: quote.cityID, orderToken: quote.orderToken)
        #expect(historical.state.armies.isEmpty && historical.upkeep("ottoman") == 0)
        #expect(historical.state.treasuries["ottoman"]?.gold == opening.gold - 31)
        #expect(historical.state.treasuries["ottoman"]?.manpower == opening.manpower - 500)
        historical.advanceDay()
        let snapshot = GameSnapshot(map: .init(scenario: .historical, center: .zero, zoom: 1, selection: nil),
            turn: 2, speed: 1, startDate: Date(timeIntervalSince1970: 0), military: [.historical: historical.state])
        let decoded = try GameSnapshot.decode(snapshot.encoded())
        let paid = historical.state.treasuries["ottoman"]
        historical = MilitaryEngine(theater: map, saved: decoded.military?[.historical])
        #expect(historical.restoredFromSave && historical.state.regimentTraining?.first?.remainingDays == 2)
        #expect(historical.state.treasuries["ottoman"]?.gold == paid?.gold)
        #expect(historical.state.treasuries["ottoman"]?.manpower == paid?.manpower)
        historical.advanceDay()
        #expect(historical.state.armies.isEmpty)
        let beforeCompletion = historical
        historical.advanceDay()
        let completion = DispatchNotice.issued(between: beforeCompletion, and: historical).filter { $0.armyID != nil }
        let notice = try #require(completion.first)
        #expect(completion.count == 1 && notice.body.contains("ordu kuruldu"))
        #expect(notice.armyID == historical.state.armies.keys.first && notice.recipient == "ottoman")
        let decodedNotice = try JSONDecoder().decode(DispatchNotice.self, from: JSONEncoder().encode(notice))
        #expect(decodedNotice == notice)
        #expect(historical.regimentCount("ottoman") == 1 && historical.upkeep("ottoman") == 0.9)
        #expect(historical.state.treasuryDay?.movements.contains { $0.title == "Ordu bakımı" } == false)
        let afterCompletion = historical
        historical.advanceDay()
        #expect(DispatchNotice.issued(between: afterCompletion, and: historical).allSatisfy { $0.armyID == nil })
        #expect(historical.state.treasuryDay?.movements.contains { $0.title == "Ordu bakımı" && $0.gold == -0.9 } == true)
        #expect(historical.regimentCount("ottoman") == 1)
        var modern = MilitaryEngine(theater: theater(.mountains, era: .modern))
        modern.switchPlayer(to: "ottoman")
        let before = modern.regimentCount(modern.state.player)
        let modernQuote = modern.recruitmentQuote(.infantry, in: 1)
        #expect(modernQuote.gold == 57 && modernQuote.trainingDays == 0)
        _ = modern.recruit(.infantry, province: 1)
        #expect(modern.regimentCount(modern.state.player) == before + 1 && modern.state.regimentTraining == nil)
    }
}
