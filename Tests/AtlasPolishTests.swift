#if DEBUG
import AppKit
import SpriteKit
import SwiftUI
import Testing
@testable import OttomanMap

@MainActor
struct AtlasPolishTests {
    @Test func sessionAndOverlayBaseline() async throws {
        guard let path = ProcessInfo.processInfo.environment["OTTOMAN_ATLAS_POLISH"] else { return }
        let output = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let size = CGSize(width: 1100, height: 680)
        let menu = MainMenu(newGame: {}, startCrisis: { _, _ in }, resumableCampaigns: [],
                            resumeGame: {}, loadGame: {})
        try save(menu.frame(width: size.width, height: size.height), name: "ana-menu", scale: 1, in: output)

        let scene = MapScene(size: size)
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let engine = try #require(scene.military.engine)
        let edirne = try #require(HistoricalCityAtlas.citiesByID["city-0010"])
        let filibe = try #require(HistoricalCityAtlas.citiesByID["city-0011"])
        let province = try #require(engine.theater.province(forCity: edirne.id))
        let other = try #require(engine.theater.territory(withKey: "anadolu"))
        var fixture = engine.state
        fixture.armies = Dictionary(uniqueKeysWithValues: (1...12).map { id in
            (id, MilitaryArmy(id: id, owner: "ottoman", province: province, regiments: [Regiment(.redif)]))
        })
        fixture.nextArmy = 13
        let controller = MilitaryController(restored: [.historical: fixture], confirmedEras: [.historical])
        scene.baselineUseMilitary(controller, era: .historical, theater: engine.theater)
        let clock = StrategyClock(scenario: .historical, secondsPerDay: 1)
        clock.resolveDay = { controller.advanceDay(while: $0, completion: $1) }
        scene.clock = clock
        var elapsed: TimeInterval = 0
        func draw(center: CGPoint, km: CGFloat) {
            let scale = km / (MapProjection.kilometersPerUnit(at: center) * MapProjection.scaleBarWidth)
            scene.baselineCamera(center: center, scale: scale)
            elapsed += 1 / 60
            scene.update(elapsed)
        }
        draw(center: edirne.selectionPoint, km: 500)
        var raw = ["workload,frame,cpu_ms"]
        for step in 0..<33 {
            let start = DispatchTime.now().uptimeNanoseconds
            draw(center: edirne.selectionPoint, km: step.isMultiple(of: 2) ? 199.9 : 202)
            raw.append("threshold,\(step),\(milliseconds(since: start))")
        }

        draw(center: try #require(engine.theater.territories[province]).center, km: 115)
        for id in 1...2 {
            controller.chooseArmy(id)
            guard case .accepted = controller.send(to: other.id, dayProgress: 0) else {
                Issue.record("Rumeli–Anadolu yürüyüşü reddedildi")
                return
            }
        }
        let markerCount = scene.baselineLayers.markers.children.count
        for step in 0..<180 {
            let start = DispatchTime.now().uptimeNanoseconds
            controller.selectMapArmy(step % 12 + 1)
            elapsed += 1 / 60
            scene.update(elapsed)
            raw.append("dense-selection,\(step),\(milliseconds(since: start))")
        }
        #expect(scene.baselineLayers.markers.children.count == markerCount)
        controller.open(province: province, construction: true, cityID: edirne.id)
        controller.construct(.trade, in: province, cityID: edirne.id)
        let investmentEngine = try #require(controller.engine)
        let construction = ConstructionSection(military: controller, engine: investmentEngine, clock: clock,
            focus: { _ in }, focusCity: { _ in }, openInvestment: { _, _ in })
        try save(construction.font(.system(size: 11)).foregroundStyle(Color(nsColor: Parchment.ink))
            .buttonStyle(ParchmentButtonStyle()).padding(14).frame(width: 283).parchmentPanel(),
            name: "edirne-yonetim", scale: 2, in: output)
        controller.open(province: province, cityID: edirne.id, recruitment: true)
        let quote = try #require(controller.engine?.recruitmentQuote(.redif, cityID: edirne.id))
        controller.recruit(.redif, displayed: quote)

        clock.cycleSpeed(); clock.cycleSpeed()
        clock.playing = true
        for step in 0..<180 {
            let city = step.isMultiple(of: 2) ? edirne : filibe
            let start = DispatchTime.now().uptimeNanoseconds
            controller.open(province: province, cityID: city.id, recruitment: true)
            elapsed += 1 / 60
            scene.update(elapsed)
            raw.append("panel-3x,\(step),\(milliseconds(since: start))")
            await Task.yield()
        }
        clock.playing = false
        #expect(clock.speed == 3 && controller.day > 0)
        #expect(scene.baselineLayers.markers.children.count <= markerCount + 1)
        try (raw.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("interaction-cpu.csv"),
                                                          atomically: true, encoding: .utf8)

        let checkpoint = scene.captureSession()
        let snapshot = GameSnapshot(map: checkpoint, turn: clock.turn, speed: clock.speed, startDate: clock.startDate,
                                    military: controller.saves, confirmedEras: [.historical])
        let encoded = try snapshot.encoded()
        var counts = [(Int, Int)]()
        for _ in 0..<3 {
            scene.changeScenario(to: .modern)
            let loaded = try GameSnapshot.decode(encoded)
            let restored = MilitaryController(restored: loaded.military ?? [:], confirmedEras: [.historical])
            scene.baselineUseMilitary(restored, era: .historical, theater: engine.theater)
            scene.restoreSession(loaded.map)
            scene.setMilitaryPanelVisible(true)
            scene.setMilitaryPanelVisible(false)
            counts.append((scene.baselineLayers.markers.children.count, scene.baselineLayers.labels.children.count))
        }
        #expect(counts.dropFirst().allSatisfy { $0.0 == counts[0].0 && $0.1 == counts[0].1 })
        let nodeRows = counts.enumerated().map { "\($0.offset + 1),\($0.element.0),\($0.element.1)" }
        try (["reload,marker_nodes,label_nodes"] + nodeRows).joined(separator: "\n")
            .write(to: output.appendingPathComponent("reload-nodes.csv"), atomically: true, encoding: .utf8)

    }

    private func milliseconds(since start: UInt64) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    private func save<V: View>(_ view: V, name: String, scale: CGFloat, in output: URL) throws {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = scale
        let image = try #require(renderer.cgImage)
        let bytes = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try bytes.write(to: output.appendingPathComponent("\(name).png"))
    }
}
#endif
