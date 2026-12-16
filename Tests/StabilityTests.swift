#if DEBUG
import AppKit
import SwiftUI
import Testing
@testable import OttomanMap

/// Asayiş: fetih sarsıntısı, yabancı yönetim ve inanç, isyan ve jandarma.
@MainActor
struct StabilityTests {
    private func world() -> MilitaryTheater {
        let home = MilitaryTerritory(id: 1, name: "Rumeli", owner: "ottoman", ownerName: "Osmanlı",
            center: MapProjection.point(longitude: 26.56, latitude: 41.68),
            population: 100, income: 8, terrain: .plains, fort: 2, isCapital: true)
        let border = MilitaryTerritory(id: 2, name: "Sırbistan", owner: "serbia", ownerName: "Sırbistan",
            center: .zero, population: 100, income: 6, terrain: .plains, fort: 0, isCapital: true)
        return .init(era: .historical, territories: [1: home, 2: border], links: [1: [2], 2: [1]],
                     provinceIDsByKey: ["anadolu": 1])
    }

    @Test func faithFamiliesComeFromRulerData() {
        #expect(MilitaryEngine.faithFamily("Sünni İslam") == "islam")
        #expect(MilitaryEngine.faithFamily("İslam (Sünni hanedan, Şii çoğunluk)") == "islam")
        #expect(MilitaryEngine.faithFamily("Ortodoks Hristiyanlık") == "christian")
        #expect(MilitaryEngine.faithFamily("Protestan çoğunluk, Katolik azınlık") == "christian")
        #expect(MilitaryEngine.faithFamily("Şinto ve Budizm") == "eastern")
        #expect(MilitaryEngine.faithFamily(nil) == nil)
        let engine = MilitaryEngine(theater: world())
        #expect(engine.faith(of: "ottoman") == "islam")
        #expect(engine.faith(of: "serbia") == "christian")
    }

    @Test func gameStartsInBalanceWithoutIncomeLoss() {
        var engine = MilitaryEngine(theater: world())
        let before = engine.treasuryProjection().accounts["ottoman"]!.centerShare
        engine.advanceDay()
        for province in [1, 2] {
            #expect(engine.stability(in: province) == engine.stabilityTarget(in: province))
            #expect(engine.stabilityIncomeFactor(in: province) == 1)
            #expect(!engine.inRevolt(province))
        }
        #expect(engine.treasuryProjection().accounts["ottoman"]!.centerShare == before)
    }

    @Test func conquestShakesOrderAndCutsIncome() {
        var engine = MilitaryEngine(theater: world())
        engine.advanceDay()
        let homeShare = engine.treasuryProjection().accounts["ottoman"]!.centerShare
        engine.state.owners[2] = "ottoman"
        engine.state.armies = engine.state.armies.filter { $0.value.owner != "serbia" }
        engine.advanceDay()
        let titles = engine.stabilityFactors(in: 2).map(\.title)
        #expect(titles.contains("Yabancı yönetim"))
        #expect(titles.contains("Farklı inanç"))
        #expect(engine.stability(in: 2) <= StabilityRules.conquestCeiling + StabilityRules.dailyDrift)
        let factor = engine.stabilityIncomeFactor(in: 2)
        #expect(factor < 1 && factor >= 0.5)
        // Yeni toprak gelir getirir ama asayiş oranında.
        let share = engine.treasuryProjection().accounts["ottoman"]!.centerShare
        #expect(abs(share - (homeShare + 6 * factor)) < 1e-6)
        // Zamanla hedefe toparlanır.
        for _ in 0..<40 { engine.advanceDay() }
        #expect(engine.stability(in: 2) == engine.stabilityTarget(in: 2))
    }

    @Test func neglectedConquestRevoltsAndGendarmesEndIt() throws {
        var engine = MilitaryEngine(theater: world())
        engine.state.owners[2] = "ottoman"
        engine.state.armies = engine.state.armies.filter { $0.value.owner != "serbia" }
        engine.state.wars.insert(CountryPair("ottoman", "serbia"))
        // Ağır vergi: hedef 70 − 20 yabancı − 15 inanç − 7 savaş − 9 vergi = 19.
        // Bu test dünyasında 2. vilayetin şehri yok: binalar vilayet düzeyinde tutulur.
        #expect(engine.theater.cities(in: 2).isEmpty)
        engine.state.buildings = [2: [.tax: 3]]
        engine.advanceDay()
        #expect(engine.stabilityTarget(in: 2) < StabilityRules.revoltBelow)
        for _ in 0..<StabilityRules.revoltAfterDays + 6 { engine.advanceDay() }
        #expect(engine.inRevolt(2))
        #expect(engine.stabilityIncomeFactor(in: 2) == 0)
        #expect(engine.constructionIssue(.trade, in: 2)?.contains("isyan") == true)
        _ = engine.adjustGold(for: "ottoman", by: 5_000, title: nil)
        #expect(engine.recruitmentIssue(.regular, in: 2)?.contains("isyan") == true)
        #expect(MilitaryController.revoltNotices(between: MilitaryEngine(theater: world()), and: engine).isEmpty,
                "önceden oyuncunun olmayan vilayet için haber yok")

        let cost = engine.gendarmerieCost(in: 2)
        let gold = engine.state.treasuries["ottoman"]!.gold
        #expect(engine.sendGendarmerie(to: 2, quotedCost: cost + 5).contains("değişti"))
        engine.sendGendarmerie(to: 2, quotedCost: cost)
        #expect(engine.state.treasuries["ottoman"]!.gold == gold - Double(cost))
        #expect(engine.gendarmerieIssue(in: 2)?.contains("zaten") == true)
        let before = engine
        for _ in 0..<20 { engine.advanceDay() }
        #expect(!engine.inRevolt(2))
        let notices = MilitaryController.revoltNotices(between: before, and: engine)
        #expect(notices.map(\.title) == ["İsyan bastırıldı"])
        // Jandarma süresi dolunca kayıt temizlenir.
        for _ in 0..<StabilityRules.gendarmerieDays { engine.advanceDay() }
        #expect(engine.state.stability?[2]?.gendarmerieUntil == nil)
    }

    @Test func garrisonsAndReformsCalmTheLand() {
        var engine = MilitaryEngine(theater: world())
        let base = engine.stabilityTarget(in: 1)
        engine.state.reforms = ["ottoman": ["vilayet-idaresi", "nufus-sayimi", "adliye"]]
        #expect(engine.stabilityTarget(in: 1) == min(100, base + 10))
        // Garnizonu çekilen vilayet 10 puan kaybeder.
        let hadGarrison = engine.stabilityFactors(in: 1).contains { $0.title == "Garnizon" }
        engine.state.armies = engine.state.armies.filter { $0.value.owner != "ottoman" }
        #expect(engine.stabilityTarget(in: 1) == min(100, base + 10) - (hadGarrison ? Double(StabilityRules.garrison) : 0))
    }

    /// Tek tek alınan şehirler de yabancı yönetimin yükünü taşır (vilayet el değiştirmese bile).
    @Test func occupiedCitiesYieldLessToTheirNewMasters() throws {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        engine.switchPlayer(to: "ottoman")
        let serbian = try #require(engine.held(by: "serbia").first?.id)
        let city = try #require(engine.theater.cities(in: serbian).first?.id)
        #expect(engine.occupiedCityTarget(city, controller: "serbia") == nil)
        engine.state.wars.insert(CountryPair("ottoman", "serbia"))
        if engine.state.cityOwners == nil { engine.state.cityOwners = [:] }
        engine.state.cityOwners?[city] = "ottoman"
        // 70 − 20 yabancı − 15 inanç − 7 savaş = 28 → gelir %78.
        #expect(engine.occupiedCityTarget(city, controller: "ottoman") == 28)
        #expect(abs(engine.occupiedCityIncomeFactor(city, controller: "ottoman") - 0.78) < 1e-9)
        // Barışta aynı inançtan bir devlet için yük daha hafif ve gelir tam.
        engine.state.wars.remove(CountryPair("ottoman", "serbia"))
        engine.state.cityOwners?[city] = "montenegro"
        #expect(engine.occupiedCityTarget(city, controller: "montenegro") == 50)
        #expect(engine.occupiedCityIncomeFactor(city, controller: "montenegro") == 1)
    }

    @Test func stabilitySurvivesSaving() throws {
        var engine = MilitaryEngine(theater: world())
        engine.advanceDay()
        engine.state.stability?[2]?.revolt = true
        engine.state.stability?[2]?.gendarmerieUntil = 30
        let restored = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(engine.state))
        #expect(restored.stability == engine.state.stability)
    }

    /// Bütün dünya, bir yıl: isyanlar olur ama dünya isyan içinde boğulmaz; AI jandarma kullanır.
    @Test func theWorldStaysGovernable() throws {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        engine.switchPlayer(to: "swiss")
        var revoltDays = 0, maxAtOnce = 0, started = 0
        var lowest = 100.0
        for _ in 1...365 {
            let before = Set((engine.state.stability ?? [:]).filter { $0.value.revolt == true }.keys)
            engine.advanceDay(aiPolicy: .economy, diplomacy: true, warAI: true, distributedAI: true, ambitions: true)
            let now = Set((engine.state.stability ?? [:]).filter { $0.value.revolt == true }.keys)
            started += now.subtracting(before).count
            revoltDays += now.count
            maxAtOnce = max(maxAtOnce, now.count)
            lowest = min(lowest, engine.state.stability?.values.map(\.value).min() ?? 100)
        }
        let provinces = engine.theater.territories.count
        let average = (engine.state.stability ?? [:]).values.reduce(0) { $0 + $1.value } / Double(max(1, provinces))
        let gendarmes = (engine.state.stability ?? [:]).values.filter { $0.gendarmerieUntil != nil }.count
        print("STABILITY provinces=\(provinces) average=\(Int(average)) lowest=\(Int(lowest)) revolts=\(started) revoltDays=\(revoltDays) maxAtOnce=\(maxAtOnce) gendarmesNow=\(gendarmes)")
        #expect(average >= 50)
        #expect(maxAtOnce <= max(3, provinces / 20))
    }
    /// OTTOMAN_PREVIEW=<klasör>: isyandaki fethedilmiş vilayetin paneli (stability-revolt.png).
    @Test func zzRevoltPanelPreview() throws {
        guard let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] else { return }
        AtlasFonts.ensure()
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        engine.switchPlayer(to: "ottoman")
        let province = try #require(engine.held(by: "serbia").first?.id)
        engine.state.owners[province] = "ottoman"
        for city in engine.theater.cities(in: province) {
            if engine.state.cityOwners == nil { engine.state.cityOwners = [:] }
            engine.state.cityOwners?[city.id] = "ottoman"
        }
        engine.state.wars.insert(CountryPair("ottoman", "russia"))
        engine.state.armies = engine.state.armies.filter { $0.value.province != province }
        engine.state.stability = [province: .init(value: 14, owner: "ottoman", lowDays: 9, revolt: true)]
        engine.state.treasuries["ottoman"]?.gold = 900
        let controller = MilitaryController(restored: [.historical: engine.state], confirmedEras: [.historical])
        controller.activate(.historical) { engine.theater }
        controller.open(province: province, construction: true)
        let size = CGSize(width: 380, height: 620)
        let host = NSHostingView(rootView: ScrollView {
            ConstructionSection(military: controller, engine: try! #require(controller.engine), clock: StrategyClock(scenario: .historical),
                                focus: { _ in }, focusCity: { _ in }, openInvestment: { _, _ in }).padding(12)
        }.frame(width: size.width, height: size.height).background(Color(nsColor: Parchment.light)).environment(\.colorScheme, .light))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        host.frame = CGRect(origin: .zero, size: size)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try #require(rep.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("stability-revolt.png"))
    }
}
#endif
