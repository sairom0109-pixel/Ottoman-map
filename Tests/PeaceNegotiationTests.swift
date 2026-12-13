import AppKit
import Foundation
import SwiftUI
import Testing
@testable import OttomanMap

@MainActor
struct PeaceNegotiationTests {
    /// large (2, 3) ile small (1 başkent, 4) savaşta; large, small'ın başkentini (1) işgal etmiş.
    private func fixture() throws -> MilitaryEngine {
        let land: [MilitaryTerritory] = (1...4).map { (id: Int) -> MilitaryTerritory in
            let owner = id == 1 || id == 4 ? "small" : "large"
            return MilitaryTerritory(id: id, name: "Vilayet \(id)", owner: owner, ownerName: owner,
                                     center: CGPoint(x: CGFloat(id) * 100, y: 0), population: 3_000_000,
                                     income: 10, terrain: .plains, fort: 1, isCapital: id == 1 || id == 2)
        }
        let theater = MilitaryTheater(era: .modern, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }),
                                      links: [1: [2, 4], 2: [1, 3], 3: [2], 4: [1]])
        var engine = MilitaryEngine(theater: theater)
        engine.switchPlayer(to: "large")
        _ = engine.setWar(with: "small", declared: true)
        var state = engine.state
        state.owners[1] = "large"
        let reloaded = MilitaryEngine(theater: theater, saved: state)
        try #require(reloaded.restoredFromSave)
        return reloaded
    }

    @Test func tableScoresTheWarAndListsLand() throws {
        let engine = try fixture()
        let table = engine.negotiationTable(with: "small")
        #expect(table.score > 30)
        #expect(table.occupied.map(\.id) == ["p1"])
        #expect(table.occupied.first?.rightful == "small" && table.occupied.first?.holder == "large")
        #expect(table.demandable.contains { $0.id == "p4" })
        #expect(table.factors.contains { $0.title.contains("başkent") })

        let statusQuo = engine.statusQuoTreaty(table)
        #expect(engine.evaluate(statusQuo, table: table).accepts)
        var greedy = statusQuo
        greedy.vassal = "small"
        greedy.land["p4"] = "large"
        greedy.indemnity = .init(payer: "small", total: 5_000, installments: 1)
        greedy.disarmament = .init(side: "small", share: 0.5)
        #expect(!engine.evaluate(greedy, table: table).accepts)
        let counter = engine.counterOffer(to: greedy, table: table)
        #expect(engine.evaluate(counter, table: table).accepts)
        #expect(counter.vassal == nil)
    }

    @Test func signingAppliesEveryClause() throws {
        var engine = try fixture()
        let table = engine.negotiationTable(with: "small")
        var treaty = engine.statusQuoTreaty(table)
        treaty.indemnity = .init(payer: "small", total: 40, installments: 4)
        treaty.vassal = "small"
        treaty.truceDays = 30
        let message = engine.signTreaty(treaty, with: "small", campaign: nil)
        #expect(message.contains("barış antlaşması imzalandı"))
        #expect(!engine.hostile("large", "small"))
        #expect(engine.state.owners[1] == "large")
        #expect(engine.overlord(of: "small") == "large")
        #expect(engine.state.treatyObligations?.first?.remaining == 4)
        #expect(engine.warRestriction(as: "small", against: "large", campaign: nil) != nil)
        let until = try #require(engine.relationRecord(CountryPair("large", "small")).armisticeUntil)
        #expect(until == engine.state.day + 30)

        let goldBefore = try #require(engine.state.treasuries["large"]?.gold)
        let smallBefore = try #require(engine.state.treasuries["small"]?.gold)
        engine.advanceDay()
        #expect(engine.state.treatyObligations?.first?.remaining == 3)
        let gained = (engine.state.treasuries["large"]?.gold ?? 0) - goldBefore
        let smallGained = (engine.state.treasuries["small"]?.gold ?? 0) - smallBefore
        #expect(gained > smallGained)

        let saved = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(engine.state))
        let reloaded = MilitaryEngine(theater: engine.theater, saved: saved)
        #expect(reloaded.restoredFromSave && reloaded.overlord(of: "small") == "large")
    }

    @Test func controllerFlowRejectsThenSigns() throws {
        let engine = try fixture()
        let controller = MilitaryController(restored: [.modern: engine.state], confirmedEras: [.modern])
        controller.activate(.modern) { engine.theater }
        controller.openNegotiation(with: "small")
        #expect(controller.negotiation != nil && controller.campaignBlocksTime)
        controller.updateTreaty {
            $0.vassal = "small"
            $0.indemnity = .init(payer: "small", total: 9_000, installments: 1)
            $0.disarmament = .init(side: "small", share: 0.5)
        }
        controller.proposeTreaty()
        #expect(controller.negotiation?.rejections == 1 && controller.negotiation?.signed == nil)
        controller.requestCounterOffer()
        controller.proposeTreaty()
        #expect(controller.negotiation?.signed != nil)
        #expect(controller.engine?.hostile("large", "small") == false)
        controller.closeNegotiation()
        #expect(!controller.campaignBlocksTime)
    }
}

@MainActor
struct PeaceNegotiationPreview {
    @Test func zzNegotiationPreview() throws {
        guard let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] else { return }
        AtlasFonts.ensure()
        let scene = MapScene(size: CGSize(width: 1200, height: 800))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        engine.switchPlayer(to: "ottoman")
        _ = engine.setWar(with: "russia", declared: true)
        var state = engine.state
        let ottoman = Set(state.owners.filter { $0.value == "ottoman" }.map(\.key))
        let russian = state.owners.filter { $0.value == "russia" }.map(\.key).sorted()
        let front = russian.filter { !(engine.theater.links[$0] ?? []).allSatisfy { !ottoman.contains($0) } }
        var taken = 0
        for province in front {
            for city in engine.theater.cities(in: province).prefix(2) where taken < 3 {
                if state.cityOwners == nil { state.cityOwners = [:] }
                state.cityOwners?[city.id] = "ottoman"
                taken += 1
            }
        }
        if let lost = ottoman.sorted().first(where: { (engine.theater.links[$0] ?? []).contains(where: front.contains) }),
           let city = engine.theater.cities(in: lost).first {
            state.cityOwners?[city.id] = "russia"
        }
        let controller = MilitaryController(restored: [.historical: state], confirmedEras: [.historical])
        controller.activate(.historical) { engine.theater }
        controller.openNegotiation(with: "russia")
        controller.updateTreaty {
            $0.indemnity = .init(payer: "russia", total: 400, installments: 4)
            $0.tradeConcession = "russia"
        }
        controller.proposeTreaty()
        controller.updateTreaty { $0.tradeConcession = nil; $0.truceDays = 30 }
        let size = CGSize(width: 1440, height: 900)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: ZStack {
            Color(red: 0.45, green: 0.5, blue: 0.45)
            PeaceNegotiationView(military: controller)
        }.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("negotiation.png"))
    }
}
