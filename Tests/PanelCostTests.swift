import AppKit
import Foundation
import SpriteKit
import SwiftUI
import Testing
@testable import OttomanMap

/// HUD parçalarının tek bir güncellemesinin ana iş parçacığında kaç milisaniye sürdüğünü ölçer (OTTOMAN_PERF ile).
@MainActor
struct PanelCostTests {
    @Test func panelUpdateCost() async throws {
        guard ProcessInfo.processInfo.environment["OTTOMAN_PERF"] != nil else { return }
        MilitaryEngine.prepareWalkingGeometry()
        let size = CGSize(width: 1440, height: 900)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        let view = MapView(frame: CGRect(origin: .zero, size: size))
        window.contentView = view
        let scene = MapScene(size: size)
        scene.baselineUseBundledMapData()
        scene.military = MilitaryController(restored: [:], confirmedEras: [.historical], campaign: nil, continuation: nil,
                                            dispatches: [:], aiPolicy: .economy, diplomacyEnabled: true,
                                            warAIEnabled: true, distributedAI: true, ambitionsEnabled: true)
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        let clock = StrategyClock(snapshot: nil, scenario: .historical, secondsPerDay: 2)
        scene.clock = clock
        view.addStrategyHUD(for: scene, clock: clock, saveGame: {}, exportGame: {}, showMainMenu: {},
                            continueAfterCampaign: {}, restartCampaign: {}, onCountryConfirmed: {})
        NSApplication.shared.setActivationPolicy(.accessory)
        window.orderFrontRegardless()
        view.presentScene(scene)
        scene.prepareMap()
        let military = scene.military
        military.baselineReplaceEngine { engine in
            engine.switchPlayer(to: "ottoman")
            _ = engine.setWar(with: "russia", declared: true)
            _ = engine.setWar(with: "serbia", declared: true)
        }
        let engine = try #require(military.engine)
        let own = engine.state.armies.values.filter { $0.owner == "ottoman" }.sorted { $0.id < $1.id }
        let commissioned = own.first { $0.commission != nil } ?? own[0]
        print("COST ordu", own.count, "komisyonlu", own.filter { $0.commission != nil }.count)

        func measure(_ label: String) async throws {
            for _ in 0..<5 { try await Task.sleep(nanoseconds: 20_000_000) }
            var costs: [Double] = []
            for index in 0..<30 {
                // Panelin gösterdiği veriyi değiştirmeyen bir motor değişikliği: yalnız güncelleme maliyeti ölçülür.
                military.baselineReplaceEngine { $0.state.nextArmy += index % 2 == 0 ? 1 : 0 }
                let t0 = Date()
                try await Task.sleep(nanoseconds: 1_000_000)
                costs.append(Date().timeIntervalSince(t0) - 0.001)
                try await Task.sleep(nanoseconds: 40_000_000)
            }
            let sorted = costs.sorted()
            print("COST", label, String(format: "medyan %.1f ms · en kötü %.1f ms", sorted[sorted.count / 2] * 1000, sorted.last! * 1000))
        }
        if ProcessInfo.processInfo.environment["OTTOMAN_PERF_GROUP_ONLY"] != nil {
            military.open(province: commissioned.province)
            military.selectAllArmies(Array(own.prefix(12).map(\.id)))
            for _ in 0..<12 { try await measure("grup uzun") }
            return
        }
        military.visible = false
        try await measure("panel kapalı")
        military.open(province: commissioned.province)
        try await measure("vilayet görünümü")
        military.chooseArmy(commissioned.id)
        try await measure("tek ordu (\(commissioned.commission != nil ? "komisyonlu" : "komisyonsuz"))")
        military.selectAllArmies(Array(own.prefix(12).map(\.id)))
        try await measure("12 ordu grubu")
        military.visible = false
        military.releaseArmies()
        try await measure("hiçbiri seçili değil, panel kapalı")
        window.orderOut(nil)
    }
}
