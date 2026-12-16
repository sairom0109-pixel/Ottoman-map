#if DEBUG
import AppKit
import SwiftUI
import Testing
@testable import OttomanMap

/// Serbest oyunun tarihi: devlet meseleleri, millî hedefler, ferman etkileri, prestij ve dönem sonu.
@MainActor
struct ChronicleTests {
    private func realEngine(_ era: MapScenario = .historical, player: String? = "ottoman") throws -> MilitaryEngine {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: era, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        if let player { engine.switchPlayer(to: player) }
        return engine
    }

    private func smallWorld() -> MilitaryTheater {
        let home = MilitaryTerritory(id: 1, name: "Sırbistan", owner: "serbia", ownerName: "Sırbistan Prensliği",
            center: .zero, population: 100, income: 8, terrain: .plains, fort: 1, isCapital: true)
        let other = MilitaryTerritory(id: 2, name: "Rumeli", owner: "ottoman", ownerName: "Osmanlı İmparatorluğu",
            center: .zero, population: 100, income: 10, terrain: .plains, fort: 1, isCapital: true)
        return .init(era: .historical, territories: [1: home, 2: other], links: [1: [2], 2: [1]],
                     provinceIDsByKey: ["sirbistan": 1, "osmanli-rumeli": 2])
    }

    // MARK: - İçerik

    @Test func catalogsLoadCompletely() {
        let events = ChronicleCatalog.events
        let goals = ChronicleCatalog.goals
        #expect(events.filter { $0.era == .historical }.count >= 55)
        #expect(events.filter { $0.era == .modern }.count >= 10)
        #expect(Set(events.map(\.id)).count == events.count)
        #expect(Set(goals.map(\.id)).count == goals.count)
        #expect(goals.count >= 60)
        for event in events {
            #expect(event.choices.count >= 2, "\(event.id)")
            #expect(Set(event.choices.map(\.id)).count == event.choices.count, "\(event.id)")
            #expect((0.5...100).contains(event.chance), "\(event.id)")
            #expect(NSImage(systemSymbolName: event.icon, accessibilityDescription: nil) != nil, "\(event.id): \(event.icon)")
            // Her seçenek bir şey anlatır; boş etkili seçenek yalnız "vazgeçme" yoludur ve en çok bir tane olur.
            #expect(event.choices.filter { $0.effects == ChronicleEffects() }.count <= 1, "\(event.id)")
            for text in [event.title, event.body] + event.choices.flatMap({ [$0.title, $0.result] }) {
                let tokens = text.split(separator: "{").dropFirst().compactMap { part in
                    part.firstIndex(of: "}").map { "{" + part[..<$0] + "}" }
                }
                for token in tokens {
                    #expect(["{vilayet}", "{vilayet:de}", "{vilayet:e}", "{vilayet:i}", "{vilayet:in}",
                             "{ülke}", "{ülke:den}", "{ülke:e}"].contains(token), "\(event.id): \(token)")
                    if token.hasPrefix("{vilayet") { #expect(event.province != nil, "\(event.id)") }
                    if token.hasPrefix("{ülke") { #expect(event.partner != nil, "\(event.id)") }
                }
            }
        }
        for goal in goals {
            #expect(NSImage(systemSymbolName: goal.icon, accessibilityDescription: nil) != nil, "\(goal.id): \(goal.icon)")
            #expect(goal.prestige > 0, "\(goal.id)")
            for required in goal.requires ?? [] {
                #expect(ChronicleCatalog.goalsByID[required]?.owner == goal.owner, "\(goal.id) → \(required)")
            }
        }
    }

    /// Olay ve hedeflerin andığı her şehir, vilayet, devlet ve ıslahat haritada gerçekten var.
    @Test func everyReferenceExistsOnTheMap() throws {
        let engine = try realEngine(player: nil)
        let owners = Set(engine.theater.territories.values.map(\.owner))
        let reforms = Set(Reform.historical.map(\.id))
        func check(_ condition: ChronicleCondition?, _ label: String) {
            guard let condition else { return }
            for owner in (condition.owners ?? []) + (condition.atWarWith ?? []) + (condition.relations ?? []).map(\.owner) {
                #expect(owners.contains(owner), "\(label): \(owner)")
            }
            for city in (condition.cities ?? []) + (condition.notCities ?? []) + (condition.lostCities ?? []) {
                #expect(engine.theater.province(forCity: city) != nil, "\(label): \(city)")
            }
            for key in condition.provinces ?? [] {
                #expect(engine.theater.provinceIDsByKey[key] != nil, "\(label): \(key)")
            }
            for id in (condition.reforms ?? []) + (condition.notReforms ?? []) { #expect(reforms.contains(id), "\(label): \(id)") }
            for key in (condition.branchReforms ?? [:]).keys { #expect(Reform.Branch(rawValue: key) != nil, "\(label): \(key)") }
            for key in (condition.buildings ?? [:]).keys { #expect(key == "any" || EconomicBuilding(rawValue: key) != nil, "\(label): \(key)") }
        }
        func check(_ effects: ChronicleEffects, _ label: String) {
            for owner in (effects.relations ?? [:]).keys { #expect(owners.contains(owner), "\(label): \(owner)") }
        }
        for event in ChronicleCatalog.events where event.era == .historical {
            check(event.when, event.id)
            event.choices.forEach { check($0.effects, event.id) }
            if let partner = event.partner, !["enemy", "neighbor", "rival", "friend"].contains(partner) {
                if partner.hasPrefix("holder:") {
                    #expect(engine.theater.province(forCity: String(partner.dropFirst(7))) != nil, "\(event.id)")
                } else {
                    #expect(owners.contains(partner), "\(event.id): \(partner)")
                }
            }
            if let rule = event.province, rule.hasPrefix("key:") {
                #expect(engine.theater.provinceIDsByKey[String(rule.dropFirst(4))] != nil, "\(event.id)")
            }
        }
        for goal in ChronicleCatalog.goals where goal.era == .historical {
            check(goal.when, goal.id)
            check(goal.reward, goal.id)
            if let owner = goal.owner { #expect(owners.contains(owner), "\(goal.id): \(owner)") }
        }
        // Büyük güçlerin kendi zinciri var; diğerleri genel zinciri alır.
        for power in ["ottoman", "russia", "britain", "germany", "france", "austria-hungary", "italy", "japan"] {
            #expect(engine.goalChain(for: power).allSatisfy { $0.owner == power }, "\(power)")
            #expect(engine.goalChain(for: power).count >= 6, "\(power)")
        }
        #expect(engine.goalChain(for: "swiss").allSatisfy { $0.owner == nil })
    }

    @Test func turkishSuffixesFollowVowelHarmony() {
        #expect(TurkishSuffix.apply("Anadolu", "de") == "Anadolu’da")
        #expect(TurkishSuffix.apply("Rumeli", "de") == "Rumeli’de")
        #expect(TurkishSuffix.apply("Kars", "e") == "Kars’a")
        #expect(TurkishSuffix.apply("İzmit", "de") == "İzmit’te")
        #expect(TurkishSuffix.apply("Paris", "in") == "Paris’in")
        #expect(TurkishSuffix.apply("Bağdat", "i") == "Bağdat’ı")
        #expect(TurkishSuffix.apply("Rusya", "den") == "Rusya’dan")
        #expect(TurkishSuffix.apply("Büyük Britanya", "den") == "Büyük Britanya’dan")
        #expect(TurkishSuffix.apply("Rusya İmparatorluğu", "den") == "Rusya İmparatorluğu’ndan")
        #expect(TurkishSuffix.apply("Bosna Vilayeti", "de") == "Bosna Vilayeti’nde")
        #expect(TurkishSuffix.apply("Sırbistan Prensliği", "in") == "Sırbistan Prensliği’nin")
        #expect(TurkishSuffix.apply("Sırbistan Prensliği", "e") == "Sırbistan Prensliği’ne")
        #expect(TurkishSuffix.apply("Amerika Birleşik Devletleri", "de") == "Amerika Birleşik Devletleri’nde")
    }

    // MARK: - Olaylar

    /// Bir yıl serbest oyun: meseleler ölçülü aralıklarla çıkar, her karar etkisini uygular.
    @Test func aYearOfFreePlayBringsMeasuredDecisions() throws {
        var engine = try realEngine()
        var seen: [String] = []
        var gaps: [Int] = []
        var lastDay = 0
        for _ in 1...365 {
            engine.advanceDay(aiPolicy: .economy, diplomacy: true, warAI: true, distributedAI: true, ambitions: true)
            guard let pending = engine.state.chronicle?.pending else { continue }
            let event = try #require(engine.chronicleEvent(pending.id))
            #expect(!engine.chronicleText(event.title, province: pending.province, partner: pending.partner).contains("{"))
            #expect(!engine.chronicleText(event.body, province: pending.province, partner: pending.partner).contains("{"))
            // Ödenebilen ilk seçenek seçilir.
            let revenue = engine.chronicleSnapshot("ottoman").revenue
            let choice = try #require(event.choices.first { engine.chronicleChoiceIssue($0, revenue: revenue) == nil })
            let goldBefore = engine.state.treasuries["ottoman"]!.gold
            let prestigeBefore = engine.state.chronicle!.prestige
            #expect(engine.resolveChronicle(choice: choice.id) != nil)
            #expect(engine.state.chronicle?.pending == nil)
            let expectedGold = Double(engine.chronicleGold(days: choice.effects.goldDays ?? 0, revenue: revenue))
            #expect(abs(engine.state.treasuries["ottoman"]!.gold - goldBefore - expectedGold) < 1e-6)
            #expect(engine.state.chronicle!.prestige - prestigeBefore == (choice.effects.prestige ?? 0))
            seen.append("\(pending.id)@\(pending.day)")
            if lastDay > 0 { gaps.append(pending.day - lastDay) }
            lastDay = pending.day
        }
        print("CHRONICLE year events=\(seen.count) \(seen) entries=\(engine.state.chronicle?.entries.count ?? 0)")
        #expect(seen.count >= 7 && seen.count <= 14)
        #expect(gaps.allSatisfy { $0 >= ChronicleRules.eventGap })
        #expect(Set(seen).count == seen.count)
        #expect(seen.contains { $0.hasPrefix("o-") }, "Osmanlı'ya özel en az bir mesele")
    }

    @Test func unaffordableChoiceIsRefused() throws {
        var engine = MilitaryEngine(theater: smallWorld())
        engine.switchPlayer(to: "serbia")
        engine.advanceDay(ambitions: true)
        engine.state.chronicle?.pending = .init(id: "deprem", day: engine.state.day, province: 1, partner: nil)
        engine.state.treasuries["serbia"]?.gold = 0
        let event = try #require(engine.chronicleEvent("deprem"))
        let revenue = engine.chronicleSnapshot("serbia").revenue
        #expect(engine.chronicleChoiceIssue(event.choices[0], revenue: revenue) != nil)
        #expect(engine.resolveChronicle(choice: "imar") == nil)
        #expect(engine.state.chronicle?.pending != nil)
        // Bedelsiz yol her zaman açıktır.
        let before = engine.stability(in: 1)
        #expect(engine.resolveChronicle(choice: "esraf") != nil)
        #expect(engine.stability(in: 1) == max(0, before - 14))
    }

    @Test func choicesMoveRelationsAndTimedModifiers() throws {
        var engine = MilitaryEngine(theater: smallWorld())
        engine.switchPlayer(to: "serbia")
        engine.advanceDay(ambitions: true)
        let before = engine.relation(between: "serbia", and: "ottoman")!.score
        engine.state.chronicle?.pending = .init(id: "dostluk-elcisi", day: engine.state.day, province: nil, partner: "ottoman")
        engine.state.treasuries["serbia"]?.gold = 5_000
        #expect(engine.resolveChronicle(choice: "agirla") != nil)
        #expect(engine.relation(between: "serbia", and: "ottoman")!.score == before + 20)
        #expect(engine.relationRecord(CountryPair("serbia", "ottoman")).lastChange?.reason == .decision)

        // Süreli etki: gelir +%8, 240 gün; ıslahat çarpanına eklenir, süresi dolunca kalkar.
        let baseIncome = engine.treasuryProjection().accounts["serbia"]!.centerShare
        engine.state.chronicle?.pending = .init(id: "tuccar-imtiyazi", day: engine.state.day, province: nil, partner: nil)
        #expect(engine.resolveChronicle(choice: "ver") != nil)
        #expect(engine.reformModifier(.income, for: "serbia") == 0.08)
        #expect(engine.reformModifier(.income, for: "ottoman") == 0)
        let boosted = engine.treasuryProjection().accounts["serbia"]!.centerShare
        #expect(abs(boosted - baseIncome * 1.08) < 1e-6)
        let until = try #require(engine.state.chronicle?.modifiers.first?.until)
        engine.state.day = until + 1
        engine.advanceChronicle()
        #expect(engine.state.chronicle?.modifiers.contains { $0.source == "tuccar-imtiyazi" } == false)
        #expect(engine.reformModifier(.income, for: "serbia") == 0)
    }

    // MARK: - Hedefler

    @Test func goalsCompleteInOrderAndPayOut() throws {
        var engine = MilitaryEngine(theater: smallWorld())
        engine.switchPlayer(to: "serbia")
        engine.advanceDay(ambitions: true)
        let chain = engine.goalChain(for: "serbia")
        #expect(chain.first?.id == "gen-duzen")
        // "Dolu Hazine" önce "Düzeni Sağla" ister: hazine dolu olsa da kilitli.
        engine.state.treasuries["serbia"]?.gold = 50_000
        let hazine = try #require(ChronicleCatalog.goalsByID["gen-hazine"])
        #expect(engine.goalStatus(hazine) == .locked(missing: ["gen-duzen"]))
        engine.state.reforms = ["serbia": ["telgraf", "vilayet-idaresi"]]
        engine.advanceChronicle()
        #expect(engine.state.chronicle?.goals["gen-islahat"] != nil)
        #expect(engine.state.chronicle?.goals["gen-hazine"] == nil)
        #expect(engine.state.chronicle?.prestige == 8)
        #expect(engine.state.chronicle?.entries.last?.goal == true)
        // 90. gün geçince düzen hedefi, ardından aynı gün hazine hedefi tamamlanır.
        engine.state.day = 95
        engine.advanceChronicle()
        #expect(engine.state.chronicle?.goals["gen-duzen"] != nil)
        #expect(engine.state.chronicle?.goals["gen-hazine"] != nil)
        #expect(engine.state.chronicle?.prestige == 8 + 6 + 8)
        // Ödül fermanı: asayiş +4 (365 gün) ve gelir +%4 (730 gün).
        #expect(engine.chronicleModifier(.stability, for: "serbia") == 4)
        #expect(engine.chronicleModifier(.income, for: "serbia") == 4)
    }

    @Test func goalRequirementsReadClearly() throws {
        let engine = try realEngine()
        let goal = try #require(ChronicleCatalog.goalsByID["osm-rumeli"])
        let items = engine.requirements(goal.when, snapshot: engine.chronicleSnapshot("ottoman"))
        #expect(items.map(\.text).contains("Edirne elinde"))
        #expect(items.filter(\.done).count == 4, "Dört şehir başta Osmanlı'da")
        #expect(items.contains { $0.text.contains("kalan") && !$0.done })
    }

    @Test func controllerAnnouncesGoalsWithATriumph() throws {
        var before = MilitaryEngine(theater: smallWorld())
        before.switchPlayer(to: "serbia")
        before.advanceDay(ambitions: true)
        var after = before
        after.state.reforms = ["serbia": ["telgraf", "vilayet-idaresi"]]
        after.advanceChronicle()
        let result = MilitaryController.goalMoments(between: before, and: after)
        #expect(result.moments.count == 1)
        #expect(result.moments.first?.kind == .triumph)
        #expect(result.moments.first?.headline == "İlk Islahatlar")
        #expect(result.notices.first?.title == "Millî hedef: İlk Islahatlar")
    }

    // MARK: - Dönem sonu ve kayıt

    @Test func eraEndsAndCanContinue() throws {
        var engine = MilitaryEngine(theater: smallWorld())
        engine.switchPlayer(to: "serbia")
        engine.advanceDay(ambitions: true)
        #expect(engine.state.chronicle?.endDay == ChronicleRules.historicalEndDay)
        engine.state.day = ChronicleRules.historicalEndDay
        engine.state.chronicle?.lastEventDay = engine.state.day
        engine.advanceChronicle()
        #expect(engine.state.chronicle?.outcome == .completed)
        engine.concludeChronicle()
        #expect(engine.state.chronicle?.concluded == true)
        let standings = engine.chronicleStandings()
        #expect(standings.map(\.owner).sorted() == ["ottoman", "serbia"])
        #expect(standings == standings.sorted { $0.total > $1.total || ($0.total == $1.total && $0.owner < $1.owner) })
    }

    @Test func losingEveryCityEndsTheState() throws {
        var engine = MilitaryEngine(theater: smallWorld())
        engine.switchPlayer(to: "serbia")
        engine.advanceDay(ambitions: true)
        engine.state.owners[1] = "ottoman"
        engine.advanceChronicle()
        #expect(engine.state.chronicle?.outcome == .fallen)
        #expect(MilitaryEngine.chronicleTitle(rank: nil, fallen: true) == "Tarihe Karışan Devlet")
    }

    @Test func chronicleSurvivesSaving() throws {
        var engine = MilitaryEngine(theater: smallWorld())
        engine.switchPlayer(to: "serbia")
        engine.advanceDay(ambitions: true)
        engine.state.chronicle?.pending = .init(id: "kitlik", day: 1, province: 1, partner: nil)
        engine.state.chronicle?.prestige = 17
        engine.state.chronicle?.modifiers = [.init(effect: "income", percent: 5, until: 300, source: "x")]
        let restored = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(engine.state))
        #expect(restored.chronicle == engine.state.chronicle)
        // Eski kayıt (tarihçesiz) açılır.
        var legacy = engine.state
        legacy.chronicle = nil
        #expect(try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(legacy)).chronicle == nil)
    }

    @Test func switchingCountryStartsANewChronicle() {
        var engine = MilitaryEngine(theater: smallWorld())
        engine.switchPlayer(to: "serbia")
        engine.advanceDay(ambitions: true)
        engine.state.chronicle?.prestige = 9
        engine.switchPlayer(to: "ottoman")
        #expect(engine.state.chronicle == nil)
        engine.advanceDay(ambitions: true)
        #expect(engine.state.chronicle?.owner == "ottoman")
        #expect(engine.state.chronicle?.prestige == 0)
    }

    @Test func campaignsKeepTheirOwnStory() {
        var engine = MilitaryEngine(theater: smallWorld())
        engine.switchPlayer(to: "serbia")
        for _ in 1...5 { engine.advanceDay() }
        #expect(engine.state.chronicle == nil)
    }

    /// Denetleyici: mesele açıkken zaman durur; karar sonucu gösterilir; "Devam" ile zaman yeniden akar.
    @Test func controllerStopsTimeForDecisions() throws {
        var engine = MilitaryEngine(theater: smallWorld())
        engine.switchPlayer(to: "serbia")
        engine.advanceDay(ambitions: true)
        engine.state.chronicle?.pending = .init(id: "hasat-bereketi", day: engine.state.day, province: nil, partner: nil)
        let controller = MilitaryController(restored: [.historical: engine.state], confirmedEras: [.historical],
                                            ambitionsEnabled: true)
        let theater = smallWorld()
        controller.activate(.historical) { theater }
        #expect(controller.chronicleScreen == .event(id: "hasat-bereketi", day: engine.state.day))
        #expect(controller.campaignBlocksTime)
        #expect(controller.chooseChronicleOption("ambar") != nil)
        #expect(controller.chronicleScreen == .result)
        #expect(controller.chronicleResult?.title == "Bereketli hasat")
        #expect(controller.campaignBlocksTime)
        controller.dismissChronicleResult()
        #expect(controller.chronicleScreen == nil)
        #expect(!controller.campaignBlocksTime)
    }

    /// Günlük tarih hesabı ucuz kalmalı: en ağır durum 2026 haritası.
    @Test func dailyChronicleStaysCheap() throws {
        for era in [MapScenario.historical, .modern] {
            var engine = try realEngine(era, player: nil)
            engine.switchPlayer(to: era == .historical ? "ottoman" : engine.state.player)
            engine.advanceChronicle()
            engine.state.chronicle?.lastEventDay = 0
            let rounds = 20
            let start = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<rounds {
                var copy = engine
                copy.state.day += 30
                copy.advanceChronicle()
            }
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6 / Double(rounds)
            let standingsStart = DispatchTime.now().uptimeNanoseconds
            _ = engine.chronicleStandings()
            let standingsMs = Double(DispatchTime.now().uptimeNanoseconds - standingsStart) / 1e6
            print("CHRONICLE cost \(era) day=\(String(format: "%.2f", ms)) ms standings=\(String(format: "%.2f", standingsMs)) ms")
            #expect(ms < 25, "\(era): \(ms) ms")
            #expect(standingsMs < 60)
        }
    }

    // MARK: - Görsel önizleme

    /// OTTOMAN_PREVIEW=<klasör>: mesele fermanı, hedef paneli ve dönem sonu ekranı.
    @Test func zzChroniclePreviews() throws {
        guard let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] else { return }
        AtlasFonts.ensure()
        var engine = try realEngine()
        engine.advanceDay(ambitions: true)
        engine.state.treasuries["ottoman"]?.gold = 900
        engine.state.reforms = ["ottoman": ["vilayet-idaresi", "telgraf"]]
        engine.state.chronicle?.goals["osm-kafkas"] = 365
        engine.state.chronicle?.prestige = 23
        engine.state.chronicle?.modifiers = [.init(effect: "income", percent: 5, until: 500, source: "x"),
                                             .init(effect: "defense", percent: 6, until: 540, source: "osm-kafkas")]
        engine.state.chronicle?.entries = [.init(day: 365, title: "Kafkas Kalesi", detail: "Savunma +%6 · 540 gün", goal: true),
                                           .init(day: 120, title: "Bereketli hasat", detail: "Köylünün yükünü hafiflet. Vergi hafifletildi.", goal: false)]
        let anatolia = try #require(engine.theater.provinceIDsByKey["anadolu"])
        engine.state.chronicle?.pending = .init(id: "kitlik", day: engine.state.day, province: anatolia, partner: nil)
        let clock = StrategyClock(scenario: .historical)

        func render<V: View>(_ view: V, _ name: String, _ size: CGSize) throws {
            let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height)
                .background(Color(nsColor: NSColor(srgbRed: 0.30, green: 0.36, blue: 0.40, alpha: 1)))
                .environment(\.colorScheme, .light))
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            host.frame = CGRect(origin: .zero, size: size)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
        }

        let controller = MilitaryController(restored: [.historical: engine.state], confirmedEras: [.historical],
                                            ambitionsEnabled: true)
        controller.activate(.historical) { engine.theater }
        try render(ChronicleEventCard(military: controller, clock: clock, eventID: "kitlik", day: engine.state.day),
                   "chronicle-event.png", CGSize(width: 600, height: 620))
        try render(NationalGoalsPanel(military: controller, close: {}), "chronicle-goals.png", CGSize(width: 600, height: 700))
        _ = controller.chooseChronicleOption("tahil")
        try render(ChronicleResultCard(military: controller, clock: clock), "chronicle-result.png", CGSize(width: 520, height: 260))

        var ending = engine
        ending.state.chronicle?.pending = nil
        ending.state.chronicle?.outcome = .completed
        ending.state.chronicle?.endDay = ending.state.day
        ending.state.chronicle?.goals["osm-rumeli"] = 365
        let endController = MilitaryController(restored: [.historical: ending.state], confirmedEras: [.historical],
                                               ambitionsEnabled: true)
        endController.activate(.historical) { engine.theater }
        try render(ChronicleEndingView(military: endController, clock: clock, mainMenu: {}),
                   "chronicle-ending.png", CGSize(width: 760, height: 760))
    }
}
#endif
