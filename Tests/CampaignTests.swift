import Foundation
import AppKit
import SpriteKit
import SwiftUI
import Testing
@testable import OttomanMap

@MainActor
struct CampaignTests {
    private static let historicalMap = map(for: .historical)
    private static let modernMap = map(for: .modern)

    private static func map(for scenario: MapScenario) -> MapScene {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        // Test ağa çıkmaz: yalnız paketlenmiş harita verisi kullanılır.
        scene.baselineUseBundledMapData()
        scene.restoreSession(MapSessionState(scenario: scenario, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        return scene
    }

    @Test func ottomanBranchesUseTheSameStart() async throws {
        let trade = try play(CampaignDefinition.featuredID)
        let tensions = try play(CampaignDefinition.featuredID)
        trade.military.chooseCampaignOpening(.diplomacy)
        tensions.military.chooseCampaignOpening(.preparation)
        for game in [trade, tensions] {
            try await game.advance(to: 3)
            try game.choose("no-loan", in: "winter-credit")
            try await game.advance(to: 8)
            #expect(game.military.campaign?.unreadDispatchOwner == "austria-hungary")
            game.military.reviewDiplomaticDispatch(from: "austria-hungary", choice: game === trade ? nil : .declined)
            try await game.advance(to: 12)
            #expect(game.military.campaign?.unreadDispatchOwner == "russia")
            game.military.reviewDiplomaticDispatch(from: "russia")
        }
        try trade.choose("negotiate", in: "vienna-rumeli-talks")
        #expect(trade.eventID == "rumeli-trade-offer")
        try tensions.choose("seek-guarantee", in: "russian-tension")
        #expect(tensions.eventID == "straits-guarantee")
        let gold = tensions.gold
        let score = try #require(tensions.military.engine?.relation(between: "ottoman", and: "russia")?.score)
        try tensions.choose("send-assurance", in: "straits-guarantee")
        #expect(tensions.gold == gold - 24)
        let restored = try tensions.reloaded()
        restored.military.chooseCampaignOption("send-assurance", for: "straits-guarantee")
        #expect(restored.gold == gold - 24)
        #expect(restored.military.engine?.relation(between: "ottoman", and: "russia")?.score == score + 9)
        #expect(restored.eventID == nil)
        #expect(tensions.clock.date(on: 48) == tensions.clock.date(on: 0).addingTimeInterval(48 * 86400))
    }

    @Test func sameDayQueueAndReloadApplyTradeOnce() async throws {
        let game = try play(CampaignDefinition.featuredID)
        game.military.chooseCampaignOpening(.preparation)
        try await game.advance(to: 3)
        try game.choose("no-loan", in: "winter-credit")
        try await game.advance(to: 8)
        game.military.reviewDiplomaticDispatch(from: "austria-hungary", choice: .accepted)
        try await game.advance(to: 12)
        let unopened = try game.reloaded()
        #expect(unopened.military.campaign?.unreadDispatchOwner == "russia")
        unopened.military.chooseCampaignOption("negotiate", for: "vienna-rumeli-talks")
        #expect(unopened.military.campaign?.progress.choices["vienna-rumeli-talks"] == nil)
        unopened.military.reviewDiplomaticDispatch(from: "russia")
        try unopened.choose("negotiate", in: "vienna-rumeli-talks")
        let before = try unopened.reloaded()
        let gold = before.gold
        let balance = try #require(before.military.engine?.dailyBalance(for: "ottoman"))
        for _ in 0..<2 { #expect(before.eventID == "rumeli-trade-offer") }
        #expect(before.military.campaign?.progress.choices["rumeli-trade-offer"] == nil)
        #expect(before.gold == gold)
        try before.choose("sign", in: "rumeli-trade-offer")
        #expect(before.eventID == "russian-tension")
        let after = try before.reloaded()
        after.military.chooseCampaignOption("sign", for: "rumeli-trade-offer")
        #expect(after.gold == gold - 30)
        let next = try #require(after.military.engine?.dailyBalance(for: "ottoman"))
        #expect(abs(next - balance - 4) < 0.000001)
        #expect(after.military.campaign?.progress.choices.filter { $0.key == "rumeli-trade-offer" }.count == 1)
        #expect(after.military.campaign?.progress.eventStates?["rumeli-trade-offer"]?.resolvedDay == 12)
        let preFinanceSave = try after.reloaded(withoutFinance: true)
        #expect(preFinanceSave.gold == after.gold)
        #expect(preFinanceSave.military.engine?.state.finance?.contracts.isEmpty == true)
        try after.choose("seek-guarantee", in: "russian-tension")
        for day in 13...15 {
            after.military.dismissCampaignEvent("straits-guarantee", deferToTomorrow: true)
            try await after.advance(to: day)
        }
        let deferred = try after.reloaded()
        #expect(deferred.eventID == "straits-guarantee")
        deferred.military.chooseCampaignOption("send-assurance", for: "straits-guarantee")
        #expect(deferred.military.campaign?.progress.choices["straits-guarantee"] == nil)
        deferred.military.dismissCampaignEvent("straits-guarantee")
        #expect(!deferred.military.campaignBlocksTime)
        #expect(deferred.gold == after.gold)
    }

    @Test func serbianSuppliesAndBothRepliesSetTheTerms() async throws {
        for (opening, supplies, accepted, cost) in [
            (CampaignOpening.Path.diplomacy, "local", "sign-local-terms", 12.0),
            (.diplomacy, "credit", "sign-credit-terms", 32.0),
            (.preparation, "local", "keep-stores", 0.0),
        ] {
            let game = try play(CampaignDefinition.serbiaID)
            game.military.chooseCampaignOpening(opening)
            try await game.advance(to: 4)
            try game.choose(supplies, in: "belgrade-supplies")
            try await game.advance(to: 7)
            game.military.reviewDiplomaticDispatch(from: "austria-hungary", choice: opening == .preparation ? .accepted : nil)
            if opening == .preparation {
                let run = try #require(game.military.campaign)
                var engine = try #require(game.military.engine)
                _ = engine.setWar(with: "austria-hungary", declared: true, as: "serbia", campaign: run)
                _ = engine.setWar(with: "serbia", declared: true, as: "austria-hungary", campaign: run)
                #expect(!engine.hostile("serbia", "austria-hungary"))
            }
            try await game.advance(to: 11)
            game.military.reviewDiplomaticDispatch(from: "ottoman")
            let event = try #require(game.military.campaign?.pendingEvent(on: 11))
            let engine = try #require(game.military.engine)
            let available = event.choices.filter { game.military.campaign?.choiceIssue($0, in: event, using: engine) == nil }
            let expected: Set<String> = opening == .preparation ? ["keep-stores"] : [accepted, "keep-stores", "high-tariff"]
            #expect(Set(available.map(\.id)) == expected)
            #expect(game.military.campaign?.definition.start.gold == 160)
            let gold = game.gold
            try game.choose(accepted, in: "belgrade-procurement")
            #expect(game.gold == gold - cost)
            if supplies == "credit" {
                try await game.advance(to: 24)
                let beforeMaturity = try game.reloaded()
                let projection = try #require(beforeMaturity.military.engine?.treasuryProjection().accounts["serbia"])
                #expect(projection.interest == 37 && projection.principal == 35)
                let cash = beforeMaturity.gold
                try await beforeMaturity.advance(to: 25)
                #expect(abs(beforeMaturity.gold - cash - projection.cashChange) < 0.000001)
                let paid = try beforeMaturity.reloaded()
                #expect(paid.military.engine?.state.finance?.debts["belgrade-supplies/credit"]?.outstanding == 0)
                #expect(paid.military.engine?.state.finance?.postings.filter { $0.kind == .debt }.count == 1)
            }
        }
    }

    @Test func openingTrainingMatchesAcrossSpeedAndReload() async throws {
        for id in [CampaignDefinition.featuredID, CampaignDefinition.serbiaID] {
            let normal = try play(id, productionAI: true)
            let fast = try play(id, productionAI: true)
            fast.clock.cycleSpeed(); fast.clock.cycleSpeed()
            for game in [normal, fast] {
                game.military.chooseCampaignOpening(.preparation)
                #expect(game.military.engine?.state.regimentTraining?.contains { $0.owner == game.military.player } == true)
                try await game.advance(to: 1)
            }
            let resumed = try fast.reloaded()
            try await normal.advance(to: 2)
            try await resumed.advance(to: 2)
            let a = try #require(normal.military.engine)
            let b = try #require(resumed.military.engine)
            let owner = a.state.player
            #expect(resumed.clock.speed == 3)
            #expect(a.state.regimentTraining == b.state.regimentTraining)
            #expect(a.state.treasuries[owner]?.gold == b.state.treasuries[owner]?.gold)
            #expect(a.state.treasuries[owner]?.manpower == b.state.treasuries[owner]?.manpower)
            #expect(a.upkeep(owner) == b.upkeep(owner))
            #expect(a.state.armies.mapValues(\.regiments) == b.state.armies.mapValues(\.regiments))
            #expect(a.state.armies.mapValues(\.province) == b.state.armies.mapValues(\.province))
            print("OPEN \(id) \(a.state.day): \(a.state.treasuries[owner]?.gold ?? 0) altın, \(a.state.treasuries[owner]?.manpower ?? 0) insan gücü, \(a.upkeep(owner)) bakım, \(a.state.regimentTraining?.filter { $0.owner == owner }.count ?? 0) sipariş.")
        }
    }

    @Test func speedAndPausingKeepTheSimulationDay() async throws {
        var results: [Double] = []
        for speed in [1, 3] {
            let game = try play(CampaignDefinition.featuredID)
            if speed == 3 { game.clock.cycleSpeed(); game.clock.cycleSpeed() }
            game.military.chooseCampaignOpening(.diplomacy)

            // Pause after dispatching a background day but before its main-queue commit.
            let resolve = try #require(game.clock.resolveDay)
            var finished: Bool?
            game.clock.resolveDay = { canCommit, finish in
                resolve(canCommit) { committed in
                    finish(committed)
                    finished = committed
                }
            }
            game.clock.playing = true
            for _ in 0..<4 { game.clock.tick() }
            game.clock.playing = false
            for _ in 0..<100 where finished == nil { try await Task.sleep(nanoseconds: 1_000_000) }
            #expect(finished == false)
            for _ in 0..<100 { game.clock.tick() }
            #expect(game.military.day == 0 && game.clock.turn == 1)
            game.clock.resolveDay = resolve

            try await game.advance(to: 3)
            let before = game.gold
            try game.choose("borrow", in: "winter-credit")
            #expect(game.gold == before + 120)
            try await game.advance(to: 8)
            game.military.reviewDiplomaticDispatch(from: "austria-hungary")
            try await game.advance(to: 12)
            game.military.reviewDiplomaticDispatch(from: "russia")
            try game.choose("negotiate", in: "vienna-rumeli-talks")
            try game.choose("sign", in: "rumeli-trade-offer")
            #expect(game.military.campaign?.progress.eventStates?["rumeli-trade-offer"]?.resolvedDay == 12)
            results.append(game.gold)
        }
        let first = try #require(results.first)
        let last = try #require(results.last)
        #expect(abs(first - last) < 0.000001)
    }

    @Test func legacySavesUseTheirOriginalChoicesAndDates() async throws {
        for (id, day, event, choice) in [
            ("crisis-1877", 3, "emergency-reserve", "accept"),
            (CampaignDefinition.featuredID, 3, "winter-credit", "borrow"),
            (CampaignDefinition.serbiaID, 4, "belgrade-supplies", "credit"),
        ] {
            let game = try play(id)
            game.military.chooseCampaignOpening(.diplomacy)
            try await game.advance(to: day)
            try game.choose(choice, in: event)
            let restored = try game.reloaded(asLegacy: true)
            restored.military.chooseCampaignOption(choice, for: event)
            #expect(restored.gold == game.gold)
            #expect(restored.military.campaign?.progress.choices[event] == choice)
            #expect(restored.eventID == nil)
            if id == CampaignDefinition.featuredID {
                #expect(restored.military.engine?.state.finance?.debts["winter-credit/borrow"]?.outstanding == 165)
            } else if id == CampaignDefinition.serbiaID {
                #expect(restored.military.engine?.state.finance?.debts["belgrade-supplies/credit"]?.outstanding == 72)
            }
            if id == "crisis-1877" {
                try await restored.advance(to: 5)
                restored.military.reviewDiplomaticDispatch(from: "austria-hungary")
                try await restored.advance(to: 6)
                restored.military.reviewDiplomaticDispatch(from: "russia")
                try await restored.advance(to: 12)
                #expect(restored.military.campaign?.progress.outcome != nil)
            }
        }

        let theater = try #require(Self.modernMap.military.engine?.theater)
        let military = MilitaryController(confirmedEras: [.modern])
        military.activate(.modern) { theater }
        var old = try object(Playthrough(military: military, snapshot: nil).snapshot().encoded())
        old.removeValue(forKey: "confirmedEras")
        let save = try GameSnapshot.decode(JSONSerialization.data(withJSONObject: old))
        let restored = MilitaryController(restored: save.military ?? [:],
                                          confirmedEras: Set(save.military?.keys ?? [:].keys).union([save.map.scenario]))
        restored.activate(save.map.scenario) { theater }
        #expect(restored.engine?.restoredFromSave == true)
        #expect(restored.campaign == nil)
        #expect(!restored.choosingCountry)
    }

    @Test func fixedDecisionsAndWinterFinalesKeepTheirDates() async throws {
        let ottoman = try play(CampaignDefinition.featuredID)
        ottoman.military.chooseCampaignOpening(.diplomacy)
        try await ottoman.advance(to: 3)
        try ottoman.choose("no-loan", in: "winter-credit")
        try await ottoman.advance(to: 8)
        ottoman.military.reviewDiplomaticDispatch(from: "austria-hungary")
        try await ottoman.advance(to: 12)
        ottoman.military.reviewDiplomaticDispatch(from: "russia")
        try ottoman.choose("close-talks", in: "vienna-rumeli-talks")
        try await ottoman.advance(to: 19)
        try ottoman.choose("local-supply", in: "conference-close")
        try await ottoman.advance(to: 34)
        try ottoman.choose("ratify", in: "winter-settlement")
        try await ottoman.advance(to: 48)
        #expect(try ottoman.reloaded().military.campaign?.progress.finalReport?.day == 48)

        let serbia = try play(CampaignDefinition.serbiaID)
        serbia.military.chooseCampaignOpening(.diplomacy)
        try await serbia.advance(to: 4)
        try serbia.choose("local", in: "belgrade-supplies")
        try await serbia.advance(to: 7)
        serbia.military.reviewDiplomaticDispatch(from: "austria-hungary")
        try await serbia.advance(to: 11)
        serbia.military.reviewDiplomaticDispatch(from: "ottoman")
        try serbia.choose("keep-stores", in: "belgrade-procurement")
        try await serbia.advance(to: 26)
        try serbia.choose("defend", in: "belgrade-settlement")
        try await serbia.advance(to: 36)
        #expect(try serbia.reloaded().military.campaign?.progress.finalReport?.day == 36)
    }

    @Test func budgetAndReferenceGuards() async throws {
        let game = try play(CampaignDefinition.featuredID)
        game.military.chooseCampaignOpening(.diplomacy)
        try await game.advance(to: 3)
        try game.choose("no-loan", in: "winter-credit")
        try await game.advance(to: 8)
        game.military.reviewDiplomaticDispatch(from: "austria-hungary")
        try await game.advance(to: 12)
        game.military.reviewDiplomaticDispatch(from: "russia")
        try game.choose("negotiate", in: "vienna-rumeli-talks")
        var engine = try #require(game.military.engine)
        var run = try #require(game.military.campaign)
        _ = engine.adjustPlayerGold(by: 29 - game.gold)
        #expect(!run.choose("sign", for: "rumeli-trade-offer", using: &engine))
        #expect(engine.state.treasuries["ottoman"]?.gold == 29)
        let dismissed = run.dismissEvent("rumeli-trade-offer", deferToTomorrow: false, using: engine)
        #expect(dismissed)
        #expect(!run.blocksTime(on: 12))

        var changedOwners = engine.state
        let rumeli = try #require(engine.theater.provinceIDsByKey["osmanli-rumeli"])
        changedOwners.owners[rumeli] = "russia"
        var changedEngine = MilitaryEngine(theater: engine.theater, saved: changedOwners, economy: run.definition.economy)
        var pending = try #require(game.military.campaign)
        #expect(changedEngine.restoredFromSave)
        #expect(!pending.choose("decline", for: "rumeli-trade-offer", using: &changedEngine))

        let url = try #require(Bundle.module.url(forResource: "campaigns", withExtension: "json"))
        let source = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        var definition = try #require(source.first { ($0["id"] as? String) == CampaignDefinition.featuredID })
        var events = try #require(definition["events"] as? [[String: Any]])
        let index = try #require(events.firstIndex { $0["id"] as? String == "vienna-rumeli-talks" })
        let decode = { (events: [[String: Any]]) in
            definition["events"] = events
            return try JSONDecoder().decode(CampaignDefinition.self, from: JSONSerialization.data(withJSONObject: definition))
        }
        for ownership in [["province": "missing", "owner": "ottoman"], ["province": "anadolu", "owner": "missing"]] {
            events[index]["conditions"] = ["ownership": [ownership]]
            let invalid = try decode(events)
            #expect(throws: (any Error).self) { try invalid.validateReferences(in: engine.theater) }
        }
        for prior in [["event": "missing", "choice": "borrow"], ["event": "winter-credit", "choice": "missing"]] {
            events[index]["conditions"] = ["previousChoices": [prior]]
            let invalid = try decode(events)
            #expect(!invalid.validEvents)
        }
    }

    private enum Ending: String, CaseIterable {
        case domestic, diplomatic, loss
    }

    @Test func sixCampaignEndingsAndReplay() async throws {
        let suite = "OttomanMap.acceptance.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saves = GameSaves(defaults: defaults)
        var original: CampaignFinalReport?
        var domesticRuns: [String: MilitaryEngine] = [:]
        for id in [CampaignDefinition.featuredID, CampaignDefinition.serbiaID] {
            for ending in Ending.allCases {
                let game = try await runWinter(id: id, ending: ending)
                let campaign = try #require(game.military.campaign)
                let report = try #require(campaign.progress.finalReport)
                let finance = try #require(report.finances)
                #expect(report.day == campaign.definition.deadlineDay)
                #expect(report.keyDecisions.count == 2)
                #expect(report.status.fiscalSuccess == (ending == .domestic))
                #expect(report.status.diplomaticSuccess == (ending == .diplomatic))
                #expect(campaign.progress.outcome == (ending == .loss ? .failure : .success))
                let rules = try #require(campaign.definition.finale)
                let reasons = rules.reasons(for: report.status, minimumGold: campaign.definition.goal.minimumGold)
                if ending == .loss { #expect(!reasons.isEmpty) }
                let result = ending == .loss ? reasons.joined(separator: " ") :
                    ending == .domestic ? rules.domesticTitle : "İki temas yürürlükte ve son mutabakat onaylı."
                print("PLAY \(id) | \(ending.rawValue) | \(report.day) | \(report.keyDecisions.map(\.title).joined(separator: " + ")) | \(finance.treasury) | \(finance.debt) | \(finance.tradeNet) | \(finance.interruptionDays) | \(result)")
                try saves.save(game.snapshot())
                if id == CampaignDefinition.featuredID && ending == .diplomatic { original = report }
                if ending == .domestic {
                    let originalEngine = try #require(game.military.engine)
                    domesticRuns[id] = originalEngine
                    let originalState = originalEngine.state
                    let continued = try #require(game.snapshot().continuingAfterCampaign())
                    let reload = try GameSnapshot.decode(continued.encoded())
                    let theater = try #require(game.military.engine?.theater)
                    let controller = MilitaryController(restored: reload.military ?? [:], confirmedEras: [.historical],
                                                        continuation: campaign.definition, dispatches: reload.dispatches ?? [:], aiPolicy: .economy,
                                                        diplomacyEnabled: true, warAIEnabled: true, distributedAI: true)
                    controller.activate(.historical) { theater }
                    let restored = try #require(controller.engine)
                    #expect(restored.restoredFromSave)
                    #expect(controller.campaign == nil)
                    #expect(restored.state.treasuryDay == originalState.treasuryDay)
                    #expect(restored.state.regimentTraining == originalState.regimentTraining)
                    #expect(restored.state.treasuries[originalState.player]?.manpower == originalState.treasuries[originalState.player]?.manpower)
                    #expect(restored.upkeep(originalState.player) == originalEngine.upkeep(originalState.player))
                    #expect(restored.state.buildings == originalState.buildings)
                    #expect(restored.state.cityBuildings == originalState.cityBuildings)
                    #expect(restored.state.cityConstruction == originalState.cityConstruction)
                    #expect(restored.state.supplyCenters == originalState.supplyCenters)
                    #expect(restored.observations(for: originalState.player) == game.military.engine?.observations(for: originalState.player))
                    #expect(restored.state.armies.count == originalState.armies.count)
                    for (id, army) in originalState.armies {
                        #expect(restored.state.armies[id]?.supplyStock == army.supplyStock)
                        #expect(restored.state.armies[id]?.regiments == army.regiments)
                        #expect(restored.state.armies[id]?.province == army.province)
                    }
                    if id == CampaignDefinition.featuredID {
                        let province = try #require(theater.provinceIDsByKey["osmanli-rumeli"])
                        let city = try #require(theater.defaultCity(in: province))
                        let queued = try #require(originalState.cityConstruction?[city]?[.tax])
                        #expect(restored.projectAtSite(.tax, in: province, cityID: city) == queued)
                    }
                    let continuedGame = Playthrough(military: controller, snapshot: reload)
                    try await continuedGame.advance(to: report.day + 1)
                    #expect(continuedGame.military.engine?.state.treasuryDay?.day == report.day + 1)
                }
            }
        }
        #expect(saves.campaignSession(CampaignDefinition.featuredID)?.military?[.historical]?.player == "ottoman")
        #expect(saves.campaignSession(CampaignDefinition.serbiaID)?.military?[.historical]?.player == "serbia")
        for (id, normal) in domesticRuns.sorted(by: { $0.key < $1.key }) {
            let replay = try await runWinter(id: id, ending: .domestic, replay: true)
            let fast = try #require(replay.military.engine)
            let owner = normal.state.player
            #expect(replay.clock.speed == 3 && fast.state.day == normal.state.day)
            #expect(fast.state.treasuries[owner]?.gold == normal.state.treasuries[owner]?.gold)
            #expect(fast.state.treasuries[owner]?.manpower == normal.state.treasuries[owner]?.manpower)
            #expect(fast.upkeep(owner) == normal.upkeep(owner))
            #expect(fast.state.regimentTraining == normal.state.regimentTraining)
            #expect(fast.state.armies.mapValues(\.regiments) == normal.state.armies.mapValues(\.regiments))
            #expect(fast.state.armies.mapValues(\.province) == normal.state.armies.mapValues(\.province))
            print("REPLAY \(id) gün \(fast.state.day): \(fast.state.treasuries[owner]?.gold ?? 0) altın, \(fast.state.treasuries[owner]?.manpower ?? 0) insan gücü, \(fast.upkeep(owner)) bakım, \(fast.regimentCount(owner)) aktif alay, \(fast.state.regimentTraining?.filter { $0.owner == owner }.count ?? 0) sipariş.")
        }
        let replay = try await runWinter(id: CampaignDefinition.featuredID, ending: .diplomatic, replay: true)
        let baseline = try #require(original)
        let repeated = try #require(replay.military.campaign?.progress.finalReport)
        #expect(replay.clock.speed == 3 && repeated.day == baseline.day)
        #expect(repeated.keyDecisions == baseline.keyDecisions)
        let finance = try #require(repeated.finances)
        let baseFinance = try #require(baseline.finances)
        #expect(abs(finance.treasury - baseFinance.treasury) < 0.000001)
        #expect(finance.debt == baseFinance.debt && finance.tradeNet == baseFinance.tradeNet)
        #expect(repeated.status.diplomaticSuccess == baseline.status.diplomaticSuccess)
    }

    @Test func alternateOpeningsAndBuildingsReachTheSameGoals() async throws {
        let cases: [(String, Ending, CampaignOpening.Path, EconomicBuilding)] = [
            (CampaignDefinition.featuredID, .domestic, .investment, .trade),
            (CampaignDefinition.featuredID, .domestic, .investment, .production),
            (CampaignDefinition.featuredID, .diplomatic, .investment, .trade),
            (CampaignDefinition.serbiaID, .domestic, .investment, .trade),
            (CampaignDefinition.serbiaID, .diplomatic, .diplomacy, .trade),
        ]
        for (id, ending, opening, building) in cases {
            let game = try await runWinter(id: id, ending: ending, alternateOpening: opening, alternateBuilding: building)
            let status = try #require(game.military.campaign?.progress.finalReport?.status)
            #expect(ending == .domestic ? status.fiscalSuccess : status.diplomaticSuccess)
        }
    }

    @Test func offscreenMapFocusAndScaleKeepTheCartography() async throws {
        let game = try play(CampaignDefinition.featuredID)
        game.military.chooseCampaignOpening(.diplomacy)
        try await game.advance(to: 3)
        try game.choose("no-loan", in: "winter-credit")
        try await game.advance(to: 8)
        game.military.reviewDiplomaticDispatch(from: "austria-hungary")
        try await game.advance(to: 12)
        game.military.reviewDiplomaticDispatch(from: "russia")
        try game.choose("negotiate", in: "vienna-rumeli-talks")
        let size = CGSize(width: 820, height: 540)
        let scene = MapScene(size: size)
        scene.baselineUseBundledMapData()
        scene.military = game.military
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let engine = try #require(game.military.engine)
        let province = try #require(engine.theater.territory(withKey: "osmanli-rumeli"))
        let fitting = max(MapProjection.bounds.width / (size.width - 28), MapProjection.bounds.height / (size.height - 28))
        var frames: [(String, CGRect, CGFloat, Data)] = []

        func scaleLabel() -> String? {
            scene.camera?.children.flatMap(\.children).compactMap { ($0 as? SKLabelNode)?.text }
                .first { $0.hasSuffix(" km") }
        }
        for (label, distance) in [("500 km", 510.0), ("200 km", 190.0)] {
            let target = province.center
            let scale = distance / (MapProjection.kilometersPerUnit(at: target) * MapProjection.scaleBarWidth)
            scene.restoreSession(.init(scenario: .historical, center: target, zoom: fitting / scale, selection: nil))
            #expect(scaleLabel() == label)
            let boundaries = try #require(scene.childNode(withName: "map.historicalBoundaries"))
            #expect(boundaries.isHidden == (distance >= 200))
            let bounds = scene.navigation.viewport
            let raster = try #require(MapRasterSurface.render(scene.renderPlan(at: -1), bounds: bounds, sampling: 1 / scale))
            let pixels = try #require(raster.dataProvider?.data)
            frames.append((label, bounds, 1 / scale, pixels as Data))
            #expect(scene.captureSession().zoom > 2.5)
        }
        let originalZoom = scene.captureSession().zoom
        let closing = game.gold
        scene.focusProvince(province.id)
        #expect(game.military.selectedProvince == province.id && scene.navigation.hasSelection)
        #expect(scene.captureSession().selection == province.center)
        #expect(game.gold == closing && game.eventID == "rumeli-trade-offer")
        try game.choose("sign", in: "rumeli-trade-offer")
        scene.centerCamera(on: CGPoint(x: province.center.x + 4, y: province.center.y - 3))
        #expect(scene.navigation.hasSelection && scene.captureSession().zoom == originalZoom)
        #expect(abs(scene.captureSession().center.x - (province.center.x + 4)) < 0.00001)
        for (_, bounds, sampling, before) in frames {
            let after = try #require(MapRasterSurface.render(scene.renderPlan(at: -1), bounds: bounds, sampling: sampling))
            let pixels = try #require(after.dataProvider?.data)
            #expect(before == pixels as Data)
        }
        let url = try #require(Bundle.module.url(forResource: "historical_shapes_1877", withExtension: "json"))
        let geometry = try JSONDecoder().decode(HistoricalAtlas.Geometry.self, from: Data(contentsOf: url))
        let sea = MapProjection.point(longitude: 31.5, latitude: 43)
        let neutral = MapProjection.point(longitude: 23, latitude: 22)
        #expect(!HistoricalAtlas.path(geometry.shoreline).contains(sea))
        #expect(!geometry.regions.values.contains { HistoricalAtlas.path($0).contains(neutral) })
        #expect(geometry.internalLines?.isEmpty == false)
    }

    @Test func borderMergingAndArmyPrivacyOffscreen() throws {
        let a = CGPath(rect: CGRect(x: 0, y: 0, width: 20, height: 20), transform: nil)
        let b = CGPath(rect: CGRect(x: 20, y: 0, width: 20, height: 20), transform: nil)
        let coast = CGPath(rect: CGRect(x: 0, y: 0, width: 40, height: 20), transform: nil)
        let split = MapBorderGeometry.politicalMap([.init(owner: "a", outline: a, showsBorder: true),
                                                     .init(owner: "b", outline: b, showsBorder: true)], shoreline: coast)
        let united = MapBorderGeometry.politicalMap([.init(owner: "a", outline: a, showsBorder: true),
                                                      .init(owner: "a", outline: b, showsBorder: true)], shoreline: coast)
        #expect(!split.frontiers.isEmpty && united.frontiers.isEmpty)
        #expect(united.merged["a"]?.contains(CGPoint(x: 30, y: 10)) == true)
        #expect(split.coastline.map(\.bounds) == united.coastline.map(\.bounds))

        let land = [
            MilitaryTerritory(id: 1, name: "Rumeli", owner: "ottoman", ownerName: "Osmanlı İmparatorluğu",
                              center: .zero, population: 6_000_000, income: 5, terrain: .plains, fort: 2, isCapital: true),
            MilitaryTerritory(id: 2, name: "Rusya", owner: "russia", ownerName: "Rus İmparatorluğu",
                              center: CGPoint(x: 45, y: 0), population: 6_000_000, income: 5,
                              terrain: .plains, fort: 2, isCapital: true),
        ]
        let theater = MilitaryTheater(era: .historical, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }),
                                      links: [1: [2], 2: [1]])
        let layer = MilitaryMarkers()
        var state = MilitaryEngine(theater: theater).state
        let enemy = try #require(state.armies.values.first { $0.owner == "russia" })
        func labels() -> [String] {
            layer.rebuild(using: MilitaryEngine(theater: theater, saved: state), player: "ottoman", selected: nil, dayProgress: 0)
            layer.layout(in: CGRect(x: -250, y: -250, width: 500, height: 500), scale: 1, exclusions: [])
            return layer.children.filter { !$0.isHidden }.flatMap(\.children).compactMap {
                ($0 as? SKLabelNode)?.attributedText?.string
            }
        }
        let same = labels()
        #expect(same.count == 1)
        #expect(layer.children.flatMap(\.children).contains { $0 is SKSpriteNode })
        state.wars.insert(CountryPair("ottoman", "russia"))
        #expect(labels() == same)
        state.armies[enemy.id]?.province = 1
        state.intelligence = nil
        state.battles[1] = .init(province: 1, attacker: "russia", defender: "ottoman")
        let combat = labels()
        #expect(combat.contains { $0.contains("MUHAREBE") })
        #expect(combat.contains { $0.contains("◉") })
        for scale: CGFloat in [0.25, 1, 2] {
            layer.layout(in: CGRect(x: -250, y: -250, width: 500, height: 500), scale: scale, exclusions: [])
            #expect(layer.target(at: CGPoint(x: 0, y: 78 * scale))?.army == nil)
        }
        state.battles[1]?.winner = "ottoman"
        #expect(labels().contains { $0.contains("◉") })
        state.armies[enemy.id]?.province = 2
        #expect(labels() == same)
    }

    @Test func compactHUDAndTurkishLetterRenderOffscreen() async throws {
        let game = try play(CampaignDefinition.featuredID)
        game.military.chooseCampaignOpening(.diplomacy)
        try await game.advance(to: 3)
        try game.choose("no-loan", in: "winter-credit")
        try await game.advance(to: 8)
        game.military.reviewDiplomaticDispatch(from: "austria-hungary")
        try await game.advance(to: 12)
        game.military.reviewDiplomaticDispatch(from: "russia")
        try game.choose("negotiate", in: "vienna-rumeli-talks")
        let bar = StrategyBar(changeScenario: { _ in }, saveGame: {}, exportGame: {}, showMainMenu: {},
                              selectStartingCountry: { _ in }, confirmStartingCountry: {},
                              focusCampaignLocation: { _ in }, continueAfterCampaign: {}, restartCampaign: {},
                              clock: game.clock, military: game.military)
        let hud = try #require(ImageRenderer(content: bar.frame(width: 456, height: 42)
            .environment(\.colorScheme, .dark)).cgImage)
        #expect(hud.width == 456 && hud.height == 42)

        func letter(reducedMotion: Bool) -> some View {
            FirmanReveal(reduceMotionOverride: reducedMotion) {
                CampaignPanel(military: game.military, clock: game.clock, focus: { _ in }, close: {},
                              continueAfterCampaign: {}, restartCampaign: {})
            }
        }
        let sealed = try #require(ImageRenderer(content: letter(reducedMotion: false)).cgImage)
        let revealed = try #require(ImageRenderer(content: letter(reducedMotion: true)).cgImage)
        #expect(revealed.height > sealed.height)
        #expect(revealed.width <= 456)
        try game.choose("sign", in: "rumeli-trade-offer")
        try await game.advance(to: 13)
        let receipt = TreasuryReceiptView(report: game.military.engine?.state.treasuryDay, clock: game.clock, close: {})
        let ledger = try #require(ImageRenderer(content: receipt).cgImage)
        #expect(ledger.width == 338)
        #expect(ledger.height > 280)
    }

    private func runWinter(id: String, ending: Ending, replay: Bool = false,
                           alternateOpening: CampaignOpening.Path? = nil,
                           alternateBuilding: EconomicBuilding = .trade) async throws -> Playthrough {
        var game = try play(id, productionAI: true)
        let ottoman = id == CampaignDefinition.featuredID
        let owner = ottoman ? "ottoman" : "serbia"
        let theater = try #require(game.military.engine?.theater)
        let province = try #require(theater.provinceIDsByKey[ottoman ? "osmanli-rumeli" : "sirbistan"])
        #expect(game.gold == (ottoman ? 440 : 160))
        if replay { game.clock.cycleSpeed(); game.clock.cycleSpeed() }
        let defaultOpening: CampaignOpening.Path = switch (ottoman, ending) {
        case (true, .diplomatic): .diplomacy
        case (_, .loss): .investment
        case (false, .diplomatic): .investment
        default: .preparation
        }
        let opening = alternateOpening ?? defaultOpening
        game.military.chooseCampaignOpening(opening)
        if replay && ending == .domestic {
            try await game.advance(to: 1)
            game = try game.reloaded()
        }
        try await game.advance(to: ottoman ? 3 : 4)
        try game.choose(ottoman ? (ending == .diplomatic ? "borrow" : "no-loan")
                        : (ending == .diplomatic ? "credit" : "local"),
                        in: ottoman ? "winter-credit" : "belgrade-supplies")
        if ottoman && ending == .domestic {
            if opening != .investment || alternateBuilding == .trade {
                game.military.open(province: province, construction: true)
                game.military.construct(.trade)
            }
            if opening != .investment {
                let anatolia = try #require(theater.provinceIDsByKey["anadolu"])
                game.military.open(province: anatolia, construction: true)
                game.military.construct(.production)
            }
        } else if !ottoman && ending == .domestic && opening != .preparation {
            game.military.open(province: province)
            game.military.recruit(.regular)
        }
        try await game.advance(to: ottoman ? 8 : 7)
        if ottoman && ending == .domestic && opening == .investment && alternateBuilding == .production {
            // The opening tax office occupies Anatolia's construction slot until day eight.
            let anatolia = try #require(theater.provinceIDsByKey["anadolu"])
            let engine = try #require(game.military.engine)
            #expect(engine.constructionIssue(.production, in: anatolia, campaign: game.military.campaign) == nil)
            game.military.open(province: anatolia, construction: true)
            game.military.construct(.production)
        }
        game.military.reviewDiplomaticDispatch(from: "austria-hungary",
                                               choice: opening == .diplomacy ? nil : ending == .diplomatic ? .accepted : .declined)
        try await game.advance(to: ottoman ? 12 : 11)
        game.military.reviewDiplomaticDispatch(from: ottoman ? "russia" : "ottoman")
        if ottoman {
            if ending == .domestic && opening == .preparation {
                try game.choose("wait", in: "russian-tension")
            } else if ending == .diplomatic {
                try game.choose("negotiate", in: "vienna-rumeli-talks")
                if replay {
                    game = try game.reloaded()
                    #expect(game.military.engine?.state.finance?.contracts.isEmpty == true)
                }
                if alternateOpening != nil {
                    let vienna = try #require(theater.provinceIDsByKey["avusturya-macaristan"])
                    game.military.open(province: vienna)
                    game.military.changeRelation(with: "austria-hungary", gesture: .improve)
                }
                let before = game.gold
                let priorClose = game.military.engine?.state.treasuryDay
                try game.choose(alternateOpening == nil ? "sign" : "high-tariff", in: "rumeli-trade-offer")
                #expect(game.gold == before - 30)
                #expect(game.military.engine?.state.treasuryDay == priorClose)
                #expect(game.military.unreadNotices.last?.title == "Ticaret kararı kaydedildi")
                try await game.advance(to: 13)
                let close = try #require(game.military.engine?.state.treasuryDay)
                #expect(close.movements.contains { $0.title == "Rumeli–Viyana ticareti" && $0.gold == -30 })
                #expect(close.movements.contains { $0.title == "Gümrük" && $0.gold == (alternateOpening == nil ? 5 : 7) })
                #expect(close.reconciles)
                if opening == .diplomacy {
                    try await game.advance(to: 14)
                    game.military.war(with: "austria-hungary", declared: true)
                    try await game.advance(to: 17)
                    let notices = game.military.unreadNotices.filter { $0.title == "Ticaret kesintisi" }
                    #expect(notices.count == 1 && notices.first?.day == 15)
                    let balance = game.gold
                    if let notice = notices.first {
                        game.military.acknowledgeNotice(notice.id)
                        #expect(game.gold == balance)
                    }
                    game.military.war(with: "austria-hungary", declared: false)
                }
            }
            try await game.advance(to: 19)
            if ending == .diplomatic && opening == .diplomacy {
                #expect(game.military.unreadNotices.filter { $0.title == "Ticaret yeniden açıldı" }.map(\.day) == [18])
            }
            try game.choose("local-supply", in: "conference-close")
        } else {
            try game.choose(ending == .diplomatic ? "sign-credit-terms" : "keep-stores", in: "belgrade-procurement")
        }
        try await game.advance(to: ottoman ? 34 : 26)
        try game.choose(ending == .diplomatic ? "ratify" : ottoman ? "arrears" : "defend",
                        in: ottoman ? "winter-settlement" : "belgrade-settlement")
        if !ottoman && ending == .diplomatic {
            let campaign = try #require(game.military.campaign)
            var engine = try #require(game.military.engine)
            for neighbor in ["ottoman", "austria-hungary"] {
                _ = engine.setWar(with: neighbor, declared: true, as: "serbia", campaign: campaign)
                _ = engine.setWar(with: "serbia", declared: true, as: neighbor, campaign: campaign)
                #expect(!engine.hostile("serbia", neighbor))
            }
        }
        if ottoman && ending == .domestic && alternateOpening == nil {
            try await game.advance(to: 47)
            game.military.open(province: province, construction: true)
            game.military.construct(.tax)
        }
        try await game.advance(to: ottoman ? 48 : 36)
        let report = try #require(game.military.engine?.state.treasuryDay)
        #expect(report.owner == owner && report.closing == game.gold)
        let calculated = report.movements.reduce(report.opening) { $0 + $1.gold }
        #expect(abs(calculated - report.closing) < 0.000001)
        let display = report.presentation
        #expect(abs(display.movements.reduce(display.opening) { $0 + $1.gold } - display.closing) < 0.000001)
        if ottoman && ending == .diplomatic {
            #expect(game.military.unreadNotices.filter { $0.title == "Ticaret sözleşmesinin vadesi doldu" }.map(\.day) == [24])
        }
        return game
    }

    private func play(_ id: String, productionAI: Bool = false) throws -> Playthrough {
        let theater = try #require(Self.historicalMap.military.engine?.theater)
        return try Playthrough(id: id, theater: theater, productionAI: productionAI)
    }
}

private func object(_ data: Data) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@MainActor
private final class Playthrough {
    let military: MilitaryController
    let clock: StrategyClock
    let productionAI: Bool
    var gold: Double { military.engine.flatMap { $0.state.treasuries[$0.state.player]?.gold } ?? 0 }
    var eventID: String? { military.campaign?.pendingEvent(on: military.day)?.id }

    init(military: MilitaryController, snapshot: GameSnapshot?, productionAI: Bool = false) {
        self.military = military
        self.productionAI = productionAI
        clock = StrategyClock(snapshot: snapshot, scenario: military.engine?.theater.era ?? .modern, secondsPerDay: 1)
        clock.canAdvance = { !military.campaignBlocksTime }
        clock.resolveDay = { military.advanceDay(while: $0, completion: $1) }
    }

    convenience init(id: String, theater: MilitaryTheater, snapshot: GameSnapshot? = nil, productionAI: Bool = false) throws {
        let definition = try CampaignDefinition.load(id: id)
        try definition.validateReferences(in: theater)
        let run = CampaignRun(definition: definition, progress: snapshot?.campaign)
        let military = MilitaryController(restored: snapshot?.military ?? [:], confirmedEras: [.historical],
                                           campaign: run, dispatches: snapshot?.dispatches ?? [:], aiPolicy: productionAI ? .economy : nil,
                                           diplomacyEnabled: productionAI, warAIEnabled: productionAI, distributedAI: productionAI)
        military.activate(theater.era) { theater }
        self.init(military: military, snapshot: snapshot, productionAI: productionAI)
        let engine = try #require(military.engine)
        #expect(snapshot == nil || engine.restoredFromSave)
        #expect(run.isConsistent(with: engine, turn: clock.turn))
    }

    func advance(to target: Int) async throws {
        clock.playing = true
        let estimate = (target - military.day) * 4 + 4
        for _ in 0..<estimate where military.day < target && !military.campaignBlocksTime {
            let day = military.day
            clock.tick()
            if clock.dayProgress == 1 {
                for _ in 0..<1000 where military.day == day { try await Task.sleep(nanoseconds: 1_000_000) }
            }
        }
        clock.playing = false
        try #require(military.day == target)
        #expect(clock.turn == target + 1)
    }

    func choose(_ choice: String, in event: String) throws {
        try #require(eventID == event)
        military.chooseCampaignOption(choice, for: event)
        try #require(military.campaign?.progress.choices[event] == choice)
    }

    func snapshot() -> GameSnapshot {
        GameSnapshot(map: MapSessionState(scenario: clock.scenario, center: .zero, zoom: 1, selection: nil),
                     turn: clock.turn, speed: clock.speed, startDate: clock.startDate,
                     military: military.saves, confirmedEras: military.confirmedEras,
                     campaign: military.campaign?.progress, dispatches: military.dispatches)
    }

    func reloaded(asLegacy: Bool = false, withoutFinance: Bool = false) throws -> Playthrough {
        var data = try snapshot().encoded()
        if asLegacy || withoutFinance {
            var old = try object(data)
            if asLegacy {
                var campaign = try #require(old["campaign"] as? [String: Any])
                campaign.removeValue(forKey: "eventStates")
                old["campaign"] = campaign
            }
            if let military = old["military"] as? [Any] {
                old["military"] = military.map { entry -> Any in
                    guard var state = entry as? [String: Any] else { return entry }
                    state.removeValue(forKey: "finance")
                    state.removeValue(forKey: "treasuryDay")
                    state.removeValue(forKey: "treasuryPending")
                    return state
                }
            }
            data = try JSONSerialization.data(withJSONObject: old)
        }
        let save = try GameSnapshot.decode(data)
        return try Playthrough(id: #require(save.campaign?.id),
                               theater: #require(military.engine?.theater), snapshot: save, productionAI: productionAI)
    }
}

