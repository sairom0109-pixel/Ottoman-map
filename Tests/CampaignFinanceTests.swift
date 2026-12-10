import Foundation
import Testing
@testable import OttomanMap

struct CampaignFinanceTests {
    @Test func rumeliTwelveDaysAndFourInterruptedDays() throws {
        for closed in [0, 4] {
            var engine = try fixture()
            let opened = engine.signOffer("rumeli-vienna-trade")
            #expect(opened && gold(engine) == 70)
            #expect(engine.state.finance?.contracts["rumeli-vienna"]?.firstDay == 1)
            #expect(engine.state.finance?.contracts["rumeli-vienna"]?.lastDay == 12)
            for day in 1...12 {
                if closed != 0 && day == 4 { _ = engine.setWar(with: "austria-hungary", declared: true) }
                if closed != 0 && day == 8 { _ = engine.setWar(with: "austria-hungary", declared: false) }
                let expected = closed != 0 && (4...7).contains(day) ? 0.0 : 4.0
                let before = gold(engine)
                #expect(engine.dailyBalance(for: "ottoman") == expected)
                engine.advanceDay()
                #expect(gold(engine) - before == expected)
            }
            #expect(gold(engine) == (closed == 0 ? 118 : 102))
            #expect(engine.state.finance?.contracts["rumeli-vienna"]?.collectedDays == 12 - closed)
            #expect(gold(engine, "austria-hungary") == Double(112 - closed))
            print("Rumeli \(closed) interrupted days: 100 -> 70 -> \(gold(engine))")
            engine.advanceDay()
            #expect(gold(engine) == (closed == 0 ? 118 : 102))
        }
        var high = try fixture()
        let opened = high.signOffer("rumeli-vienna-high-tariff")
        #expect(opened && high.dailyBalance(for: "ottoman") == 0)
        high.advanceDay()
        #expect(gold(high) == 70)
        high.addGoodwill(20, toward: "austria-hungary")
        #expect(high.dailyBalance(for: "ottoman") == 7)
    }

    @Test func buildingCompletesAfterCollectionAndAddsCustomsSeparately() throws {
        var engine = try fixture(gold: 300)
        let signed = engine.signOffer("rumeli-vienna-trade")
        #expect(signed)
        _ = engine.construct(.trade, in: 1)
        #expect(gold(engine) == 200)
        for _ in 1...6 { engine.advanceDay() }
        #expect(engine.buildingLevels(in: 1).isEmpty)
        let beforeCompletion = gold(engine)
        engine.advanceDay()
        #expect(engine.buildingLevels(in: 1)[.trade] == 1)
        #expect(beforeCompletion == 224 && gold(engine) == 228)
        let next = try #require(engine.treasuryProjection().accounts["ottoman"])
        #expect(next.centerShare == 4.5 && next.customs == 6 && next.partnerSharePaid == 1.2)
        engine.advanceDay()
        #expect(abs(gold(engine) - 237.3) < 0.000001)
        print("Building: day 7 224 -> 228, day 8 228 -> \(gold(engine))")
    }

    @Test func egyptRemittanceAndCaptureUseTheOpeningOwnerOfTheDay() throws {
        var engine = try fixture(egyptIncome: 10, occupy: (3, "russia"), siegeProgress: 99)
        #expect(engine.regionalRevenue(in: 3).produced == 10 && engine.regionalRevenue(in: 3).treasury == 4)
        #expect(engine.dailyBalance(for: "ottoman") == 4)
        let russianBefore = gold(engine, "russia")
        engine.advanceDay()
        #expect(engine.state.owners[3] == "russia")
        #expect(gold(engine) == 104)
        #expect(engine.regionalRevenue(in: 3).treasury == 10)
        let russianOnCapture = gold(engine, "russia")
        let forecast = engine.dailyBalance(for: "russia")
        engine.advanceDay()
        #expect(gold(engine) == 104)
        #expect(abs(gold(engine, "russia") - russianOnCapture - forecast) < 0.000001)
        print("Egypt: Ottoman 100 -> 104 -> 104, Russia \(russianBefore) -> \(russianOnCapture) -> \(gold(engine, "russia"))")

        var route = try fixture(occupy: (1, "russia"))
        let signed = route.signOffer("rumeli-vienna-trade")
        #expect(signed)
        route.advanceDay()
        #expect(route.state.sieges[1] != nil)
        #expect(gold(route) == 74)
        for _ in 0..<50 where route.state.owners[1] != "russia" { route.advanceDay() }
        #expect(route.state.owners[1] == "russia")
        #expect(gold(route) == 74)
        #expect(route.dailyBalance(for: "ottoman") == 0)
        print("Rumeli siege and capture: 70 -> 74 on siege day -> \(gold(route)) on capture")

        var earlyCapture = try fixture(occupy: (1, "russia"), siegeProgress: 99)
        let earlySigned = earlyCapture.signOffer("rumeli-vienna-trade")
        #expect(earlySigned)
        earlyCapture.advanceDay()
        #expect(earlyCapture.state.owners[1] == "russia" && earlyCapture.state.sieges[1] == nil)
        earlyCapture.advanceDay()
        #expect(gold(earlyCapture) == 70)
    }

    @Test func loanReserveMaturityAndRestore() throws {
        let definition = try CampaignDefinition.load(id: CampaignDefinition.featuredID)
        var engine = try fixture()
        engine.registerDebt(id: "winter-credit/borrow", title: "Avans", principal: 120, repayment: 165, due: 3, advance: true)
        #expect(engine.fiscalGold(for: "ottoman") == 55)
        let reserved = engine.moveCrisisReserve(by: 20)
        #expect(reserved && gold(engine) == 200 && engine.state.finance?.reserve == 20)
        #expect(engine.fiscalGold(for: "ottoman") == 55)
        engine.advanceDay()
        engine.advanceDay()
        var due = try roundTrip(engine, definition: definition)
        let forecast = try #require(due.treasuryProjection().accounts["ottoman"])
        #expect(forecast.principal == 120 && forecast.interest == 45 && forecast.reserveUsed == 20)
        #expect(forecast.operatingBalance == 0 && forecast.cashChange == -145)
        due.advanceDay()
        #expect(gold(due) == 55 && due.state.finance?.reserve == 0)
        var paid = try roundTrip(due, definition: definition)
        paid.advanceDay()
        #expect(gold(paid) == 55 && paid.state.finance?.lastProcessedDay == 4)
        #expect(paid.state.finance?.postings.filter { $0.kind == .debt }.count == 1)
        print("Maturity: cash 200 and reserve 20 -> cash 55 and reserve 0 -> reloaded cash \(gold(paid))")

        var short = try fixture(gold: 0)
        short.registerDebt(id: "winter-credit/borrow", title: "Avans", principal: 120, repayment: 165, due: 1, advance: true)
        short.advanceDay()
        #expect(gold(short) == 0)
        #expect(short.state.finance?.debts["winter-credit/borrow"]?.outstanding == 45)
        #expect(short.state.finance?.debts["winter-credit/borrow"]?.nextDueDay == 4)
        #expect(short.state.finance?.postings.last?.detail.contains("ek faizsiz") == true)
        #expect(short.fiscalGold(for: "ottoman") == -45)
    }

    @Test func peaceRequiresActualFightingAndAcceptedTermsAndConservesGold() throws {
        let definition = try CampaignDefinition.load(id: CampaignDefinition.featuredID)
        let pair = CountryPair("ottoman", "russia")
        var emptyWar = try fixture()
        _ = emptyWar.setWar(with: "russia", declared: true)
        #expect(emptyWar.peaceTerms(with: "russia") == nil)
        _ = emptyWar.setWar(with: "russia", declared: false)
        #expect(emptyWar.state.finance?.settlements.isEmpty == true)

        for (province, victor, loser, payerGold) in [(5, "ottoman", "russia", 100.0), (1, "russia", "ottoman", 5.0)] {
            var fighting = try fixture(occupy: (province, victor), siegeProgress: 99)
            fighting.advanceDay()
            #expect(fighting.state.owners[province] == victor)
            let terms = try #require(fighting.peaceTerms(with: "russia"))
            #expect(terms.payer == loser && terms.recipient == victor)
            // Isolate the peace transfer from operating income and troop maintenance.
            var state = fighting.state
            state.armies.removeAll()
            state.treasuries[loser]?.gold = payerGold
            state.treasuries[victor]?.gold = 100
            var engine = MilitaryEngine(theater: fighting.theater, saved: state, campaign: definition)
            var plain = engine
            _ = plain.setWar(with: "russia", declared: false)
            plain.advanceDay()
            #expect(plain.state.finance?.settlements.isEmpty == true)
            #expect(gold(plain, loser) == payerGold)

            _ = engine.setWar(with: "russia", declared: false, acceptedTerms: terms)
            let before = gold(engine, loser) + gold(engine, victor)
            let amount = min(12, payerGold)
            engine = try roundTrip(engine, definition: definition)
            engine.advanceDay()
            #expect(gold(engine, loser) == payerGold - amount)
            #expect(gold(engine, victor) == 100 + amount)
            #expect(gold(engine, loser) + gold(engine, victor) == before)
            #expect(engine.state.finance?.settlements[pair]?.uncollected == 12 - amount)
            print("Indemnity \(loser) -> \(victor): \(payerGold)/100 -> \(gold(engine, loser))/\(gold(engine, victor)), sum \(before)")
            _ = engine.setWar(with: "russia", declared: true)
            _ = engine.setWar(with: "russia", declared: false, acceptedTerms: terms)
            #expect(engine.hostile("ottoman", "russia"))
            _ = engine.setWar(with: "russia", declared: false)
            for _ in 0..<7 { engine.advanceDay() }
            #expect(engine.state.finance?.settlements[pair]?.remaining == 0)
            #expect(engine.state.finance?.postings.filter { $0.kind == .indemnity }.count == 3)
        }
    }

    @Test func continuationKeepsCalendarAndFreePlayUsesApplicableRemittance() throws {
        let definition = try CampaignDefinition.load(id: CampaignDefinition.featuredID)
        let original = try fixture()
        var state = original.state
        state.day = 46
        state.finance?.lastProcessedDay = 46
        var engine = MilitaryEngine(theater: original.theater, saved: state, campaign: definition)
        let signed = engine.signOffer("rumeli-vienna-trade")
        #expect(signed)
        engine.registerDebt(id: "future", title: "Borç", principal: 20, repayment: 22, due: 51, advance: true)
        engine.advanceDay()
        engine.advanceDay()
        let progress = CampaignProgress(id: definition.id, outcome: .success)
        let end = snapshot(engine, campaign: progress)
        let continued = try #require(end.continuingAfterCampaign())
        let loaded = try GameSnapshot.decode(continued.encoded())
        #expect(loaded.continuedCampaignID == definition.id && loaded.campaign == nil)
        var resumed = MilitaryEngine(theater: engine.theater, saved: loaded.military?[.historical], campaign: definition)
        #expect(resumed.restoredFromSave && gold(resumed) == 98)
        #expect(resumed.state.finance?.contracts["rumeli-vienna"]?.lastDay == 58)
        resumed.advanceDay()
        resumed.advanceDay()
        resumed.advanceDay()
        #expect(gold(resumed) == 88 && resumed.state.finance?.debts["future"]?.outstanding == 0)
        #expect(resumed.state.finance?.postings.filter { $0.kind == .contract }.count == 1)
        let fundedOpening = try fixture(egyptIncome: 10)
        var fundedState = fundedOpening.state
        fundedState.day = 48
        fundedState.finance?.lastProcessedDay = 48
        var funded = MilitaryEngine(theater: fundedOpening.theater, saved: fundedState, campaign: definition)
        funded.commitRegionalPriority(.advance, province: 3, as: "ottoman")
        let branch = try #require(snapshot(funded, campaign: progress).continuingAfterCampaign())
        let persisted = try #require(GameSnapshot.decode(branch.encoded()).military?[.historical])
        var continuing = MilitaryEngine(theater: funded.theater, saved: persisted, campaign: definition)
        #expect(continuing.restoredFromSave && continuing.state.regionalCommitments?[3]?.due == 54)
        for _ in 1...6 { continuing.advanceDay() }
        #expect(continuing.state.regionalCommitments?.isEmpty == true && continuing.state.regionalOutcomes?.count == 1)
        let orphan = GameSnapshot(map: loaded.map, turn: loaded.turn, speed: loaded.speed, startDate: loaded.startDate,
                                  military: loaded.military)
        #expect(throws: (any Error).self) { try GameSnapshot.decode(orphan.encoded()) }

        let serbia = try CampaignDefinition.load(id: CampaignDefinition.serbiaID)
        let wrongRole = MilitaryEngine(theater: engine.theater, saved: resumed.state, campaign: serbia)
        #expect(!wrongRole.restoredFromSave && wrongRole.state.finance?.contracts.isEmpty == true)

        for era in MapScenario.allCases {
            var game = try fixture(era: era, gold: 200, egyptIncome: 10, rumeliIncome: 2, enabled: false)
            _ = game.construct(.tax, in: 1)
            _ = game.perform(.improve, toward: "austria-hungary")
            let start = gold(game)
            #expect(start == (era == .historical ? 99 : 100))
            for day in 1...10 {
                let expected = (day <= 8 ? 12.0 : 14.0) - (era == .historical ? 6 : 0)
                #expect(game.dailyBalance(for: "ottoman") == expected)
                let before = gold(game)
                game.advanceDay()
                #expect(gold(game) - before == expected)
            }
            #expect(game.state.finance == nil && gold(game) == start + (era == .historical ? 64 : 124))
            print("Free play \(era.rawValue): post-orders \(start) -> day 10 \(gold(game))")
        }
    }

    @Test func economicAIUsesOnlyApplicableSpecialtiesAndKeepsCashForInstallments() throws {
        var pending = try fixture(gold: 130)
        pending.registerDebt(id: "test-debt", title: "Borç", principal: 30, repayment: 40, due: 4, advance: false)
        let reserved = pending.moveCrisisReserve(by: 15)
        #expect(reserved)
        _ = pending.setWar(with: "russia", declared: true)
        pending.recordConflict("ottoman", "russia", captures: 1)
        let terms = try #require(pending.peaceTerms(with: "russia"))
        _ = pending.setWar(with: "russia", declared: false, acceptedTerms: terms)
        #expect(pending.cashObligations(for: "ottoman", through: 3) == 0)
        #expect(pending.cashObligations(for: "ottoman", through: 4) == 25)
        #expect(pending.cashObligations(for: "russia", through: 4) == 24)
        #expect(pending.cashObligations(for: "austria-hungary", through: 8) == 0)
        pending.advanceDay(aiPolicy: .economy)
        #expect(gold(pending, "russia") == 118 && pending.state.construction?[5] == nil)
        #expect(pending.cashObligations(for: "russia", through: 8) == 24)
        var ordinary = try fixture(gold: 118, enabled: false)
        ordinary.advanceDay(aiPolicy: .economy)
        #expect(gold(ordinary, "russia") == 38 && ordinary.constructionProject(.tax, in: 5) != nil)
        #expect(ordinary.cashObligations(for: "russia", through: 8) == 0)

        let definition = try CampaignDefinition.load(id: CampaignDefinition.featuredID)
        var regions = try fixture(gold: 200, egyptIncome: 10).state
        regions.owners[1] = "russia"
        let restored = MilitaryEngine(theater: pending.theater, saved: regions, campaign: definition)
        let memory = StateAIMemory(goal: .stability, lastEvaluatedDay: 0, lastOrderDay: nil)
        let quote = try #require(restored.stateObservation(for: "russia", memory: memory)?.localEconomies[1]?.estimates[.trade])
        #expect(quote.cost == 70 && quote.duration == 7 && quote.treasuryDailyGain == 4.5 && quote.paybackDays == 23)
        #expect(restored.constructionEstimate(.tax, in: 3).treasuryDailyGain == 0.8)
        let modern = try fixture(era: .modern)
        #expect(modern.constructionEstimate(.trade, in: 1).cost == 140)
        #expect(modern.constructionEstimate(.trade, in: 1).treasuryDailyGain == 3)
    }

    @Test func continuedDiplomacySignsOnlyItsExistingTradeContract() throws {
        let base = try fixture()
        let definition = try CampaignDefinition.load(id: CampaignDefinition.featuredID)
        let theater = MilitaryTheater(era: .historical, territories: base.theater.territories,
                                      links: [1: [2], 2: [1]], provinceIDsByKey: base.theater.provinceIDsByKey)
        var engine = MilitaryEngine(theater: theater, saved: base.state, campaign: definition)
        for _ in 1...3 { engine.advanceDay(diplomacy: true) }
        let request = try #require(engine.playerRequest)
        #expect(request.offerID == "rumeli-vienna-trade" && engine.requestCost(request) == 30)
        let approved = engine.resolveRequest(request, accepted: true, as: "ottoman", campaign: nil)
        let replayed = engine.resolveRequest(request, accepted: true, as: "ottoman", campaign: nil)
        #expect(approved && !replayed)
        #expect(gold(engine) == 70)
        #expect(engine.state.finance?.contracts["rumeli-vienna"]?.firstDay == 4)
        engine.advanceDay()
        #expect(gold(engine) == 74 && gold(engine, "austria-hungary") == 101)
    }

    @Test func negotiatedPeaceUsesTheExistingInstallmentsFromTheAcceptanceDay() throws {
        var engine = try fixture()
        _ = engine.setWar(with: "russia", declared: true)
        engine.recordConflict("russia", "ottoman", captures: 1)
        let pending = engine.proposePeace(from: "russia", to: "ottoman", reason: .secured)
        let request = try #require(pending)
        #expect(request.peaceTerms?.payer == "ottoman")
        engine.advanceDay()
        let accepted = engine.resolveRequest(request, accepted: true, as: "ottoman", campaign: nil)
        let repeated = engine.resolveRequest(request, accepted: true, as: "ottoman", campaign: nil)
        #expect(accepted && !repeated && !engine.hostile("ottoman", "russia"))
        let pair = CountryPair("ottoman", "russia")
        #expect(engine.state.finance?.settlements[pair]?.nextDueDay == 2)
        engine.advanceDay()
        #expect(gold(engine) == 88 && gold(engine, "russia") == 112)
        #expect(engine.state.finance?.settlements[pair]?.paid == 12)
    }

    private func gold(_ engine: MilitaryEngine, _ owner: String = "ottoman") -> Double {
        engine.state.treasuries[owner]?.gold ?? 0
    }

    private func fixture(era: MapScenario = .historical, gold: Double = 100, egyptIncome: Double = 0,
                         rumeliIncome: Double = 0, occupy: (Int, String)? = nil, siegeProgress: Double? = nil,
                         enabled: Bool = true) throws -> MilitaryEngine {
        let definition = try CampaignDefinition.load(id: CampaignDefinition.featuredID)
        let keys = ["osmanli-rumeli", "avusturya-macaristan", "misir", "anadolu", "rusya-avrupa"]
        let powers = ["ottoman", "austria-hungary", "ottoman", "ottoman", "russia"]
        let territories = keys.indices.map { index in
            MilitaryTerritory(id: index + 1, name: keys[index], owner: powers[index], ownerName: powers[index],
                              center: .zero, population: 0, income: index == 2 ? egyptIncome : index == 0 ? rumeliIncome : 0,
                              terrain: .plains, fort: 0, isCapital: true)
        }
        let theater = MilitaryTheater(era: era, territories: Dictionary(uniqueKeysWithValues: territories.map { ($0.id, $0) }),
                                      links: [:], provinceIDsByKey: Dictionary(uniqueKeysWithValues: zip(keys, 1...5)))
        var state = MilitaryEngine(theater: theater).state
        state.player = "ottoman"
        state.armies.removeAll()
        for owner in state.treasuries.keys { state.treasuries[owner]?.gold = gold }
        if let (province, attacker) = occupy {
            let defender = try #require(state.owners[province])
            state.wars.insert(CountryPair(attacker, defender))
            state.armies[1] = MilitaryArmy(id: 1, owner: attacker, province: province, regiments: [Regiment(.regular)])
            if let siegeProgress { state.sieges[province] = MilitarySiege(attacker: attacker, progress: siegeProgress) }
        }
        let engine = MilitaryEngine(theater: theater, saved: state, campaign: enabled ? definition : nil)
        #expect(engine.restoredFromSave)
        return engine
    }

    private func snapshot(_ engine: MilitaryEngine, campaign: CampaignProgress? = nil) -> GameSnapshot {
        let map = MapSessionState(scenario: engine.theater.era, center: .zero, zoom: 1, selection: nil)
        return GameSnapshot(map: map, turn: engine.state.day + 1, speed: 1, startDate: Date(),
                            military: [map.scenario: engine.state], campaign: campaign,
                            continuedCampaignID: campaign == nil ? engine.state.finance?.campaignID : nil)
    }

    private func roundTrip(_ engine: MilitaryEngine, definition: CampaignDefinition) throws -> MilitaryEngine {
        let loaded = try GameSnapshot.decode(snapshot(engine).encoded())
        let restored = MilitaryEngine(theater: engine.theater, saved: loaded.military?[engine.theater.era], campaign: definition)
        #expect(restored.restoredFromSave)
        return restored
    }
}
