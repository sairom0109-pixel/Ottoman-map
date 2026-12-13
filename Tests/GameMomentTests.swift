import AppKit
import Foundation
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
                       detail: "Ateşkes 214. günün sonuna kadar sürecek.", flagOwner: "russia", era: .historical)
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
            }
        }
    }
}
