import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct StateAITests {
    private let era = MapScenario.historical

    private func theater() -> MilitaryTheater {
        let owners = ["ottoman", "russia", "serbia", "russia", "iran"]
        let land = owners.enumerated().map { index, owner in
            MilitaryTerritory(id: index + 1, name: "Bölge \(index + 1)", owner: owner, ownerName: owner,
                              center: CGPoint(x: index * 10, y: 0), population: 6_000_000,
                              income: 5.7, terrain: .plains, fort: 2, isCapital: index != 3)
        }
        return .init(era: era, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }),
                     links: [1: [2], 2: [1, 3, 4], 3: [2, 5], 4: [2], 5: [3]])
    }

    private static let recruitment = StateAI.Policy { view in
        guard [1, 3, 4].contains(view.day) else { return [] }
        return view.ownProvinces.reversed().map { .init(score: 1, order: .recruit(.regular, province: $0)) }
    }

    @Test func statesShareCommandsAndUseOnlyTheirOwnResources() throws {
        let map = theater()
        var opening = MilitaryEngine(theater: map).state
        opening.owners[5] = "serbia"
        let player = opening.player
        let playerArmy = try #require(opening.armies.values.first { $0.owner == player })
        var baseline = MilitaryEngine(theater: map, saved: opening)
        var engine = baseline
        baseline.advanceDay()
        engine.advanceDay(aiPolicy: Self.recruitment)

        for (owner, province) in [("russia", 2), ("serbia", 3)] {
            let old = try #require(baseline.state.treasuries[owner])
            let new = try #require(engine.state.treasuries[owner])
            let cost = Double(baseline.recruitmentPrice(.regular, owner: owner))
            #expect(new.gold == old.gold - cost)
            #expect(new.manpower == old.manpower - RegimentKind.regular.stats.manpower)
            #expect(engine.regimentCount(owner) == baseline.regimentCount(owner) + 1)
            #expect(engine.state.armies.values.first { $0.owner == owner && $0.province == province }?.regiments.count
                    == (baseline.state.armies.values.first { $0.owner == owner }?.regiments.count ?? 0) + 1)
            #expect(engine.state.stateAI?[owner]?.lastOrderDay == 1)
            print("AI \(owner) day 1 · \(old.gold) -> \(new.gold), manpower \(old.manpower) -> \(new.manpower)")
        }
        #expect(engine.state.stateAI?.keys.sorted() == ["russia", "serbia"])
        #expect(engine.state.treasuries[player]?.gold == baseline.state.treasuries[player]?.gold)
        #expect(engine.state.treasuryDay == baseline.state.treasuryDay && engine.state.treasuryDay?.reconciles == true)
        #expect(engine.state.treasuryPending == nil)
        #expect(engine.state.armies[playerArmy.id]?.strength == playerArmy.strength)
        #expect(engine.state.player == player)

        let prior = try #require(engine.state.stateAI?["russia"])
        let view = try #require(engine.stateObservation(for: "russia", memory: prior))
        #expect(view.armies.allSatisfy { $0.owner == "russia" })
        #expect(Set(view.localEconomies.keys) == [2, 4])
        #expect(view.owners[1] == player && view.relations[player] != nil)
        #expect(engine.stateObservation(for: player, memory: prior) == nil)
        #expect(engine.stateObservation(for: "iran", memory: prior) == nil)
        let russianGold = engine.state.treasuries["russia"]?.gold
        engine.evaluateStates(campaign: nil, policy: Self.recruitment)
        #expect(engine.state.treasuries["russia"]?.gold == russianGold)

        #expect(engine.recruitmentIssue(.regular, in: 1, as: "russia") != nil)
        #expect(engine.constructionIssue(.tax, in: 1, as: "russia") != nil)
        #expect(engine.constructionIssue(.tax, in: 2, as: "russia") == nil)
        _ = engine.construct(.tax, in: 2, as: "russia")
        #expect(engine.constructionProject(.tax, in: 2)?.remainingDays == engine.constructionEstimate(.tax, in: 2).duration)
        let byId = try #require(view.armies.first?.id)
        if case .accepted = engine.order(byId, to: 1, as: "russia") { Issue.record("Barışta sınır geçildi") }
        if case .accepted = engine.order(byId, to: 4, as: player) { Issue.record("Yabancı orduya emir verildi") }
        let quote = try #require(engine.diplomaticQuote(.improve, toward: "serbia", as: "russia"))
        let beforeGesture = try #require(engine.state.treasuries["russia"]?.gold)
        _ = engine.perform(.improve, toward: "serbia", as: "russia")
        #expect(engine.state.treasuries["russia"]?.gold == beforeGesture - Double(quote.cost))
        _ = engine.setWar(with: "serbia", declared: true, as: "russia")
        #expect(engine.hostile("russia", "serbia") && !engine.hostile(player, "serbia"))
        _ = engine.setWar(with: "serbia", declared: false, as: "russia")
        #expect(!engine.hostile("russia", "serbia"))
        #expect(engine.state.treasuryDay == baseline.state.treasuryDay && engine.state.treasuryPending == nil)
        engine.switchPlayer(to: "russia")
        #expect(engine.state.stateAI?["russia"] == nil)
    }

    @Test func replayIsStableThroughSpeedPauseReloadAndDiscardedTick() async throws {
        let map = theater()
        // An old free-play save has no AI state, even though several days have elapsed.
        var old = MilitaryEngine(theater: map).state
        old.day = 2
        let pose = MapSessionState(scenario: era, center: .zero, zoom: 1, selection: nil)
        let legacy = GameSnapshot(map: pose, turn: 3, speed: 1, startDate: Date(timeIntervalSince1970: 0),
                                  military: [era: old])
        let decoded = try GameSnapshot.decode(legacy.encoded())
        #expect(decoded.military?[era]?.stateAI == nil && decoded.campaign == nil)

        func restore(_ snapshot: GameSnapshot) -> MilitaryController {
            let controller = MilitaryController(restored: snapshot.military ?? [:], confirmedEras: [era], aiPolicy: Self.recruitment)
            controller.activate(era) { map }
            return controller
        }

        func tick(to day: Int, controller: MilitaryController, clock: StrategyClock, duringTick: (() -> Void)? = nil) async throws {
            var command = duringTick
            clock.resolveDay = { canCommit, finish in
                controller.advanceDay(while: canCommit, completion: finish)
                command?()
                command = nil
            }
            clock.playing = true
            for _ in 0..<100 {
                if controller.day == day { break }
                let previous = clock.turn
                clock.tick()
                if clock.dayProgress >= 1 {
                    for _ in 0..<300 {
                        if clock.turn != previous { break }
                        try await Task.sleep(nanoseconds: 2_000_000)
                    }
                    try #require(clock.turn == previous + 1)
                }
            }
            try #require(controller.day == day)
            clock.playing = false
        }

        let normal = restore(decoded)
        let delayed = restore(decoded)
        let standard = StrategyClock(snapshot: decoded)
        let fast = StrategyClock(snapshot: decoded)
        fast.cycleSpeed()
        fast.cycleSpeed()
        fast.tick()
        #expect(delayed.day == 2 && delayed.engine?.state.stateAI == nil)
        #expect(delayed.engine?.restoredFromSave == true)
        let playerArmy = try #require(delayed.ownArmies(in: 1).first?.id)
        delayed.selectMapArmy(playerArmy)

        var mayCommit = true
        let committed = await withCheckedContinuation { continuation in
            delayed.advanceDay(while: { mayCommit }) { continuation.resume(returning: $0) }
            mayCommit = false
        }
        #expect(!committed && delayed.day == 2 && delayed.engine?.state.stateAI == nil)
        try await tick(to: 3, controller: delayed, clock: fast)
        #expect(delayed.selectedArmy == playerArmy && delayed.selectedProvince == 1)
        #expect(delayed.engine?.state.stateAI?["russia"]?.lastOrderDay == 3)
        #expect(delayed.engine?.regimentCount("russia") == MilitaryEngine(theater: map).regimentCount("russia") + 1)

        let save = GameSnapshot(map: pose, turn: fast.turn, speed: fast.speed, startDate: fast.startDate,
                                military: delayed.saves, dayProgress: fast.dayProgress)
        let roundTrip = try GameSnapshot.decode(save.encoded())
        let resumed = restore(roundTrip)
        resumed.observeProvince(1)
        try await tick(to: 5, controller: resumed, clock: StrategyClock(snapshot: roundTrip)) {
            resumed.construct(.tax)
        }
        try await tick(to: 3, controller: normal, clock: standard)
        normal.observeProvince(1)
        normal.construct(.tax)
        try await tick(to: 5, controller: normal, clock: standard)
        let slowState = try #require(normal.engine?.state)
        let fastState = try #require(resumed.engine?.state)
        #expect(slowState.stateAI == fastState.stateAI)
        #expect(slowState.treasuries.mapValues(\.gold) == fastState.treasuries.mapValues(\.gold))
        #expect(slowState.treasuries.mapValues(\.manpower) == fastState.treasuries.mapValues(\.manpower))
        #expect(slowState.armies.mapValues { $0.regiments.map(\.kind) } == fastState.armies.mapValues { $0.regiments.map(\.kind) })
        #expect(slowState.treasuryDay == fastState.treasuryDay)
        #expect(resumed.engine?.constructionProject(.tax, in: 1)?.remainingDays
                == EconomicBuilding.tax.constructionDays(currentLevel: 0) - 2)
        #expect(resumed.engine?.regimentCount("russia") == MilitaryEngine(theater: map).regimentCount("russia") + 2)
    }
}
