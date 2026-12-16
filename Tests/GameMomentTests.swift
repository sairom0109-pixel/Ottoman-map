import AppKit
import Foundation
import SpriteKit
import SwiftUI
import Testing
@testable import OttomanMap

@MainActor
struct GameMomentTests {
    private func fixture() -> MilitaryEngine {
        let land: [MilitaryTerritory] = (1...4).map { (id: Int) -> MilitaryTerritory in
            let owner = id == 1 ? "small" : id == 4 ? "east" : "large"
            return MilitaryTerritory(id: id, name: "Vilayet \(id)", owner: owner, ownerName: owner,
                                     center: .zero, population: 1_000_000,
                                     income: 10, terrain: .plains, fort: 1, isCapital: id != 3)
        }
        var engine = MilitaryEngine(theater: MilitaryTheater(era: .modern, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }),
                                                             links: [1: [2, 4], 2: [1, 3], 3: [2], 4: [1]]))
        engine.switchPlayer(to: "small")
        return engine
    }

    @Test func warConquestAndPeaceBecomeMoments() throws {
        let start = fixture()
        var declared = start
        _ = declared.setWar(with: "large", declared: true)
        let war = try #require(GameMoment.between(start, and: declared).first)
        #expect(war.kind == .war && war.playerInitiated && war.flagOwner == "large")
        #expect(war.headline.contains("üzerine sefer"))

        var attacked = start
        _ = attacked.setWar(with: "small", declared: true, as: "east")
        let defence = try #require(GameMoment.between(start, and: attacked).first)
        #expect(defence.kind == .war && !defence.playerInitiated && defence.headline.contains("savaş ilan etti"))

        var saved = declared.state
        saved.owners[3] = "small"
        saved.wars.removeAll()
        let after = MilitaryEngine(theater: declared.theater, saved: saved)
        let moments = GameMoment.between(declared, and: after)
        #expect(moments.map(\.kind) == [.conquest, .peace])
        #expect(moments.first?.headline == "Vilayet 3 fethedildi")
        #expect(moments.first?.detail.contains("2 vilayet") == true)
        #expect(moments.first?.provinces == [3])
        #expect(GameMoment.between(after, and: after).isEmpty)
    }

    @Test func soundsAreShortCleanAndAudible() {
        for kind in [GameMoment.Kind.war, .conquest, .peace] {
            let samples = GameSounds.samples(for: kind)
            let seconds = Double(samples.count) / GameSounds.sampleRate
            let peak = samples.reduce(0) { max($0, abs($1)) }
            #expect(seconds > 2 && seconds < 3.5)
            let finite = samples.allSatisfy { $0.isFinite }
            #expect(finite)
            #expect(peak > 0.3 && peak <= 1)
            #expect(abs(samples.last ?? 1) < 0.01)
        }
    }

    /// OTTOMAN_PREVIEW=<klasör> ile üç anın birkaç karesini PNG olarak çizer (gözle kontrol için).
    @Test func zzMomentPreview() throws {
        guard let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] else { return }
        AtlasFonts.ensure()
        let cover = Bundle.module.url(forResource: "menu_cover", withExtension: "jpg").flatMap(NSImage.init(contentsOf:))
        let moments = [
            GameMoment(kind: .war, kicker: "SAVAŞ İLANI", headline: "Rusya savaş ilan etti",
                       detail: "Sınırlar tehlikede. Orduları topla, cepheyi tut.", flagOwner: "russia", era: .historical),
            GameMoment(kind: .conquest, kicker: "FETİH", headline: "Belgrad fethedildi",
                       detail: "Sancağımız surlarda. Artık 38 şehir senin.", flagOwner: "ottoman", era: .historical, streak: 3),
            GameMoment(kind: .peace, kicker: "BARIŞ", headline: "Rusya ile barış imzalandı",
                       detail: "Ateşkes 214. günün sonuna kadar sürecek.", flagOwner: "russia", era: .historical),
            GameMoment(kind: .triumph, kicker: "MİLLÎ HEDEF", headline: "Rumeli'yi Koru",
                       detail: "Prestij +10 · Bütün vilayetlerde asayiş +5", flagOwner: "ottoman", era: .historical)
        ]
        for moment in moments {
            for t in [0.3, 0.9] {
                let view = ZStack {
                    if let cover { Image(nsImage: cover).resizable().aspectRatio(contentMode: .fill) }
                    GameMomentFrame(moment: moment, t: t, reduceMotion: false)
                }
                .frame(width: 1280, height: 720)
                .clipped()
                let renderer = ImageRenderer(content: view)
                renderer.scale = 1
                let image = try #require(renderer.cgImage)
                let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("moment-\(moment.kicker.prefix(3))-\(t).png"))
                // Oyunda oynatılan Core Animation sürümü (parçacıklar hariç), aynı an.
                let size = CGSize(width: 1280, height: 720)
                let layer = MomentLayers.build(moment, size: size, scale: 1, backing: 1, reduceMotion: false, still: t)
                let context = try #require(CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 0,
                                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                if let cover = cover?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    context.draw(cover, in: CGRect(origin: .zero, size: size))
                }
                layer.render(in: context)
                let still = try #require(context.makeImage())
                try #require(NSBitmapImageRep(cgImage: still).representation(using: .png, properties: [:]))
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("katman-\(moment.kicker.prefix(3))-\(t).png"))
            }
        }
    }
}

@MainActor
struct ArmyGroupOrderTests {
    @Test func selectAllSendsTogetherAndReleaseStopsOrders() throws {
        let land: [MilitaryTerritory] = (1...3).map { id in
            MilitaryTerritory(id: id, name: "Vilayet \(id)", owner: "large", ownerName: "large", center: CGPoint(x: id * 50, y: 0),
                              population: 1_000_000, income: 10, terrain: .plains, fort: 1, isCapital: id == 1)
        }
        let theater = MilitaryTheater(era: .modern, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }),
                                      links: [1: [2], 2: [1, 3], 3: [2]])
        var engine = MilitaryEngine(theater: theater)
        engine.switchPlayer(to: "large")
        var state = engine.state
        let template = try #require(engine.state.armies.values.first { $0.owner == "large" })
        state.armies = Dictionary(uniqueKeysWithValues: (1...3).map { id in
            (id, MilitaryArmy(id: id, owner: "large", province: 2, regiments: template.regiments))
        })
        state.nextArmy = 4
        let controller = MilitaryController(restored: [.modern: state], confirmedEras: [.modern])
        controller.activate(.modern) { theater }
        #expect(controller.player == "large" && controller.engine?.restoredFromSave == true)

        controller.selectAllArmies([1, 2, 3])
        #expect(controller.selectedArmies == [1, 2, 3])
        if let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] {
            AtlasFonts.ensure()
            let renderer = ImageRenderer(content: ArmySelectionBar(military: controller).padding(20).background(Color.gray))
            renderer.scale = 2
            if let image = renderer.cgImage,
               let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("army-bar.png"))
            }
        }
        guard case .accepted = controller.send(to: 3, dayProgress: 0) else {
            Issue.record("Grup emri reddedildi: \(controller.message)")
            return
        }
        let armies = try #require(controller.engine?.state.armies)
        #expect((1...3).allSatisfy { armies[$0]?.movement?.destination == 3 })
        #expect(controller.message.contains("3 ordu yola çıktı"))
        #expect(!controller.moving)

        #expect(controller.releaseArmies())
        #expect(controller.selectedArmies.isEmpty && !controller.moving)
        #expect(!controller.releaseArmies())
        guard case .rejected = controller.send(to: 1, dayProgress: 0) else {
            Issue.record("Bırakılan ordu yine emir aldı")
            return
        }
    }
}

@MainActor
struct BattleMarkerTests {
    @Test func bothSidesOfABattleShowTheirNumbers() throws {
        let land: [MilitaryTerritory] = (1...3).map { (id: Int) -> MilitaryTerritory in
            let owner = id == 1 ? "small" : "large"
            let center = CGPoint(x: CGFloat(id) * 120, y: 0)
            return MilitaryTerritory(id: id, name: "Vilayet \(id)", owner: owner, ownerName: owner,
                                     center: center, population: 1_000_000, income: 10, terrain: .plains,
                                     fort: 1, isCapital: id != 2)
        }
        let theater = MilitaryTheater(era: .modern, territories: Dictionary(uniqueKeysWithValues: land.map { ($0.id, $0) }),
                                      links: [1: [2], 2: [1, 3], 3: [2]])
        var engine = MilitaryEngine(theater: theater)
        engine.switchPlayer(to: "large")
        _ = engine.setWar(with: "small", declared: true)
        let template = try #require(engine.state.armies.values.first { $0.owner == "large" })
        var state = engine.state
        state.armies = [
            1: MilitaryArmy(id: 1, owner: "large", province: 2, regiments: template.regiments),
            2: MilitaryArmy(id: 2, owner: "small", province: 2, regiments: template.regiments + template.regiments)
        ]
        state.nextArmy = 3
        engine = MilitaryEngine(theater: theater, saved: state)
        #expect(engine.restoredFromSave)
        engine.advanceDay()
        let battle = try #require(engine.state.battles[2])
        #expect(battle.winner == nil)

        let markers = MilitaryMarkers()
        markers.rebuild(using: engine, player: "large", selected: nil, dayProgress: 0)
        markers.layout(in: CGRect(x: -400, y: -400, width: 1200, height: 800), scale: 1, exclusions: [])
        func texts(_ node: SKNode) -> [String] {
            var found: [String] = []
            if let label = node as? SKLabelNode, let text = label.attributedText?.string ?? label.text { found.append(text) }
            for child in node.children { found += texts(child) }
            return found
        }
        let visible = markers.children.filter { !$0.isHidden }
        let labels = visible.flatMap(texts)
        let ours = try #require(engine.state.armies[1]).strength
        let theirs = try #require(engine.state.armies[2]).strength
        let format = { (n: Int) in n.formatted(.number.locale(Locale(identifier: "tr_TR"))) }
        #expect(labels.contains { $0.hasPrefix(format(ours)) })
        #expect(labels.contains { $0.hasPrefix(format(theirs)) })
        #expect(labels.contains("MUHAREBE"))
        #expect(visible.count >= 3)

        if let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] {
            let scene = SKScene(size: CGSize(width: 520, height: 220))
            scene.backgroundColor = NSColor(srgbRed: 0.55, green: 0.5, blue: 0.4, alpha: 1)
            let camera = SKCameraNode()
            camera.position = CGPoint(x: 240, y: 30)
            camera.setScale(0.5)
            scene.addChild(camera)
            scene.camera = camera
            scene.addChild(markers)
            markers.layout(in: CGRect(x: -400, y: -400, width: 1200, height: 800), scale: 1, exclusions: [])
            let view = SKView(frame: CGRect(x: 0, y: 0, width: 520, height: 220))
            view.presentScene(scene)
            if let texture = view.texture(from: scene) {
                let data = NSBitmapImageRep(cgImage: texture.cgImage()).representation(using: .png, properties: [:])
                try data?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("battle-markers.png"))
            }
        }
    }
}

@MainActor
struct SiegeProgressBarTests {
    @Test func barFillsFromThePreviousPercent() throws {
        let layer = CitySiegeLayer()
        let site = CitySiegeLayer.Site(city: "c", point: .zero, outline: nil, attacker: .red, progress: 40)
        layer.update([site])
        func find(_ name: String, in node: SKNode) -> SKNode? {
            if node.name == name { return node }
            for child in node.children { if let hit = find(name, in: child) { return hit } }
            if let crop = node as? SKCropNode, let mask = crop.maskNode, let hit = find(name, in: mask) { return hit }
            return nil
        }
        let first = try #require(find("siege.fill", in: layer))
        #expect(abs(first.xScale - 0.4) < 0.001)
        layer.update([.init(city: "c", point: .zero, outline: nil, attacker: .red, progress: 65)])
        let second = try #require(find("siege.fill", in: layer))
        #expect(second !== first)
        #expect(second.hasActions() || abs(second.xScale - 0.65) < 0.001)

        if let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] {
            let scene = SKScene(size: CGSize(width: 260, height: 160))
            scene.backgroundColor = NSColor(srgbRed: 0.55, green: 0.5, blue: 0.4, alpha: 1)
            let camera = SKCameraNode()
            camera.setScale(0.5)
            camera.position = CGPoint(x: 0, y: -10)
            scene.addChild(camera)
            scene.camera = camera
            let preview = CitySiegeLayer()
            preview.update([.init(city: "c", point: .zero, outline: nil, attacker: NSColor(srgbRed: 0.8, green: 0.2, blue: 0.15, alpha: 1), progress: 65)])
            preview.removeAllActions()
            scene.addChild(preview)
            let view = SKView(frame: CGRect(x: 0, y: 0, width: 260, height: 160))
            view.presentScene(scene)
            if let texture = view.texture(from: scene) {
                let data = NSBitmapImageRep(cgImage: texture.cgImage()).representation(using: .png, properties: [:])
                try data?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("siege-bar.png"))
            }
        }
    }
}
