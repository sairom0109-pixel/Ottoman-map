import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct BilateralDiplomacyTests {
    private let era = MapScenario.historical

    private func fixture(pair: CountryPair, score: Int, links: [Int: Set<Int>] = [1: [2], 2: [1]]) -> (MilitaryTheater, MilitaryState) {
        let provinces = ["ottoman", "russia", "serbia"].enumerated().map { index, owner in
            MilitaryTerritory(id: index + 1, name: owner, owner: owner, ownerName: owner,
                              center: CGPoint(x: index * 7, y: 0), population: 3_000_000,
                              income: 10, terrain: .plains, fort: 1, isCapital: true)
        }
        let theater = MilitaryTheater(era: era, territories: Dictionary(uniqueKeysWithValues: provinces.map { ($0.id, $0) }), links: links)
        var saved = MilitaryEngine(theater: theater).state
        saved.relations = [pair: .init(score: score, nextActionDay: 0)]
        return (theater, saved)
    }

    private func advance(_ controller: MilitaryController, to day: Int) async throws {
        while controller.day < day {
            let committed = await withCheckedContinuation { continuation in
                controller.advanceDay(while: { true }) { continuation.resume(returning: $0) }
            }
            try #require(committed)
        }
    }

    @Test func samePendingRequestCanReconcileOrEscalateAfterReload() async throws {
        let pair = CountryPair("ottoman", "russia")
        let (theater, opening) = fixture(pair: pair, score: -24)
        let initial = MilitaryController(restored: [era: opening], confirmedEras: [era], diplomacyEnabled: true)
        initial.activate(era) { theater }
        try await advance(initial, to: 3)
        let request = try #require(initial.engine?.playerRequest)
        #expect(request.kind == .assurance && request.day == 3 && request.deadline == 9)
        let notice = try #require(initial.unreadNotices.first)
        #expect(initial.unreadNotices.count == 1 && notice.diplomaticRequestID == request.id)
        #expect(initial.openDiplomacyFirman(from: "russia"))
        initial.clearRequestedNotice()
        initial.acknowledgeNotice(notice.id)
        #expect(initial.unreadNotices.first == notice)
        let snapshot = GameSnapshot(map: .init(scenario: era, center: .zero, zoom: 1, selection: nil), turn: 4,
                                    speed: 1, startDate: Date(timeIntervalSince1970: 0),
                                    military: initial.saves, dispatches: initial.dispatches)
        let saved = try GameSnapshot.decode(snapshot.encoded())
        for accepted in [true, false] {
            let branch = MilitaryController(restored: saved.military ?? [:], confirmedEras: [era],
                                            dispatches: saved.dispatches ?? [:], diplomacyEnabled: true)
            branch.activate(era) { theater }
            #expect(branch.engine?.restoredFromSave == true)
            #expect(branch.unreadNotices == [notice])
            let before = try #require(branch.engine?.state.treasuries["ottoman"]?.gold)
            let decided = branch.replyToDiplomacy(request.id, accepted: accepted)
            let duplicate = branch.replyToDiplomacy(request.id, accepted: accepted)
            #expect(decided && !duplicate && branch.unreadNotices.isEmpty)
            let engine = try #require(branch.engine)
            let changed = try #require(engine.relation(between: "ottoman", and: "russia")?.lastChange)
            #expect(engine.relation(between: "ottoman", and: "russia")?.score == (accepted ? -16 : -31))
            #expect(changed.day == 3 && changed.change == (accepted ? 8 : -7))
            #expect(changed.reason == (accepted ? .acceptedAssurance : .declined))
            let after = try #require(engine.state.treasuries["ottoman"]?.gold)
            #expect(after == before - (accepted ? 12 : 0))
            #expect(engine.state.treasuryPending?.movements.filter { $0.title == "Diplomatik güvence" }.count == (accepted ? 1 : nil))
            print("Diplomacy \(changed.day) · \(changed.reason.title) · -24 -> \(accepted ? -16 : -31) · cash \(before) -> \(after)")
            if accepted {
                var blocked = engine
                _ = blocked.setWar(with: "russia", declared: true)
                _ = blocked.setWar(with: "ottoman", declared: true, as: "russia")
                #expect(!blocked.hostile("ottoman", "russia"))
                for _ in 4...7 { blocked.advanceDay() }
                _ = blocked.perform(.protest, toward: "russia")
                _ = blocked.perform(.protest, toward: "russia")
                #expect(blocked.relationRecord(pair).assurance?.breached == true)
                #expect(blocked.relationRecord(pair).lastChange?.reason == .breached)
                #expect(blocked.relationRecord(pair).recentChanges?.filter { $0.reason == .breached }.count == 1)
                while blocked.state.day < 16 { blocked.advanceDay() }
                #expect(blocked.relationRecord(pair).lastChange?.reason == .breached)
                try await advance(branch, to: 16)
                #expect(branch.engine?.relationRecord(pair).lastChange?.reason == .fulfilled)
                #expect(branch.engine?.relation(between: "ottoman", and: "russia")?.score == -12)
                #expect(branch.engine?.warRestriction(as: "russia", against: "ottoman", campaign: nil) == nil)
            }
        }

        try await advance(initial, to: 10)
        #expect(initial.unreadNotices.isEmpty)
        #expect(initial.engine?.relationRecord(pair).lastChange?.reason == .expired)
        #expect(initial.engine?.relation(between: "ottoman", and: "russia")?.score == -28)
    }

    @Test func twoAIStatesActOnceWithoutPlayerNews() async throws {
        let pair = CountryPair("russia", "serbia")
        let (theater, opening) = fixture(pair: pair, score: 18, links: [2: [3], 3: [2]])
        let controller = MilitaryController(restored: [era: opening], confirmedEras: [era], diplomacyEnabled: true)
        controller.activate(era) { theater }
        try await advance(controller, to: 3)
        let engine = try #require(controller.engine)
        let record = engine.relationRecord(pair)
        #expect(record.score == 26 && record.recentChanges?.count == 1)
        #expect(record.lastChange?.reason == .acceptedTrade && record.lastChange?.day == 3)
        #expect(controller.unreadNotices.isEmpty && engine.state.finance == nil)
        print("AI–AI day 3 · \(RelationChange.Reason.acceptedTrade.title) · 18 -> \(record.score)")
        var replay = engine
        replay.advanceDiplomacy(campaign: nil, proposes: true)
        #expect(replay.relationRecord(pair).score == record.score)
        for _ in 4...40 { replay.advanceDay() }
        #expect(replay.relationRecord(pair).recentChanges?.isEmpty == true)
        #expect(replay.relationRecord(pair).lastChange?.day == 3)
    }

    @Test func actualBattleIsRecordedOnceAndPeaceRecordsItsOwnChange() throws {
        let pair = CountryPair("russia", "ottoman")
        let (theater, opening) = fixture(pair: pair, score: -24)
        var saved = opening
        let invader = try #require(saved.armies.values.first { $0.owner == "russia" })
        saved.armies[invader.id]?.province = 1
        var engine = MilitaryEngine(theater: theater, saved: saved)
        _ = engine.setWar(with: "russia", declared: true)
        #expect(engine.relationRecord(pair).lastChange?.change == -56)
        engine.advanceDay()
        #expect(engine.relationRecord(pair).lastChange?.reason == .battle)
        #expect(engine.relationRecord(pair).score == -85)
        engine.advanceDay()
        #expect(engine.relationRecord(pair).recentChanges?.filter { $0.reason == .battle }.count == 1)
        _ = engine.setWar(with: "russia", declared: false)
        #expect(engine.relationRecord(pair).lastChange?.reason == .peace)
        #expect(engine.relationRecord(pair).score == -50)
    }

    @Test func scenarioPriorityAndContinuedTruceKeepTheirScope() throws {
        let pair = CountryPair("russia", "ottoman")
        let (theater, opening) = fixture(pair: pair, score: -24)
        let definition = try CampaignDefinition.load(id: CampaignDefinition.featuredID)
        let campaign = CampaignRun(definition: definition)
        var active = MilitaryEngine(theater: theater, saved: opening, campaign: definition)
        for _ in 1...3 { active.advanceDay(campaign: campaign, diplomacy: true) }
        #expect(active.playerRequest == nil && active.relationRecord(pair).score == -24)

        var finished = active.state
        finished.day = definition.deadlineDay
        finished.finance?.lastProcessedDay = finished.day
        finished.treasuryDay = nil
        var progress = CampaignProgress(id: definition.id, outcome: .success)
        progress.diplomaticDispatches = ["russia": .init(dueDay: 6, reply: .init(
            result: .counterOffer, reason: .calmBorder, offerGold: 20, decision: .accepted, reviewed: true))]
        let snapshot = GameSnapshot(map: .init(scenario: era, center: .zero, zoom: 1, selection: nil),
                                    turn: finished.day + 1, speed: 1, startDate: Date(timeIntervalSince1970: 0),
                                    military: [era: finished], campaign: progress)
        let continued = try #require(snapshot.continuingAfterCampaign())
        let saved = try GameSnapshot.decode(continued.encoded())
        #expect(saved.continuedCampaignID == definition.id && saved.campaign == nil)
        var resumed = MilitaryEngine(theater: theater, saved: saved.military?[era], campaign: definition)
        #expect(resumed.restoredFromSave)
        _ = resumed.setWar(with: "ottoman", declared: true, as: "russia")
        #expect(!resumed.hostile("ottoman", "russia"))
        while (resumed.state.day - 3).isMultiple(of: 6) == false || resumed.state.day == finished.day {
            resumed.advanceDay(diplomacy: true)
        }
        #expect(resumed.playerRequest?.sender == "russia")
        #expect(resumed.warRestriction(as: "russia", against: "ottoman", campaign: nil) == nil)
    }
}
