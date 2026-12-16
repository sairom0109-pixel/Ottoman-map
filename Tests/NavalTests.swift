import CoreGraphics
import Foundation
import SpriteKit
import SwiftUI
import Testing
@testable import OttomanMap

struct SeaChartTests {
    @Test func coastsStraitsAndSeas() throws {
        let chart = try #require(SeaChart.shared)
        if let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] {
            let image = chart.debugPixels(lon: 24...34, lat: 28...46)
            var ppm = Data("P6 \(image.width) \(image.height) 255\n".utf8)
            ppm.append(contentsOf: image.rgb)
            try ppm.write(to: URL(fileURLWithPath: folder).appendingPathComponent("sea.ppm"))
        }
        let coastal = ["city-0026", "city-0031", "city-0013", "city-0043", "city-0055", "city-0069", "city-0140",
                       "city-0007", "city-0044", "city-0059", "city-0063", "city-0142", "city-0036", "city-0039"]
        for city in coastal { #expect(chart.isCoastal(city), "\(HistoricalCityAtlas.citiesByID[city]?.name ?? city) kıyıda olmalı") }
        for city in ["city-0037", "city-0141", "city-0038", "city-0041", "city-0046", "city-0052", "city-0105", "city-0138", "city-0068", "city-0003", "city-0034"] {
            #expect(!chart.isCoastal(city), "\(HistoricalCityAtlas.citiesByID[city]?.name ?? city) iç kesimde")
        }
        print("Kıyı şehri:", chart.portCells.count, "/", HistoricalCityAtlas.citiesByID.count)
        // Karadeniz ↔ Akdeniz (boğazlar), Akdeniz ↔ Kızıldeniz (Süveyş), Hazar ayrı.
        #expect(chart.sameSea("city-0043", "city-0031"))
        #expect(chart.sameSea("city-0140", "city-0069"))
        #expect(chart.sameSea("city-0059", "city-0063"))
        #expect(chart.sameSea("city-0026", "city-0063"))
        #expect(!chart.sameSea("city-0142", "city-0026"))
        for (a, b) in [("city-0026", "city-0043"), ("city-0026", "city-0031"), ("city-0140", "city-0069"), ("city-0059", "city-0063")] {
            let start = Date()
            let voyage = try #require(chart.voyage(from: a, to: b))
            print(HistoricalCityAtlas.citiesByID[a]!.name, "→", HistoricalCityAtlas.citiesByID[b]!.name,
                  Int(voyage.kilometers), "km", voyage.points.count, "nokta", String(format: "%.3f sn", Date().timeIntervalSince(start)))
            #expect(voyage.kilometers > 200)
        }
    }
}

@MainActor
struct NavalWarfareTests {
    private func engine() throws -> MilitaryEngine {
        let scene = MapScene(size: CGSize(width: 1200, height: 800))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        engine.switchPlayer(to: "ottoman")
        engine.state.treasuries["ottoman"]?.gold = 60_000
        engine.state.treasuries["ottoman"]?.manpower = 20_000
        return engine
    }

    private let dersaadet = "city-0026", odessa = "city-0140", antalya = "city-0039"

    private func station(_ engine: inout MilitaryEngine, at city: String) throws -> Int {
        let army = try #require(engine.state.armies.values.filter { $0.owner == "ottoman" }.min { $0.id < $1.id })
        engine.state.armies[army.id]?.province = try #require(engine.theater.province(forCity: city))
        engine.state.armies[army.id]?.stationCity = city
        engine.state.armies[army.id]?.movement = nil
        engine.state.armies[army.id]?.cityMarch = nil
        engine.state.armies[army.id]?.routeAfterOccupation = nil
        return army.id
    }

    @Test func harborThenShipyardThenWarship() throws {
        var engine = try engine()
        #expect(engine.harborLevel(antalya) == 0 && engine.harborLevel(dersaadet) == 2)
        #expect(engine.harborLevel("city-0038") == 0)   // Konya: iç kesim
        #expect(engine.harborIssue("city-0038", owner: "ottoman") != nil)
        // Tersane doğrudan kurulur (limanı da içerir).
        let started = engine.buildHarbor(antalya, target: 2)
        #expect(started.contains("Tersane"))
        #expect(engine.harborIssue(antalya, owner: "ottoman", target: 1) != nil)
        for _ in 0..<HarborBalance.levels[1].days { engine.advanceDay() }
        #expect(engine.harborLevel(antalya) == 2)
        let gold = engine.state.treasuries["ottoman"]?.gold ?? 0
        let manpower = engine.state.treasuries["ottoman"]?.manpower ?? 0
        let message = engine.orderShip(.ironclad, at: antalya)
        #expect(engine.state.treasuries["ottoman"]?.manpower == manpower - ShipKind.ironclad.manpower)
        #expect(message.contains("kızağa"))
        #expect((engine.state.treasuries["ottoman"]?.gold ?? 0) <= gold - Double(ShipKind.ironclad.gold) + 1)
        #expect(engine.shipIssue(.corvette, at: antalya, owner: "ottoman") != nil)   // tek kızak
        for _ in 0..<ShipKind.ironclad.days { engine.advanceDay() }
        let fleet = try #require(engine.fleets(of: "ottoman").first)
        #expect(fleet.port == antalya && fleet.hull == 100 && fleet.kind == .ironclad && fleet.marines == ShipKind.ironclad.marines)
        #expect(engine.landingIssue(fleet) != nil)   // kendi limanında çıkarma yok
        #expect(engine.upkeep("ottoman") >= ShipKind.ironclad.upkeep)

        let data = try JSONEncoder().encode(engine.state)
        let saved = try JSONDecoder().decode(MilitaryState.self, from: data)
        let restored = MilitaryEngine(theater: engine.theater, saved: saved)
        #expect(restored.restoredFromSave)
        #expect(restored.state.fleets?[fleet.id]?.port == antalya && restored.harborLevel(antalya) == 2)
    }

    @Test func armySailsAcrossTheBlackSeaWithOneOrder() throws {
        var engine = try engine()
        let russia = try #require(engine.cityOwner(odessa))
        _ = engine.setWar(with: russia, declared: true)
        let id = try station(&engine, at: dersaadet)
        let army = try #require(engine.state.armies[id])
        let plan = try #require(engine.cityMarchPlan(army, to: odessa))
        #expect(plan.naval == true && (plan.waypoints?.count ?? 0) > 2)
        let result = engine.orderCity(id, to: odessa)
        guard case .accepted(let days) = result else { Issue.record("Deniz seferi reddedildi: \(result.message)"); return }
        #expect(days <= 10)
        #expect(engine.cityMarchPoints(army, march: plan).count == plan.waypoints?.count)
        let strength = army.strength
        for _ in 0..<days { engine.advanceDay() }
        let landed = try #require(engine.state.armies[id])
        #expect(landed.stationCity == odessa && landed.cityMarch == nil)
        #expect(landed.province == engine.theater.province(forCity: odessa))
        #expect(landed.strength >= strength * 9 / 10)

        // Limansız iç şehirden denize çıkılamaz; açıklayıcı ipucu verilir.
        var inland = try self.engine()
        _ = inland.setWar(with: russia, declared: true)
        let walker = try station(&inland, at: "city-0038")
        let hint = inland.seaMarchHint(try #require(inland.state.armies[walker]), to: odessa)
        #expect(hint?.contains("liman") == true)
    }

    @Test func warshipsFightBlockadeAndBombard() throws {
        var engine = try engine()
        let russia = try #require(engine.cityOwner(odessa))
        _ = engine.setWar(with: russia, declared: true)
        engine.state.fleets = [
            1: .init(id: 1, owner: "ottoman", kind: .ironclad, hull: 100, port: dersaadet),
            2: .init(id: 2, owner: russia, kind: .corvette, hull: 100, port: odessa)
        ]
        engine.state.nextFleet = 3
        #expect(engine.blockaded(odessa, for: "ottoman"))
        let order = engine.orderFleet(1, to: odessa)
        guard case .accepted(let days) = order else { Issue.record("Donanma emri reddedildi: \(order.message)"); return }
        // Barıştaki bir ülkenin limanına gidilmez.
        let peaceful = engine.cityOwner("city-0121").map { engine.hostile("ottoman", $0) } ?? true
        if !peaceful, case .accepted = engine.orderFleet(1, to: "city-0121") { Issue.record("Barıştaki limana gidildi") }
        for _ in 0..<days { engine.advanceDay() }
        #expect(engine.state.fleets?[1]?.docked == true && engine.state.fleets?[1]?.port == odessa)
        for _ in 0..<12 { engine.advanceDay() }
        let corvette = engine.state.fleets?[2]
        #expect(corvette == nil || corvette?.port != odessa || corvette?.docked == false)
        let ironclad = try #require(engine.state.fleets?[1])
        #expect(ironclad.hull < 100 && ironclad.hull > 40)
        #expect(!engine.blockaded(odessa, for: "ottoman") && engine.blockaded(odessa, for: russia))

        // Kuşatma: aynı ordu, gemi desteğiyle daha hızlı ilerler.
        func siegeGain(withFleet: Bool) throws -> Double {
            var trial = engine
            if !withFleet { trial.state.fleets = [:] }
            trial.state.armies = trial.state.armies.filter { $0.value.owner != russia || trial.state.armies[$0.key]?.stationCity != odessa }
            let id = try station(&trial, at: odessa)
            trial.state.armies = trial.state.armies.filter { $0.key == id || $0.value.province != trial.state.armies[id]!.province }
            trial.state.citySieges = [:]
            trial.resolveCitySieges(coverage: [:])
            return trial.state.citySieges?[odessa]?.progress ?? 100
        }
        let plain = try siegeGain(withFleet: false), supported = try siegeGain(withFleet: true)
        #expect(supported > plain)
    }
}

@MainActor
struct NavalPreviewTests {
    @Test func zzNavalPreview() throws {
        guard let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] else { return }
        AtlasFonts.ensure()
        let scene = MapScene(size: CGSize(width: 1200, height: 800))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        engine.switchPlayer(to: "ottoman")
        let dersaadet = "city-0026", odessa = "city-0140"
        let russia = try #require(engine.cityOwner(odessa))
        _ = engine.setWar(with: russia, declared: true)
        engine.state.treasuries["ottoman"]?.gold = 4_000
        engine.state.fleets = [
            1: .init(id: 1, owner: "ottoman", kind: .ironclad, hull: 86, port: dersaadet),
            2: .init(id: 2, owner: "ottoman", kind: .corvette, hull: 100, port: dersaadet),
            3: .init(id: 3, owner: russia, kind: .corvette, hull: 64, port: odessa)
        ]
        engine.state.nextFleet = 4
        _ = engine.orderFleet(2, to: odessa)
        engine.state.fleets?[2]?.voyage?.remaining = 2
        let army = try #require(engine.state.armies.values.filter { $0.owner == "ottoman" }.min { $0.id < $1.id })
        engine.state.armies[army.id]?.province = try #require(engine.theater.province(forCity: dersaadet))
        engine.state.armies[army.id]?.stationCity = dersaadet
        engine.state.armies[army.id]?.movement = nil
        _ = engine.orderCity(army.id, to: "city-0043")
        engine.state.armies[army.id]?.cityMarch?.remaining = 2
        engine.state.treasuries["ottoman"]?.manpower = 20_000
        // Bina kimlikleri önizlemede görünsün: azalan getirili ticaret hanı, atölye ve kışla.
        engine.state.cityBuildings = ["city-0039": [.trade: 2, .production: 1, .barracks: 1]]

        let controller = MilitaryController(restored: [.historical: engine.state], confirmedEras: [.historical])
        controller.activate(.historical) { engine.theater }
        let province = try #require(engine.theater.province(forCity: dersaadet))
        controller.open(province: province, construction: true, cityID: dersaadet)
        let live = try #require(controller.engine)
        let clock = StrategyClock(scenario: .historical)
        let size = CGSize(width: 380, height: 760)
        let host = NSHostingView(rootView: ScrollView {
            ConstructionSection(military: controller, engine: live, clock: clock, focus: { _ in }, focusCity: { _ in },
                                openInvestment: { _, _ in }).padding(12)
        }.frame(width: size.width, height: size.height).background(Color(nsColor: Parchment.light)).environment(\.colorScheme, .light))
        try snapshot(host, size: size, to: folder, name: "harbor-panel.png")

        let antalya = "city-0039"
        let antalyaProvince = try #require(engine.theater.province(forCity: antalya))
        controller.open(province: antalyaProvince, construction: true, cityID: antalya)
        let tall = CGSize(width: 380, height: 1500)
        let building = NSHostingView(rootView: ScrollView {
            ConstructionSection(military: controller, engine: try! #require(controller.engine), clock: clock, focus: { _ in },
                                focusCity: { _ in }, openInvestment: { _, _ in }).padding(12)
        }.frame(width: tall.width, height: tall.height).background(Color(nsColor: Parchment.light)).environment(\.colorScheme, .light))
        try snapshot(building, size: tall, to: folder, name: "antalya-buildings.png")
        controller.open(province: province, cityID: dersaadet, recruitment: true)
        let recruit = NSHostingView(rootView: MilitaryPanel(military: controller, clock: clock, focus: { _ in })
            .frame(width: 400, height: 2600).environment(\.colorScheme, .light))
        try snapshot(recruit, size: CGSize(width: 400, height: 2600), to: folder, name: "ship-recruit.png")

        controller.selectFleet(1)
        let bar = NSHostingView(rootView: ArmySelectionBar(military: controller).padding(10)
            .frame(width: 760, height: 80).background(Color(red: 0.45, green: 0.5, blue: 0.45)))
        try snapshot(bar, size: CGSize(width: 760, height: 80), to: folder, name: "fleet-bar.png")

        let markers = MilitaryMarkers()
        markers.rebuild(using: live, player: "ottoman", selected: nil, selectedFleet: 1, dayProgress: 0.5)
        let mapScene = SKScene(size: CGSize(width: 900, height: 560))
        mapScene.backgroundColor = NSColor(srgbRed: 0.62, green: 0.72, blue: 0.74, alpha: 1)
        let camera = SKCameraNode()
        camera.setScale(0.075)
        camera.position = MapProjection.point(longitude: 32.5, latitude: 43)
        mapScene.addChild(camera)
        mapScene.camera = camera
        let view = SKView(frame: CGRect(origin: .zero, size: mapScene.size))
        if let shore = SeaChart.shared {
            // Kıyı hücrelerini kaba bir zemin olarak çiz: önizlemede hangi şehrin limanda olduğu görülsün.
            for (city, _) in shore.portCells where live.harborLevel(city) > 0 {
                guard let point = HistoricalCityAtlas.citiesByID[city]?.selectionPoint else { continue }
                let dot = SKShapeNode(circleOfRadius: 0.35)
                dot.fillColor = .white
                dot.position = point
                mapScene.addChild(dot)
            }
        }
        mapScene.addChild(markers)
        let viewport = CGRect(x: camera.position.x - 450 * 0.075, y: camera.position.y - 280 * 0.075, width: 900 * 0.075, height: 560 * 0.075)
        markers.layout(in: viewport, scale: 0.075, exclusions: [])
        view.presentScene(mapScene)
        if let texture = view.texture(from: mapScene) {
            let data = NSBitmapImageRep(cgImage: texture.cgImage()).representation(using: .png, properties: [:])
            try data?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("naval-markers.png"))
        }
    }

    private func snapshot(_ host: NSView, size: CGSize, to folder: String, name: String) throws {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        host.frame = CGRect(origin: .zero, size: size)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }
}

@MainActor
struct NavalLandingTests {
    @Test func warshipLandsItsMarinesOnAnEnemyCoast() throws {
        let scene = MapScene(size: CGSize(width: 1200, height: 800))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        engine.switchPlayer(to: "ottoman")
        let odessa = "city-0140"
        let russia = try #require(engine.cityOwner(odessa))
        _ = engine.setWar(with: russia, declared: true)
        engine.state.fleets = [1: .init(id: 1, owner: "ottoman", kind: .ironclad, hull: 100, port: "city-0026", troops: 500)]
        engine.state.nextFleet = 2
        guard case .accepted(let days) = engine.orderFleet(1, to: odessa) else { Issue.record("Emir reddedildi"); return }
        for _ in 0..<days { engine.advanceDay() }
        let fleet = try #require(engine.state.fleets?[1])
        #expect(fleet.port == odessa && engine.landingIssue(fleet) == nil)
        let before = Set(engine.state.armies.keys)
        let message = engine.landTroops(1)
        #expect(message.contains("Çıkarma"))
        let landed = try #require(engine.state.armies.values.first { !before.contains($0.id) })
        #expect(landed.owner == "ottoman" && landed.stationCity == odessa && landed.strength == 500)
        #expect(engine.state.fleets?[1]?.marines == 0 && engine.landingIssue(engine.state.fleets![1]!) != nil)
        engine.advanceDay()
        let attacked = engine.state.citySieges?[odessa] != nil || engine.state.cityBattles?[odessa] != nil
            || engine.cityOwner(odessa) == "ottoman"
        #expect(attacked)
        let data = try JSONEncoder().encode(engine.state)
        #expect(MilitaryEngine(theater: engine.theater, saved: try JSONDecoder().decode(MilitaryState.self, from: data)).restoredFromSave)
    }
}
