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
            // Savaş testindeki gibi 30 ek ordu × 6 alay (gerçek oyun durumu).
            let template = engine.state.armies.values.filter { $0.owner == "ottoman" }.min { $0.id < $1.id }!
            let land = engine.held(by: "ottoman").map(\.id).sorted()
            for index in 0..<30 {
                let id = engine.state.nextArmy
                engine.state.nextArmy += 1
                engine.state.armies[id] = MilitaryArmy(id: id, owner: "ottoman", province: land[index % land.count],
                                                       regiments: Array(repeating: template.regiments.first!, count: 6),
                                                       general: nil, movement: nil, lastSupplyReceived: nil, supplyStock: nil,
                                                       routeAfterOccupation: nil, commission: nil, stationCity: nil,
                                                       cityMarch: nil, needsCityTarget: nil)
            }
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
        // Ordudan orduya geçiş (her emirde başka ordu seçmek): panel yeni ordunun ayrıntısını kurar.
        var switches: [Double] = []
        var direct: [Double] = []
        let rounds = ProcessInfo.processInfo.environment["OTTOMAN_PERF_SWITCHES"].flatMap(Int.init) ?? 30
        for index in 0..<rounds {
            if index == 10 { MilitaryMarkers.baselineCreatedBadges = [] }
            if index == 20 {
                let made = MilitaryMarkers.baselineCreatedBadges ?? []
                MilitaryMarkers.baselineCreatedBadges = nil
                print("COST 10 seçimde yeni plaka", made.count)
                for line in made.prefix(12) { print("COST  plaka", line) }
            }
            let t0 = Date()
            military.chooseArmy(own[(index * 7) % own.count].id)
            direct.append(Date().timeIntervalSince(t0))
            try await Task.sleep(nanoseconds: 1_000_000)
            switches.append(Date().timeIntervalSince(t0) - 0.001)
            if index % 5 == 4 {
                let t1 = Date()
                military.selectAllArmies(Array(own.dropFirst(index).prefix(12).map(\.id)))
                try await Task.sleep(nanoseconds: 1_000_000)
                print("COST grup seçimi", String(format: "%.1f ms", (Date().timeIntervalSince(t1) - 0.001) * 1000))
            }
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        print("COST chooseArmy kendisi", String(format: "medyan %.1f ms", direct.sorted()[direct.count / 2] * 1000))
        let sortedSwitches = switches.sorted()
        print("COST ordu değiştirme", String(format: "medyan %.1f ms · en kötü %.1f ms", sortedSwitches[sortedSwitches.count / 2] * 1000, sortedSwitches.last! * 1000))
        military.visible = false
        military.releaseArmies()
        try await measure("hiçbiri seçili değil, panel kapalı")
        window.orderOut(nil)
    }
}
