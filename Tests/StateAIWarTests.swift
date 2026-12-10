import Foundation
import SpriteKit
import Testing
@testable import OttomanMap

@MainActor
struct StateAIWarTests {
    private let era = MapScenario.historical

    private func fixture(defender: String = "ottoman", linked: Bool = true) -> (MilitaryTheater, MilitaryState, CountryPair) {
        let provinces: [(String, String, Bool)] = [
            ("İstanbul", "ottoman", true), ("Kars", "russia", true),
            ("Sınır bölgesi", "russia", false), ("Belgrad", "serbia", true),
        ]
        let land = provinces.enumerated().map { index, info in
            MilitaryTerritory(id: index + 1, name: info.0, owner: info.1, ownerName: info.1,
                              center: CGPoint(x: index * 8, y: 0), population: 3_000_000,
                              income: 18, terrain: .plains, fort: 0, isCapital: info.2)
        }
        let theater = MilitaryTheater(era: era, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }),
                                      links: linked ? [2: [3], 3: [2]] : [:])
        let pair = CountryPair("russia", defender)
        var saved = MilitaryEngine(theater: theater).state
        saved.owners[3] = defender
        saved.relations = [pair: .init(score: -70, nextActionDay: 0)]
        return (theater, saved, pair)
    }

    private func advance(_ controller: MilitaryController, to day: Int) async throws {
        while controller.day < day {
            let committed = await withCheckedContinuation { continuation in
                controller.advanceDay(while: { true }) { continuation.resume(returning: $0) }
            }
            try #require(committed)
        }
    }

    private func restored(_ controller: MilitaryController, theater: MilitaryTheater) throws -> MilitaryController {
        let snapshot = GameSnapshot(map: .init(scenario: era, center: .zero, zoom: 1, selection: nil),
                                    turn: controller.day + 1, speed: 1, startDate: .init(timeIntervalSince1970: 0),
                                    military: controller.saves, dispatches: controller.dispatches)
        let decoded = try GameSnapshot.decode(snapshot.encoded())
        let copy = MilitaryController(restored: decoded.military ?? [:], confirmedEras: [era],
                                      dispatches: decoded.dispatches ?? [:], diplomacyEnabled: true, warAIEnabled: true)
        copy.activate(era) { theater }
        try #require(copy.engine?.restoredFromSave == true)
        return copy
    }

    @Test func declaresMovesOffersPeaceAndKeepsTheSavedArmistice() async throws {
        let (theater, saved, pair) = fixture()
        let initial = MilitaryController(restored: [era: saved], confirmedEras: [era], diplomacyEnabled: true, warAIEnabled: true)
        initial.activate(era) { theater }
        try await advance(initial, to: 1)
        let opened = try #require(initial.engine)
        let first = try #require(opened.relationRecord(pair).warPlan)
        #expect(first.openedDay == 1 && first.province == 3 && first.firstOrderDay == 1)
        let armyID = try #require(saved.armies.values.first { $0.owner == "russia" }?.id)
        let movement = try #require(opened.state.armies[armyID]?.movement)
        #expect(movement.destination == 3)
        #expect(initial.unreadNotices.filter { $0.title == "Savaş ilanı" }.count == 1)
        let markers = MilitaryMarkers()
        markers.rebuild(using: opened, player: "ottoman", selected: nil, dayProgress: 0)
        let labels = markers.children.flatMap(\.children).compactMap { ($0 as? SKLabelNode)?.attributedText?.string }
        #expect(!labels.contains("?") && labels.count == 1)

        var changed = opened.state
        changed.owners[3] = "serbia"
        var diverted = MilitaryEngine(theater: theater, saved: changed)
        diverted.advanceDay(warAI: true)
        #expect(diverted.state.armies[armyID]?.movement == nil)
        #expect(diverted.relationRecord(pair).warPlan?.assessment == .inaccessible)
        #expect(diverted.playerRequest?.peaceReason == .inaccessible)

        let resumed = try restored(initial, theater: theater)
        try await advance(resumed, to: 2)
        #expect(resumed.engine?.state.armies[armyID]?.movement?.remaining == movement.remaining - 1)
        #expect(resumed.unreadNotices.filter { $0.title == "Savaş ilanı" }.count == 1)

        for day in 3...25 {
            if resumed.engine?.playerRequest?.kind == .peace { break }
            try await advance(resumed, to: day)
        }
        let negotiation = try #require(resumed.engine?.playerRequest)
        let atGoal = try #require(resumed.engine?.relationRecord(pair).warPlan)
        #expect(resumed.engine?.limitedGoal(as: "russia", against: "ottoman")?.heldDays == 3)
        #expect(atGoal.objectiveDay == 13 && negotiation.day == 15 && negotiation.kind == .peace)
        #expect(resumed.engine?.state.owners[3] == "russia" && resumed.engine?.hostile("ottoman", "russia") == true)
        #expect(resumed.unreadNotices.filter { $0.title == "Bölge kaybedildi" }.count == 1)
        #expect(resumed.unreadNotices.filter { $0.title == "Barış haberi" }.isEmpty)
        let declined = try restored(resumed, theater: theater)
        #expect(declined.replyToDiplomacy(negotiation.id, accepted: false))
        #expect(declined.engine?.hostile("ottoman", "russia") == true)

        let accepted = try restored(resumed, theater: theater)
        #expect(accepted.replyToDiplomacy(negotiation.id, accepted: true))
        #expect(!accepted.replyToDiplomacy(negotiation.id, accepted: true))
        #expect(accepted.unreadNotices.filter { $0.title == "Barış haberi" }.count == 1)
        let closed = try #require(accepted.engine?.relationRecord(pair))
        #expect(closed.warPlan?.endedDay == 15 && closed.armisticeUntil == 27)
        let reloaded = try restored(accepted, theater: theater)
        try await advance(reloaded, to: 27)
        var treaty = try #require(reloaded.engine)
        _ = treaty.setWar(with: "russia", declared: true)
        _ = treaty.setWar(with: "ottoman", declared: true, as: "russia")
        #expect(!treaty.hostile("ottoman", "russia"))
        treaty.advanceDay()
        _ = treaty.setWar(with: "ottoman", declared: true, as: "russia")
        #expect(treaty.hostile("ottoman", "russia"))
        #expect(treaty.relationRecord(pair).pastWarPlans?.last?.endedDay == 15)
        print("War vs player · start 0 · declaration 1 · march 1 · goal \(atGoal.objectiveDay ?? 0) · peace \(closed.warPlan?.endedDay ?? 0)")
    }

    @Test func invalidatedPeaceOfferKeepsTheReviewInterval() throws {
        let (theater, saved, pair) = fixture()
        var engine = MilitaryEngine(theater: theater, saved: saved)
        engine.advanceDay(warAI: true)
        let offered = engine.proposePeace(from: "russia", to: "ottoman", reason: .stalled)
        try #require(offered != nil)
        var changed = engine.state
        changed.owners[3] = "serbia"
        engine = MilitaryEngine(theater: theater, saved: changed)
        engine.advanceDay(warAI: true)
        #expect(engine.relationRecord(pair).request == nil)
        #expect(engine.relationRecord(pair).nextActionDay == engine.state.day + CountryRelation.requestInterval)
        let duplicate = engine.proposePeace(from: "russia", to: "ottoman", reason: .inaccessible)
        #expect(duplicate == nil)
    }

    @Test func assuranceRouteAndBudgetEachPreventTheDeclaration() throws {
        let (theater, saved, pair) = fixture()
        let terms = DiplomaticRequest(sender: "russia", recipient: "ottoman", day: 0, kind: .assurance, offerID: nil)
        var waiting = saved
        waiting.relations?[pair]?.request = terms
        var assured = MilitaryEngine(theater: theater, saved: waiting)
        let accepted = assured.resolveRequest(terms, accepted: true, as: "ottoman", campaign: nil)
        #expect(accepted && assured.relationRecord(pair).score == -62)
        for _ in 1...12 { assured.advanceDay(warAI: true) }
        #expect(assured.state.wars.isEmpty && assured.relationRecord(pair).warPlan == nil)
        var noRoute = MilitaryEngine(theater: fixture(linked: false).0, saved: saved)
        noRoute.advanceDay(warAI: true)
        #expect(noRoute.state.wars.isEmpty)
        var poor = saved
        poor.treasuries["russia"]?.gold = 0
        var noFunds = MilitaryEngine(theater: theater, saved: poor)
        noFunds.advanceDay(warAI: true)
        #expect(noFunds.state.wars.isEmpty)
    }

    @Test func AIWarAndPeaceRequireBothSidesAndStayOutOfPlayerNews() throws {
        let (theater, saved, pair) = fixture(defender: "serbia")
        var engine = MilitaryEngine(theater: theater, saved: saved)
        var prior = engine
        for day in 1...15 {
            prior = engine
            engine.advanceDay(diplomacy: true, warAI: true)
            #expect(DispatchNotice.issued(between: prior, and: engine).isEmpty)
            if day == 1 {
                #expect(engine.hostile("russia", "serbia"))

            }
        }
        let plan = try #require(engine.relationRecord(pair).warPlan)
        #expect(plan.openedDay == 1 && plan.firstOrderDay == 1)
        #expect(plan.objectiveDay == 13 && plan.endedDay == 15 && !engine.hostile("russia", "serbia"))
        #expect(engine.relationRecord(pair).armisticeUntil == 27 && engine.playerRequest == nil)
        var strained = saved
        strained.treasuries["russia"]?.gold = -150
        var early = MilitaryEngine(theater: theater, saved: strained)
        let objective = StateWarPlan(attacker: "russia", province: 3, objective: .recover, openedDay: 0)
        _ = early.setWar(with: "serbia", declared: true, as: "russia", plan: objective)
        early.advanceDay(warAI: true)
        #expect(early.hostile("russia", "serbia"))
        #expect(early.relationRecord(pair).lastChange?.reason == .declined)
        #expect(early.relationRecord(pair).armisticeUntil == nil)
        print("War AI–AI · start 0 · declaration \(plan.openedDay) · march \(plan.firstOrderDay ?? 0) · goal \(plan.objectiveDay ?? 0) · peace \(plan.endedDay ?? 0)")
    }

    @Test func defendingCapitalUsesRealReinforcementCosts() throws {
        let (theater, original, _) = fixture()
        var state = original
        state.owners[3] = "russia"
        let army = try #require(state.armies.values.first { $0.owner == "russia" })
        state.armies[army.id]?.regiments[0].strength = 250
        var engine = MilitaryEngine(theater: theater, saved: state)
        _ = engine.setWar(with: "russia", declared: true)
        let forecast = try #require(engine.treasuryProjection().cash["russia"])
        engine.advanceDay(warAI: true)
        #expect(engine.state.armies[army.id]?.regiments[0].strength == 500)
        let cash = try #require(engine.state.treasuries["russia"]?.gold)
        #expect(abs(cash - (forecast - 22)) < 0.000001)
    }
}
