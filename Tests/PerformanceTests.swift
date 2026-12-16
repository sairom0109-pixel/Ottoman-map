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
        let duration = Double(ProcessInfo.processInfo.environment["OTTOMAN_PERF_SECONDS"] ?? "") ?? 90
        // OTTOMAN_PERF_ZOOMWAR: savaş ve emirler sürerken kamera cephede durmadan yakınlaşıp uzaklaşır
        // (2500 km → 40 km → 2500 km, ~8 sn'lik turlar; kabartma eşiğinden geçer). Oyuncunun gerçek durumu.
        var zoomTask: Task<Void, Never>?
        if ProcessInfo.processInfo.environment["OTTOMAN_PERF_ZOOMWAR"] != nil {
            let front = MapProjection.point(longitude: 26, latitude: 43)
            let kmPerUnit = MapProjection.kilometersPerUnit(at: front) * MapProjection.scaleBarWidth
            let far = 2500 / kmPerUnit, near = 40 / kmPerUnit
            zoomTask = Task { @MainActor in
                var cycle = 0
                while !Task.isCancelled {
                    // Her turda cephenin biraz farklı bir yerine yaklaşır (yeni karolar yüklensin).
                    let target = CGPoint(x: front.x + CGFloat(cycle % 5 - 2) * 6, y: front.y + CGFloat(cycle % 3 - 1) * 4)
                    for direction in [true, false] {
                        for step in 0...240 where !Task.isCancelled {
                            let t = CGFloat(step) / 240
                            let f = direction ? t : 1 - t
                            scene.baselineCamera(center: target, scale: far * pow(near / far, f))
                            try? await Task.sleep(nanoseconds: 16_000_000)
                        }
                    }
                    cycle += 1
                }
            }
        }
        defer { zoomTask?.cancel() }
        while Date().timeIntervalSince(started) < duration {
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
        zoomTask?.cancel()
        let frames = zip(frameClock.times.dropFirst(), frameClock.times).map { $0 - $1 }.dropFirst(30)
        let sorted = frames.sorted()
        func ms(_ v: Double) -> String { String(format: "%.1f ms", v * 1000) }
        print("PERF gün", clock.turn - 1, "kare", frames.count, "fps", String(format: "%.1f", Double(frames.count) / duration))
        print("PERF kare aralığı ortalama", ms(frames.reduce(0, +) / Double(max(1, frames.count))),
              "p95", ms(sorted[sorted.count * 95 / 100]), "p99", ms(sorted[sorted.count * 99 / 100]),
              "en kötü", ms(sorted.last ?? 0), "33ms üstü", frames.filter { $0 > 0.034 }.count,
              "100ms üstü", frames.filter { $0 > 0.1 }.count)
        print("PERF arayüz değişikliği", changes)
        print("PERF bellek MB", footprints.map { String(Int($0)) }.joined(separator: " "))
        if let folder = ProcessInfo.processInfo.environment["OTTOMAN_PERF_SHOT"] {
            // Ülke adlarının görünüşünü denetlemek için: dünya ve Avrupa yakın plan.
            for (name, center, scale) in [("dunya", CGPoint.zero, CGFloat(1)), ("avrupa", MapProjection.point(longitude: 25, latitude: 47), CGFloat(0.28)),
                                          ("asya", MapProjection.point(longitude: 95, latitude: 45), CGFloat(0.35)),
                                          ("cephe", MapProjection.point(longitude: 24, latitude: 43),
                                           180 / (MapProjection.kilometersPerUnit(at: MapProjection.point(longitude: 24, latitude: 43)) * MapProjection.scaleBarWidth))] {
                if name == "cephe" {
                    military.chooseArmy(armies[0])
                    _ = military.send(toCity: targets[targets.count / 2], dayProgress: clock.dayProgress)
                }
                scene.baselineCamera(center: center, scale: scale)
                for _ in 0..<40 { try await Task.sleep(nanoseconds: 50_000_000) }
                if let image = view.texture(from: scene)?.cgImage() {
                    let rep = NSBitmapImageRep(cgImage: image)
                    try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
                }
            }
        }
        // Doku sayımı: sahnedeki her görüntünün piksel boyutu, düğüm adına göre.
        var census: [String: (count: Int, bytes: Double)] = [:]
        var seen = Set<ObjectIdentifier>()
        func walk(_ node: SKNode, _ path: String) {
            let name = node.name ?? String(describing: type(of: node))
            if let sprite = node as? SKSpriteNode, let texture = sprite.texture, seen.insert(ObjectIdentifier(texture)).inserted {
                let size = texture.size()
                let key = path + "/" + name
                census[key, default: (0, 0)].count += 1
                census[key, default: (0, 0)].bytes += Double(size.width * size.height * 4)
            }
            for child in node.children { walk(child, name) }
        }
        walk(scene, "")
        for (key, value) in census.sorted(by: { $0.value.bytes > $1.value.bytes }).prefix(25) {
            print("DOKU", key, value.count, String(format: "%.1f MB", value.bytes / 1_048_576))
        }
        print("DOKU toplam", census.values.reduce(0) { $0 + $1.count }, String(format: "%.1f MB", census.values.reduce(0) { $0 + $1.bytes } / 1_048_576))
        print("PERF emir ortalama", ms(orders.reduce(0, +) / Double(orders.count)), "en kötü", ms(orders.max() ?? 0))
        window.orderOut(nil)
    }

    /// Oyuncunun anlattığı iki durum: (1) fetih, savaş ilanı ve barış anında harita yeniden boyanırken gösteri açılır;
    /// (2) Avrupa'daki cepheden Afrika'dakine harita kaydırılır. İkisi de savaş ve emirler sürerken.
    @Test func momentsAndLongPansStaySmooth() async throws {
        guard ProcessInfo.processInfo.environment["OTTOMAN_PERF_MOMENTS"] != nil else { return }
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
        let clock = StrategyClock(snapshot: nil, scenario: .historical,
                                  secondsPerDay: Double(ProcessInfo.processInfo.environment["OTTOMAN_PERF_DAYSECONDS"] ?? "") ?? 2)
        scene.clock = clock
        clock.resolveDay = { [weak scene] canCommit, finish in
            guard let scene else { finish(false); return }
            scene.military.advanceDay(while: canCommit, completion: finish)
        }
        view.addStrategyHUD(for: scene, clock: clock, saveGame: {}, exportGame: {}, showMainMenu: {},
                            continueAfterCampaign: {}, restartCampaign: {}, onCountryConfirmed: {})
        NSApplication.shared.setActivationPolicy(.accessory)
        window.orderFrontRegardless()
        let frameClock = FrameClock()
        view.delegate = frameClock
        view.presentScene(scene)
        scene.prepareMap()
        let military = scene.military
        military.baselineReplaceEngine { engine in
            engine.switchPlayer(to: "ottoman")
            _ = engine.setWar(with: "russia", declared: true)
            _ = engine.setWar(with: "serbia", declared: true)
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
        _ = military.confirmCountry()
        let engine = try #require(military.engine)
        let armies = engine.state.armies.values.filter { $0.owner == "ottoman" }.map(\.id).sorted()
        let targets = engine.theater.territories.values.filter { ["russia", "serbia"].contains(engine.state.owners[$0.id] ?? "") }
            .flatMap { engine.theater.cities(in: $0.id) }.map(\.id).sorted()
        // Fethedilecek vilayetler: Ruslar ve Sırplar elindekiler, sonra öteki komşular.
        let near = ["russia", "serbia", "greece", "persia", "italy", "france", "austria", "britain", "romania", "montenegro"]
        let prey = engine.theater.territories.values.filter { near.contains(engine.state.owners[$0.id] ?? "") }
            .map(\.id).sorted()
        let foes = ["greece", "persia", "italy", "austria", "britain", "france"].filter { engine.state.treasuries[$0] != nil }
        print("MOMENT ordular", armies.count, "av", prey.count, "düşman", foes)
        clock.playing = true
        for _ in 0..<40 { try await Task.sleep(nanoseconds: 50_000_000) }

        let europe = MapProjection.point(longitude: 24, latitude: 43)
        let africa = MapProjection.point(longitude: 14, latitude: 31)
        let kmPerUnit = MapProjection.kilometersPerUnit(at: europe) * MapProjection.scaleBarWidth
        let duration = Double(ProcessInfo.processInfo.environment["OTTOMAN_PERF_SECONDS"] ?? "") ?? 60
        // Kaydırma: 250 km ve 80 km ölçekte Avrupa ↔ Afrika, ~2 sn'lik geçişler, aralarda kısa duruş.
        // OTTOMAN_PERF_PANKM="600,1500" ölçekleri, OTTOMAN_PERF_PANSTEPS geçiş kare sayısı (az = hızlı savurma).
        let panScales = (ProcessInfo.processInfo.environment["OTTOMAN_PERF_PANKM"] ?? "250,250,80,80")
            .split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }
        let panSteps = Int(ProcessInfo.processInfo.environment["OTTOMAN_PERF_PANSTEPS"] ?? "") ?? 120
        // OTTOMAN_PERF_TRAVEL: oyuncunun anlattığı gibi uzak yerler arası yolculuk: 80 km'den uzaklaşırken
        // kayar, varınca yine 80 km'ye yaklaşır (Norveç → Güney Afrika → Hindistan → Brezilya → Japonya → Balkanlar).
        let travel = ProcessInfo.processInfo.environment["OTTOMAN_PERF_TRAVEL"] != nil
        let stops = [(10.0, 62.0), (25.0, -29.0), (78.0, 22.0), (-50.0, -10.0), (138.0, 36.0), (24.0, 43.0)]
            .map { MapProjection.point(longitude: $0.0, latitude: $0.1) }
        let travelSeconds = Double(ProcessInfo.processInfo.environment["OTTOMAN_PERF_TRAVELSECONDS"] ?? "") ?? 2.5
        let panTask = Task { @MainActor in
            var leg = 0
            while travel, !Task.isCancelled {
                let from = stops[leg % stops.count], to = stops[(leg + 1) % stops.count]
                let steps = Int(travelSeconds * 60)
                for step in 0...steps where !Task.isCancelled {
                    let t = CGFloat(step) / CGFloat(steps)
                    let e = t * t * (3 - 2 * t)
                    let center = CGPoint(x: from.x + (to.x - from.x) * e, y: from.y + (to.y - from.y) * e)
                    let km = 80 * pow(3000 / 80, sin(.pi * t))
                    let unit = MapProjection.kilometersPerUnit(at: center) * MapProjection.scaleBarWidth
                    scene.baselineCamera(center: center, scale: km / unit)
                    try? await Task.sleep(nanoseconds: 16_000_000)
                }
                let arrived = CACurrentMediaTime()
                while !Task.isCancelled, CACurrentMediaTime() - arrived < 3 {
                    let tiles = scene.baselineSurface.baselineTileState
                    if tiles.ready == tiles.wanted, tiles.mounted == tiles.wanted { break }
                    try? await Task.sleep(nanoseconds: 10_000_000)
                }
                print("MOMENT varışta netleşme", String(format: "%.2f sn", CACurrentMediaTime() - arrived))
                try? await Task.sleep(nanoseconds: 500_000_000)
                leg += 1
            }
            while !Task.isCancelled {
                let km = panScales[leg % panScales.count]
                let (from, to) = leg % 2 == 0 ? (europe, africa) : (africa, europe)
                for step in 0...panSteps where !Task.isCancelled {
                    let t = CGFloat(step) / CGFloat(panSteps)
                    let e = t * t * (3 - 2 * t)
                    scene.baselineCamera(center: CGPoint(x: from.x + (to.x - from.x) * e, y: from.y + (to.y - from.y) * e),
                                         scale: km / kmPerUnit)
                    try? await Task.sleep(nanoseconds: 16_000_000)
                }
                try? await Task.sleep(nanoseconds: 700_000_000)
                leg += 1
            }
        }
        defer { panTask.cancel() }
        // Her ~16 ms'de görünür şekil düğümlerinin yolu/kalınlığı değişti mi? (SpriteKit değişen şekli yeniden üçgenler.)
        var shapeChanges: [String: Int] = [:]
        var tileChecks = 0, tileMissing = 0, missingStreak = 0, longestMissing = 0
        var shapeState: [ObjectIdentifier: (UnsafeRawPointer?, CGFloat, CGFloat, CGFloat)] = [:]
        let census = ProcessInfo.processInfo.environment["OTTOMAN_PERF_SHAPES"] != nil
        let shapeTask = Task { @MainActor in
            while !Task.isCancelled {
                func visit(_ node: SKNode, _ layer: String) {
                    guard census else { return }
                    guard !node.isHidden, node.alpha > 0 else { return }
                    if let shape = node as? SKShapeNode {
                        let key = ObjectIdentifier(shape)
                        let now = (shape.path.map { UnsafeRawPointer(Unmanaged.passUnretained($0).toOpaque()) }, shape.lineWidth, shape.glowWidth, shape.xScale)
                        if let before = shapeState[key], before.0 != now.0 || before.1 != now.1 || before.2 != now.2 {
                            shapeChanges[layer + "/" + (shape.name ?? "?"), default: 0] += 1
                        } else if shapeState[key] == nil {
                            shapeChanges[layer + "/" + (shape.name ?? "?") + " (yeni)", default: 0] += 1
                        }
                        shapeState[key] = now
                    }
                    for child in node.children { visit(child, layer) }
                }
                for child in scene.children { visit(child, child.name ?? String(describing: type(of: child))) }
                let tiles = scene.baselineSurface.baselineTileState
                tileChecks += 1
                if tiles.ready < tiles.wanted { tileMissing += 1; missingStreak += 1; longestMissing = max(longestMissing, missingStreak) }
                else { missingStreak = 0 }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
        }
        defer { shapeTask.cancel() }
        frameClock.times.removeAll()
        let started = Date()
        var events: [(String, CFTimeInterval, Double)] = []
        var orderIndex = 0, eventIndex = 0, preyIndex = 0
        var nextEvent = started.addingTimeInterval(1.5)
        var footprints: [Double] = []
        while Date().timeIntervalSince(started) < duration {
            military.chooseArmy(armies[orderIndex % armies.count])
            _ = military.send(toCity: targets[orderIndex % targets.count], dayProgress: clock.dayProgress)
            if orderIndex % 10 == 0 {
                military.selectAllArmies(Array(armies.prefix(12)))
                _ = military.send(toCity: targets[(orderIndex * 7) % targets.count], dayProgress: clock.dayProgress)
                footprints.append(Self.footprintMB())
            }
            orderIndex += 1
            if Date() >= nextEvent, ProcessInfo.processInfo.environment["OTTOMAN_PERF_NOEVENTS"] == nil {
                nextEvent = Date().addingTimeInterval(4)
                let kind = ["fetih", "savaş", "fetih", "barış"][eventIndex % 4]
                let foe = foes[(eventIndex / 4) % max(1, foes.count)]
                let taken = Array(prey[min(preyIndex, prey.count - 1)..<min(preyIndex + 3, prey.count)])
                preyIndex += 3
                let t0 = CACurrentMediaTime()
                military.baselineFinishDay { engine in
                    switch kind {
                    case "savaş": engine.state.wars.insert(MilitaryWar("ottoman", foe))
                    case "barış":
                        engine.state.wars.remove(MilitaryWar("ottoman", foe))
                        fallthrough
                    default:
                        for province in taken {
                            engine.state.owners[province] = "ottoman"
                            for city in engine.theater.cities(in: province) { engine.state.cityOwners?[city.id] = nil }
                        }
                    }
                }
                events.append((kind, t0, CACurrentMediaTime() - t0))
                eventIndex += 1
            }
            try await Task.sleep(nanoseconds: 330_000_000)
        }
        panTask.cancel()
        let times = frameClock.times
        let frames = zip(times.dropFirst(), times).map { $0 - $1 }
        let sorted = frames.sorted()
        func ms(_ v: Double) -> String { String(format: "%.1f ms", v * 1000) }
        print("MOMENT kare", frames.count, "fps", String(format: "%.1f", Double(frames.count) / duration),
              "ortalama", ms(frames.reduce(0, +) / Double(max(1, frames.count))), "p95", ms(sorted[sorted.count * 95 / 100]),
              "en kötü", ms(sorted.last ?? 0), "33ms üstü", frames.filter { $0 > 0.034 }.count,
              "100ms üstü", frames.filter { $0 > 0.1 }.count, "250ms üstü", frames.filter { $0 > 0.25 }.count)
        // Her olaydan sonraki 4 sn: en uzun kare ve 100 ms üstü sayısı.
        for (kind, at, cost) in events {
            let window = zip(times.dropFirst(), times).filter { $0.1 >= at - 0.05 && $0.1 < at + 4 }.map { $0.0 - $0.1 }
            print("MOMENT olay", kind, "çağrı", ms(cost), "en uzun kare", ms(window.max() ?? 0),
                  "100ms üstü", window.filter { $0 > 0.1 }.count, "33ms üstü", window.filter { $0 > 0.034 }.count)
        }
        print("MOMENT gün", clock.turn, "harita boyama", scene.baselinePoliticalApplies)
        print("MOMENT bellek MB", footprints.map { String(Int($0)) }.joined(separator: " "))
        shapeTask.cancel()
        print("MOMENT karo eksik", tileMissing, "/", tileChecks, "en uzun eksik süre", String(format: "%.1f sn", Double(longestMissing) * 0.016))
        for (name, count) in shapeChanges.sorted(by: { $0.value > $1.value }).prefix(20) { print("DEĞİŞEN ŞEKİL", name, count) }
        // Şekil düğümü sayımı: üst katmana göre görünür/gizli.
        var shapes: [String: (visible: Int, hidden: Int, points: Int)] = [:]
        func count(_ node: SKNode, _ layer: String, _ hidden: Bool) {
            let hiddenHere = hidden || node.isHidden || node.alpha == 0
            if let shape = node as? SKShapeNode {
                var points = 0
                shape.path?.applyWithBlock { _ in points += 1 }
                if hiddenHere { shapes[layer, default: (0, 0, 0)].hidden += 1 } else {
                    shapes[layer, default: (0, 0, 0)].visible += 1
                    shapes[layer, default: (0, 0, 0)].points += points
                }
            }
            for child in node.children { count(child, layer.isEmpty ? (node.name ?? String(describing: type(of: node))) : layer, hiddenHere) }
        }
        for child in scene.children { count(child, child.name ?? String(describing: type(of: child)), false) }
        for (layer, value) in shapes.sorted(by: { $0.value.points > $1.value.points }) {
            print("ŞEKİL", layer, "görünür", value.visible, "gizli", value.hidden, "nokta", value.points)
        }
        window.orderOut(nil)
    }

    /// Yakınlaştırma: dünya görünümünden ~40 km ölçeğe ve geri (100 km'de kabartmaya geçiş dahil).
    @Test func zoomIntoReliefStaysSmooth() async throws {
        guard ProcessInfo.processInfo.environment["OTTOMAN_PERF_ZOOM"] != nil else { return }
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
        let frameClock = FrameClock()
        view.delegate = frameClock
        view.presentScene(scene)
        scene.prepareMap()
        for _ in 0..<60 { try await Task.sleep(nanoseconds: 50_000_000) }
        let center = MapProjection.point(longitude: 32, latitude: 39)
        let kmPerUnit = MapProjection.kilometersPerUnit(at: center) * MapProjection.scaleBarWidth
        // Ölçek çubuğu mesafesi = kmPerUnit * scale; 2500 km'den 40 km'ye, 3 kez git-gel.
        let far = 2500 / kmPerUnit, near = 40 / kmPerUnit
        frameClock.times.removeAll()
        var footprints: [Double] = []
        for _ in 0..<3 {
            for direction in [true, false] {
                let steps = 240
                for step in 0...steps {
                    let t = CGFloat(step) / CGFloat(steps)
                    let f = direction ? t : 1 - t
                    scene.baselineCamera(center: center, scale: far * pow(near / far, f))
                    try await Task.sleep(nanoseconds: 16_000_000)
                }
                footprints.append(Self.footprintMB())
            }
        }
        let frames = zip(frameClock.times.dropFirst(), frameClock.times).map { $0 - $1 }
        if let folder = ProcessInfo.processInfo.environment["OTTOMAN_PERF_SHOT"] {
            let shots: [(String, CGFloat, String?)] = [("kabartma-60km", 60, nil), ("kabartma-130km", 130, nil), ("kabartma-250km", 250, nil),
                                                       ("kabartmasiz-130km", 130, "map.surface.relief"),
                                                       ("sinirsiz-130km", 130, "map.historicalBoundaries")]
            for (name, km, hide) in shots {
                scene.baselineCamera(center: center, scale: km / kmPerUnit)
                for _ in 0..<60 { try await Task.sleep(nanoseconds: 50_000_000) }
                let hidden = hide.flatMap { scene.childNode(withName: "//" + $0) }
                hidden?.isHidden = true
                if hide != nil { print("ZOOM gizlenen", name, hidden != nil) }
                for kind in ["map.cityBoundary", "map.cityHalo", "map.provinceBoundary"] {
                    var widths: [CGFloat] = []
                    var chain: [CGFloat] = []
                    scene.enumerateChildNodes(withName: "//" + kind) { node, _ in
                        guard let shape = node as? SKShapeNode else { return }
                        var up: SKNode? = shape
                        while let c = up { if c.isHidden || c.alpha == 0 { return }; up = c.parent }
                        widths.append(shape.lineWidth)
                        if chain.isEmpty { var n: SKNode? = shape; while let c = n { chain.append(c.xScale); n = c.parent } }
                    }
                    print("ZOOM çizgi", name, kind, widths.count, widths.min() ?? 0, widths.max() ?? 0, chain, scene.camera?.xScale ?? 0, view.bounds.width)
                }
                defer { hidden?.isHidden = false }
                if let number = view.window?.windowNumber {
                    let capture = Process()
                    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    capture.arguments = ["-x", "-o", "-l", "\(number)", URL(fileURLWithPath: folder).appendingPathComponent("\(name)-ekran.png").path]
                    try? capture.run()
                    capture.waitUntilExit()
                }
                if let image = view.texture(from: scene)?.cgImage() {
                    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
                }
            }
        }
        let sorted = frames.sorted()
        func ms(_ v: Double) -> String { String(format: "%.1f ms", v * 1000) }
        print("ZOOM kare", frames.count, "ortalama", ms(frames.reduce(0, +) / Double(max(1, frames.count))),
              "p95", ms(sorted[sorted.count * 95 / 100]), "en kötü", ms(sorted.last ?? 0),
              "50ms üstü", frames.filter { $0 > 0.05 }.count, "100ms üstü", frames.filter { $0 > 0.1 }.count)
        print("ZOOM bellek MB", footprints.map { String(Int($0)) }.joined(separator: " "))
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

/// Karo çizim süresi (OTTOMAN_PERF_TILES=1): Avrupa ve Afrika'da 250 ve 80 km ölçekteki karolar,
/// planın parçaları tek tek çıkarılarak (dolgu / kenar gölgesi / nehir-kıyı / çizgi).
@MainActor
struct TileCostTests {
    @Test func tileRenderCost() throws {
        guard ProcessInfo.processInfo.environment["OTTOMAN_PERF_TILES"] != nil else { return }
        let scene = MapScene(size: CGSize(width: 1440, height: 900))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let plan = scene.renderPlan(at: -1)
        let europe = MapProjection.point(longitude: 24, latitude: 43)
        let africa = MapProjection.point(longitude: 14, latitude: 31)
        let kmPerUnit = MapProjection.kilometersPerUnit(at: europe) * MapProjection.scaleBarWidth
        for km in [250.0, 80.0] {
            let scale = CGFloat(km) / kmPerUnit
            let bucket = Int((2 * log2(2 / scale)).rounded())
            let sampling = pow(2, CGFloat(bucket) / 2)
            let edge = 512 / sampling
            var keys: [CGRect] = []
            for center in [europe, africa] {
                for dy in -1...1 { for dx in -2...2 {
                    let x = floor(center.x / edge) + CGFloat(dx), y = floor(center.y / edge) + CGFloat(dy)
                    keys.append(CGRect(x: x * edge, y: y * edge, width: edge, height: edge))
                } }
            }
            let closeness: CGFloat = km < 160 ? 1 : 0
            func time(_ name: String, _ variant: MapRasterSurface.Plan) {
                let t0 = CACurrentMediaTime()
                for bounds in keys { _ = MapRasterSurface.render(variant, bounds: bounds, sampling: sampling, closeness: closeness) }
                print("KARO", Int(km), "km", name, String(format: "%.1f ms/karo", (CACurrentMediaTime() - t0) * 1000 / Double(keys.count)))
            }
            time("tam", plan)
            if ProcessInfo.processInfo.environment["OTTOMAN_PERF_TILES_LOOP"] != nil { for _ in 0..<30 { time("döngü", plan) } }
            var noFills = plan; noFills = MapRasterSurface.Plan(fills: [], borders: plan.borders, stroke: plan.stroke, strokeWidth: plan.strokeWidth, inland: plan.inland)
            noFills.shallows = plan.shallows; noFills.minorCoast = plan.minorCoast; noFills.scenery = plan.scenery; noFills.rivers = plan.rivers
            time("dolgusuz", noFills)
            var fillsOnly = MapRasterSurface.Plan(fills: plan.fills, borders: [], stroke: plan.stroke, strokeWidth: plan.strokeWidth)
            fillsOnly.relief = false
            time("yalnız dolgu", fillsOnly)
            var noShallows = plan; noShallows.shallows = []; noShallows.rivers = []
            time("kıyı/nehir yok", noShallows)
            print("KARO", Int(km), "km dolgu sayısı", plan.fills.count, "en büyük", plan.fills.map { f in var n = 0; f.path.applyWithBlock { _ in n += 1 }; return n }.max() ?? 0)
        }
    }
}
