import AppKit
import SwiftUI
import Testing
@testable import OttomanMap

@MainActor @Suite(.serialized)
struct ReformTests {
    private func opening(player: String, era: MapScenario = .historical) throws -> MilitaryEngine {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: era, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        try #require(engine.state.treasuries[player] != nil)
        engine.switchPlayer(to: player)
        return engine
    }

    @Test func catalogIsAConsistentTree() throws {
        let catalog = Reform.historical
        #expect(catalog.count == 18)
        for branch in Reform.Branch.allCases {
            #expect(catalog.filter { $0.branch == branch }.count == 6, "\(branch)")
            #expect(catalog.contains { $0.branch == branch && $0.requires.isEmpty }, "\(branch) kökü yok")
        }
        for reform in catalog {
            #expect(!reform.effects.isEmpty, "\(reform.id)")
            #expect(!reform.effectLine.isEmpty)
            #expect(reform.requires.allSatisfy { Reform.historicalByID[$0] != nil })
        }
    }

    @Test func startingSpendsGoldAndOneRunsAtATime() throws {
        var engine = try opening(player: "ottoman")
        _ = engine.adjustPlayerGold(by: 20_000, title: nil)
        let root = try #require(Reform.historicalByID["vilayet-idaresi"])
        let cost = engine.reformCost(root, for: "ottoman")
        #expect(cost >= root.minimumGold)
        let before = try #require(engine.state.treasuries["ottoman"]?.gold)
        #expect(engine.reformIssue("adliye") != nil, "önkoşulu olmayan ıslahat başlamamalı")
        engine.startReform(root.id, quotedCost: cost)
        #expect(engine.state.treasuries["ottoman"]?.gold == before - Double(cost))
        #expect(engine.reformProject("ottoman")?.id == root.id)
        #expect(engine.reformIssue("telgraf") != nil, "aynı anda ikinci ıslahat başlamamalı")
        #expect(engine.startReform("telgraf").contains("sürüyor"))
        #expect(engine.state.treasuries["ottoman"]?.gold == before - Double(cost))
        for _ in 1...root.days { engine.advanceDay() }
        #expect(engine.adoptedReforms("ottoman") == [root.id])
        #expect(engine.reformProject("ottoman") == nil)
        #expect(engine.reformStatus(Reform.historicalByID["nufus-sayimi"]!, for: "ottoman") == .available)
    }

    @Test func staleQuoteIsRejected() throws {
        var engine = try opening(player: "ottoman")
        _ = engine.adjustPlayerGold(by: 20_000, title: nil)
        let root = try #require(Reform.historicalByID["telgraf"])
        let cost = engine.reformCost(root, for: "ottoman")
        let gold = engine.state.treasuries["ottoman"]?.gold
        #expect(engine.startReform(root.id, quotedCost: cost + 10).contains("değişti"))
        #expect(engine.state.treasuries["ottoman"]?.gold == gold)
        #expect(engine.reformProject("ottoman") == nil)
    }

    @Test func effectsReachIncomeUpkeepRecruitmentAndConstruction() throws {
        let plain = try opening(player: "ottoman")
        var reformed = plain
        reformed.state.reforms = ["ottoman": ["vilayet-idaresi", "ordu-nizamnamesi", "yedek-ordu", "telgraf"]]
        let base = try #require(plain.treasuryProjection().accounts["ottoman"])
        let after = try #require(reformed.treasuryProjection().accounts["ottoman"])
        #expect(abs(after.centerShare - base.centerShare * 1.04) < 0.001)
        #expect(base.upkeep > 0)
        #expect(after.upkeep < base.upkeep)
        #expect(reformed.recruitmentPrice(.regular, owner: "ottoman") < plain.recruitmentPrice(.regular, owner: "ottoman"))
        let province = try #require(plain.held(by: "ottoman").first(where: \.isCapital)?.id)
        let slow = plain.constructionEstimate(.production, in: province)
        let fast = reformed.constructionEstimate(.production, in: province)
        #expect(fast.duration < slow.duration)
        #expect(fast.cost < slow.cost)
        // Başkasının ıslahatı etkilemez.
        #expect(reformed.recruitmentPrice(.regular, owner: "russia") == plain.recruitmentPrice(.regular, owner: "russia"))
    }

    @Test func reformsSurviveSaving() throws {
        var engine = try opening(player: "ottoman")
        engine.state.reforms = ["ottoman": ["telgraf"]]
        engine.state.reformProjects = ["ottoman": .init(id: "gumruk", remainingDays: 5, paidGold: 400)]
        let data = try JSONEncoder().encode(engine.state)
        let restored = try JSONDecoder().decode(MilitaryState.self, from: data)
        #expect(restored.reforms == engine.state.reforms)
        #expect(restored.reformProjects == engine.state.reformProjects)
    }

    @Test func modernEraHasNoReforms() throws {
        let engine = try opening(player: "CHE", era: .modern)
        #expect(engine.reformCatalog.isEmpty)
        #expect(engine.reformIssue("telgraf") != nil)
    }

    /// OTTOMAN_PREVIEW=<klasör>: ıslahat panelini görüntü olarak kaydeder (reforms.png).
    @Test func zzReformPanelPreview() throws {
        guard let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] else { return }
        AtlasFonts.ensure()
        var engine = try opening(player: "ottoman")
        _ = engine.adjustPlayerGold(by: 3_000, title: nil)
        engine.state.reforms = ["ottoman": ["ordu-nizamnamesi", "telgraf", "vilayet-idaresi"]]
        engine.state.reformProjects = ["ottoman": .init(id: "gumruk", remainingDays: 9, paidGold: 900)]
        let controller = MilitaryController(restored: [.historical: engine.state], confirmedEras: [.historical])
        controller.activate(.historical) { engine.theater }
        let size = CGSize(width: 760, height: 900)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: ZStack {
            Color(red: 0.10, green: 0.16, blue: 0.22)
            ReformPanel(military: controller, close: {})
        }.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("reforms.png"))
    }

    /// Hırslı dünyada zengin AI devletleri atıl altını ıslahata çevirir.
    @Test func richStatesInvestInReforms() throws {
        var engine = try opening(player: "swiss")
        for _ in 1...365 {
            engine.advanceDay(aiPolicy: .economy, diplomacy: true, warAI: true, distributedAI: true, ambitions: true)
        }
        let adopted = (engine.state.reforms ?? [:]).filter { $0.key != "swiss" }
        let total = adopted.values.reduce(0) { $0 + $1.count }
        let gold = engine.state.treasuries.filter { ["ottoman", "russia", "britain", "france"].contains($0.key) }
            .map { "\($0.key)=\(Int($0.value.gold))" }.sorted()
        print("REFORM states=\(adopted.count) adopted=\(total) gold=\(gold)")
        for (owner, list) in adopted.sorted(by: { $0.key < $1.key }) { print("REFORM \(owner): \(list.joined(separator: ", "))") }
        #expect(adopted.count >= 8)
        #expect(total >= 25)
        #expect(engine.state.reforms?["swiss"] == nil)
    }
}
