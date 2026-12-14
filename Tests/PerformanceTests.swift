import AppKit
import QuartzCore
import Combine
import Foundation
import SpriteKit
import Testing
@testable import OttomanMap

/// Oyunun kasıp kasmadığını ölçer: tam arayüz, çok sayıda alay, art arda emirler ve akan zaman.
/// Ölçüm yalnız OTTOMAN_PERF ayarlıysa çalışır (tam testte atlanmaz, sadece hemen biter).
@MainActor
struct PerformanceTests {
    @Test func manyRegimentsAndRapidOrdersStaySmooth() async throws {
        guard ProcessInfo.processInfo.environment["OTTOMAN_PERF"] != nil else { return }
        // Oyunda bu yükleme açılışta arka planda yapılır (AppDelegate); ölçüm de aynı durumdan başlar.
        MilitaryEngine.prepareWalkingGeometry()
        _ = SeaChart.shared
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
        clock.resolveDay = { [weak scene] canCommit, finish in
            guard let scene else { finish(false); return }
            scene.military.advanceDay(while: canCommit, completion: finish)
        }
        if ProcessInfo.processInfo.environment["OTTOMAN_PERF_NOHUD"] == nil {
            view.addStrategyHUD(for: scene, clock: clock, saveGame: {}, exportGame: {}, showMainMenu: {},
                                continueAfterCampaign: {}, restartCampaign: {}, onCountryConfirmed: {})
        }
        // Gerçek oyundaki gibi pencere ekranda çizilir; SpriteKit kareleri kendi döngüsüyle üretir.
        NSApplication.shared.setActivationPolicy(.accessory)
        window.orderFrontRegardless()
        let frameClock = FrameClock()
        view.delegate = frameClock
        view.presentScene(scene)
        scene.prepareMap()
        let military = scene.military
        // Osmanlı: 30 ordu × 6 alay, Rusya ve Sırbistan ile savaş.
        military.baselineReplaceEngine { engine in
            engine.switchPlayer(to: "ottoman")
            _ = engine.setWar(with: "russia", declared: true)
            _ = engine.setWar(with: "serbia", declared: true)
            let template = engine.state.armies.values.filter { $0.owner == "ottoman" }.min { $0.id < $1.id }!
            let land = engine.held(by: "ottoman").map(\.id).sorted()
            for index in 0..<30 {
                let id = engine.state.nextArmy
                engine.state.nextArmy += 1
                let regiments = Array(repeating: template.regiments.first!, count: 6)
                engine.state.armies[id] = MilitaryArmy(id: id, owner: "ottoman", province: land[index % land.count],
                                                       regiments: regiments, general: nil, movement: nil,
                                                       lastSupplyReceived: nil, supplyStock: nil, routeAfterOccupation: nil,
                                                       commission: nil, stationCity: nil, cityMarch: nil, needsCityTarget: nil)
            }
        }
        _ = military.confirmCountry()
        let engine = try #require(military.engine)
        let targets = engine.theater.territories.values.filter { ["russia", "serbia"].contains(engine.state.owners[$0.id] ?? "") }
            .flatMap { engine.theater.cities(in: $0.id) }.map(\.id).sorted()
        let armies = engine.state.armies.values.filter { $0.owner == "ottoman" }.map(\.id).sorted()
        print("PERF ordular", armies.count, "hedef şehir", targets.count)

        var orders: [Double] = []
        var changes = 0
        let changeWatch = military.objectWillChange.sink { _ in changes += 1 }
        defer { changeWatch.cancel() }
        clock.playing = true
        let started = Date()
        var orderIndex = 0
        var footprints: [Double] = []
        while Date().timeIntervalSince(started) < 90 {
            let t0 = Date()
            // Art arda emirler (saniyede 3): tek ordu, her onuncuda on iki ordu birden.
            let army = armies[orderIndex % armies.count]
            military.chooseArmy(army)
            _ = military.send(toCity: targets[orderIndex % targets.count], dayProgress: clock.dayProgress)
            if orderIndex % 10 == 0 {
                military.selectAllArmies(Array(armies.prefix(12)))
                _ = military.send(toCity: targets[(orderIndex * 7) % targets.count], dayProgress: clock.dayProgress)
                footprints.append(Self.footprintMB())
            }
            orders.append(Date().timeIntervalSince(t0))
            orderIndex += 1
            try await Task.sleep(nanoseconds: 330_000_000)
        }
        let frames = zip(frameClock.times.dropFirst(), frameClock.times).map { $0 - $1 }.dropFirst(30)
        let sorted = frames.sorted()
        func ms(_ v: Double) -> String { String(format: "%.1f ms", v * 1000) }
        print("PERF gün", clock.turn - 1, "kare", frames.count, "fps", String(format: "%.1f", Double(frames.count) / 90))
        print("PERF kare aralığı ortalama", ms(frames.reduce(0, +) / Double(max(1, frames.count))),
              "p95", ms(sorted[sorted.count * 95 / 100]), "p99", ms(sorted[sorted.count * 99 / 100]),
              "en kötü", ms(sorted.last ?? 0), "33ms üstü", frames.filter { $0 > 0.034 }.count,
              "100ms üstü", frames.filter { $0 > 0.1 }.count)
        print("PERF arayüz değişikliği", changes)
        print("PERF bellek MB", footprints.map { String(Int($0)) }.joined(separator: " "))
        print("PERF emir ortalama", ms(orders.reduce(0, +) / Double(orders.count)), "en kötü", ms(orders.max() ?? 0))
        window.orderOut(nil)
    }

    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
}

/// SpriteKit'in her çizdiği karenin zamanını kaydeder.
final class FrameClock: NSObject, SKViewDelegate {
    var times: [CFTimeInterval] = []
    func view(_ view: SKView, shouldRenderAtTime time: TimeInterval) -> Bool {
        times.append(CACurrentMediaTime())
        return true
    }
}
