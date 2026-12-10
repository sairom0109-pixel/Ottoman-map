#if DEBUG
import AppKit
import SpriteKit
import SwiftUI
import Testing
@testable import OttomanMap

@MainActor
struct HistoricalAcceptanceTests {
    private func world() throws -> MilitaryEngine {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        return try #require(scene.military.engine)
    }

    @Test func completeMapAndOpeningWorkflow() throws {
        let engine = try world()
        let theater = engine.theater
        let map = MapSessionState(scenario: .historical, center: .zero, zoom: 1, selection: nil)
        let controller = MilitaryController()
        controller.activate(.historical) { theater }
        let keys = Dictionary(uniqueKeysWithValues: theater.provinceIDsByKey.map { ($0.value, $0.key) })
        let owners = engine.state.treasuries.keys.sorted()
        #expect(owners.count == 49)
        var rows = ["| Ülke | Oyuncu / AI | Vilayetler | Ordu ve ikmal merkezi | Keşif hedefleri | Savaş hedefi | Bölgesel karar |",
                    "|---|---|---|---|---|---|---|"]
        for owner in owners {
            let army = try #require(engine.state.armies.values.first { $0.owner == owner })
            let capital = try #require(engine.supply(for: owner)[army.id]?.source)
            let provinces = engine.held(by: owner)
            let eligible = provinces.filter { engine.regionalOption(.advance, province: $0.id, owner: owner).quote != nil }
            let scouts = engine.scoutTargets(for: army)
            let claimable = owners.flatMap { engine.limitedGoals(as: owner, against: $0) }
            let selection = MilitaryController()
            selection.activate(.historical) { theater }
            selection.observeProvince(capital)
            #expect(selection.confirmCountry() && selection.player == owner)
            let names = provinces.compactMap { keys[$0.id] }.joined(separator: ", ")
            let scoutNames = scouts.compactMap { keys[$0] }.joined(separator: ", ")
            let claim = claimable.isEmpty ? "Barışta. İlan menüsünde sınır adayı yok." : "Barışta. İlan menüsünde \(claimable.count) aday."
            let regional = eligible.isEmpty ? "Avans yok, merkez payı yetersiz." : "\(eligible.count)/\(provinces.count) vilayette avans."
            rows.append("| \(engine.ownerName(owner)) (`\(owner)`) | Evet / seçilmezse | \(names) | #\(army.id), \(army.strength) asker, \(keys[capital] ?? "—") | \(scouts.isEmpty ? "Başlangıç ordusuna komşu yabancı vilayet yok" : scoutNames) | \(claim) | \(regional) Yerel destek için vadeye ulaşacak inşaat gerekli. |")
        }
        let first = try #require(engine.state.armies.values.first { $0.owner == "serbia" })
        let target = try #require(engine.scoutTargets(for: first).first)
        controller.observeProvince(first.province)
        #expect(controller.confirmCountry())
        controller.chooseArmy(first.id)
        controller.scout(first.id, target: target)
        #expect(controller.mapOrderReadout(in: target)?.contains("Ordu keşifle meşgul.") == true)
        #expect(controller.send(to: target, dayProgress: 0) == .rejected("Ordu keşifle meşgul."))
        let panel = MilitaryPanel(military: controller, clock: StrategyClock(scenario: .historical), focus: { _ in })
        let image = ImageRenderer(content: panel.frame(width: 290, height: 380)).cgImage
        #expect(image?.width == 290 && image?.height == 380)
        var overlap = engine.state
        overlap.day = 1
        overlap.player = "serbia"
        let second = overlap.nextArmy
        overlap.nextArmy += 1
        overlap.armies[second] = MilitaryArmy(id: second, owner: "serbia", province: first.province,
                                             regiments: [Regiment(.regular)])
        let other = try #require(overlap.armies.values.first { $0.owner == "ottoman" })
        overlap.intelligence?["serbia"]?.armies[other.id] = .init(id: other.id, owner: other.owner,
            province: target, day: 0, strength: 1700, source: .scouting)
        let overlapped = MilitaryController(restored: [.historical: overlap], confirmedEras: [.historical])
        overlapped.activate(.historical) { theater }
        for id in [first.id, second] {
            overlapped.chooseArmy(id)
            #expect(overlapped.selectedArmy == id && overlapped.visible)
        }
        #expect(Set(overlapped.ownArmies(in: first.province).map(\.id)) == [first.id, second])
        let markers = MilitaryMarkers()
        let model = try #require(overlapped.engine)
        markers.rebuild(using: model, player: "serbia", selected: second, dayProgress: 0)
        let labels = markers.children.flatMap(\.children).compactMap { ($0 as? SKLabelNode)?.attributedText?.string }
        #expect(labels.contains { $0.contains("◷") })

        let oldURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("GraphicsBaseline/AI/historical-day120.json")
        let old = try GameSnapshot.decode(Data(contentsOf: oldURL))
        let oldController = MilitaryController(restored: old.military ?? [:], confirmedEras: [.historical])
        oldController.activate(.historical) { theater }
        #expect(oldController.engine?.restoredFromSave == true && oldController.day == 120)

        let snapshot = GameSnapshot(map: map, turn: 1, speed: 3, startDate: Date(),
                                    military: controller.saves, confirmedEras: [.historical])
        let decoded = try GameSnapshot.decode(snapshot.encoded())
        let restored = MilitaryController(restored: decoded.military ?? [:], confirmedEras: decoded.confirmedEras ?? [])
        restored.activate(.historical) { theater }
        #expect(restored.player == "serbia" && restored.engine?.hasScout(first.id) == true)
        #expect(StrategyClock(scenario: .modern).scenario == .modern)
        if let output = ProcessInfo.processInfo.environment["OTTOMAN_ACCEPTANCE"] {
            if let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                try png.write(to: URL(fileURLWithPath: output + "/dar-ordu-paneli.png"))
            }
            try rows.joined(separator: "\n").write(toFile: output + "/ulkeler.md", atomically: true, encoding: .utf8)
        }
    }

    @Test func combinedCommitmentsDoNotDependOnClockSpeed() throws {
        var opening = try world()
        opening.switchPlayer(to: "serbia")
        let army = try #require(opening.state.armies.values.first { $0.owner == "serbia" })
        let target = try #require(opening.theater.provinceIDsByKey["osmanli-rumeli"])
        let defense = try #require(opening.limitedGoals(as: "serbia", against: "ottoman").first { $0.kind == .defend })
        _ = opening.construct(.trade, in: army.province)
        opening.commitRegionalPriority(.investment, province: army.province, as: "serbia")
        _ = opening.setWar(with: "ottoman", declared: true, goal: defense)
        let scouting = opening.orderScout(army: army.id, target: target, campaign: nil)
        #expect(scouting)
        func run(speed: Int) -> MilitaryEngine {
            var engine = opening
            let clock = StrategyClock(scenario: .historical)
            while clock.speed != speed { clock.cycleSpeed() }
            clock.resolveDay = { _, finish in engine.advanceDay(); finish(true) }
            clock.playing = true
            while clock.turn <= 7 { clock.tick() }
            return engine
        }
        let slow = run(speed: 1)
        let fast = run(speed: 3)
        #expect(slow.state.day == fast.state.day && slow.state.day == 7)
        #expect(slow.state.armies.mapValues(\.supplyStock) == fast.state.armies.mapValues(\.supplyStock))
        #expect(slow.observations(for: "serbia") == fast.observations(for: "serbia"))
        #expect(slow.limitedGoal(as: "serbia", against: "ottoman") == fast.limitedGoal(as: "serbia", against: "ottoman"))
        #expect(slow.state.regionalOutcomes?.last?.text == fast.state.regionalOutcomes?.last?.text)
        #expect(slow.state.treasuryDay == fast.state.treasuryDay)
    }

    @Test func strategicBranchesOnTwoFrontiers() throws {
        let world = try world()
        var results = ["başlangıç,yaklaşım,gün,hedef,tutulan_gün,eksik_ikmal_günü,hazine_farkı,barış"]
        for (owner, opponent, key) in [("ottoman", "romania", "romanya"), ("serbia", "ottoman", "osmanli-rumeli")] {
            var initial = world
            initial.switchPlayer(to: owner)
            var state = initial.state
            var lead = try #require(state.armies.values.first { $0.owner == owner })
            let reserve = state.nextArmy
            let detachment = lead.regiments.removeLast()
            state.armies[lead.id] = lead
            state.armies[reserve] = MilitaryArmy(id: reserve, owner: owner, province: lead.province, regiments: [detachment])
            state.nextArmy += 1
            state.armies[lead.id]?.supplyStock = nil
            let target = try #require(world.theater.provinceIDsByKey[key])
            if let enemy = state.armies.values.first(where: { $0.owner == opponent && $0.province == target }) {
                state.intelligence?[owner]?.armies[enemy.id] = .init(id: enemy.id, owner: opponent, province: target,
                    day: 0, strength: ((enemy.strength + 50) / 100) * 100, source: .scouting)
            }
            state.day = 1
            initial = MilitaryEngine(theater: world.theater, saved: state)
            let goal = try #require(initial.limitedGoals(as: owner, against: opponent).first { $0.province == target && $0.kind == .capture })
            for approach in ["A", "B", "C"] {
                var engine = initial
                let gold = try #require(engine.state.treasuries[owner]?.gold)
                if approach == "B" {
                    let started = engine.orderScout(army: reserve, target: target, campaign: nil)
                    #expect(started)
                    for _ in 0..<MilitaryEngine.scoutDays { engine.advanceDay() }
                    #expect(engine.observations(for: owner, in: target).contains { $0.source == .scouting && $0.day == engine.state.day })
                }
                if approach == "C" {
                    _ = engine.construct(.trade, in: lead.province)
                    engine.commitRegionalPriority(.investment, province: lead.province, as: owner)
                    #expect(engine.state.regionalCommitments?[lead.province]?.kind == .investment)
                }
                let defensive = approach == "C" && owner == "serbia"
                let objective = defensive
                    ? try #require(engine.limitedGoals(as: owner, against: opponent).first { $0.kind == .defend })
                    : goal
                let observedProvince = objective.province
                _ = engine.setWar(with: opponent, declared: true, goal: approach == "C" ? objective : nil)
                if !defensive {
                    let march = engine.order(lead.id, to: target)
                    guard case .accepted = march else { Issue.record("Yürüyüş emri: \(march.message)"); continue }
                    if approach == "A" { _ = engine.order(reserve, to: target) }
                } else if let opponentArmy = engine.state.armies.values.first(where: { $0.owner == opponent }) {
                    _ = engine.order(opponentArmy.id, to: observedProvince, as: opponent)
                }
                var shortages = 0
                var stay = 0
                var held = 0
                var peace = "Talep edilmedi"
                while engine.state.day - initial.state.day < 48 {
                    let openingStock = engine.state.armies.mapValues { $0.supplyStock ?? 0 }
                    engine.advanceDay()
                    let short = engine.state.armies.values.contains { army in
                        army.owner == owner && (army.lastSupplyReceived ?? 0) + (openingStock[army.id] ?? 0) < army.supplyDemand - 0.0001
                    }
                    if short { shortages += 1 }
                    if engine.state.owners[observedProvince] == owner && engine.activeBattle(in: observedProvince) == nil && engine.state.sieges[observedProvince] == nil {
                        stay += 1
                        held = max(held, stay)
                    } else {
                        stay = 0
                    }
                    if approach == "C", engine.state.day - initial.state.day >= RegionalCommitment.duration, engine.limitedGoal(as: owner, against: opponent)?.achieved == true {
                        peace = engine.negotiatePeace(with: opponent, campaign: nil)
                        if !engine.hostile(owner, opponent) { break }
                    }
                }
                if approach == "C", engine.hostile(owner, opponent) {
                    peace = engine.negotiatePeace(with: opponent, campaign: nil)
                }
                let difference = (engine.state.treasuries[owner]?.gold ?? 0) - gold
                let balance = String(format: "%.2f", difference)
                let heldTarget = engine.state.owners[observedProvince] == owner ? (defensive ? "sirbistan" : key) : "Yok"
                let row = "\(owner),\(approach),\(engine.state.day - initial.state.day),\(heldTarget),\(held),\(shortages),\(balance),\(peace)"
                print("ACCEPTANCE \(row)")
                results.append(row)
            }
        }
        if let output = ProcessInfo.processInfo.environment["OTTOMAN_ACCEPTANCE"] {
            try results.joined(separator: "\n").write(toFile: output + "/oynanis.csv", atomically: true, encoding: .utf8)
        }
    }
}
#endif
