import AppKit
import Foundation
import SpriteKit
import Testing
@testable import OttomanMap

/// 1877 bilgi kartı: hükümdar portresi, bayrak, ad ve unvan.
@MainActor
struct RulerTests {
    @Test func everyPlayablePowerHasARuler() throws {
        let rulers = Rulers.historical
        for power in ["ottoman", "russia", "britain", "germany", "france", "usa", "japan", "iran", "qing"] {
            let ruler = try #require(rulers[power], "\(power) için hükümdar yok")
            #expect(Rulers.portrait(for: power) != nil, "\(power) portresi yüklenmedi")
            #expect(ruler.credit != nil)
        }
        #expect(rulers["ottoman"]?.name == "Sultan II. Abdülhamid")
        #expect(rulers.values.allSatisfy { $0.government != nil && $0.religion != nil })
        #expect(rulers["iran"]?.religion == "Şii İslam")
        #expect(rulers.count == 49)
        // Portresi olmayanlar madalyonda baş harfle görünür.
        #expect(Rulers.portrait(for: "kuwait") == nil)
        #expect(Rulers.monogram("Muhammed bin Raşid") == "MR")
    }

    @Test func sinceTextFollowsTurkishVowelHarmony() {
        #expect(MapInfoPanel.sinceText(1876) == "1876'dan beri")
        #expect(MapInfoPanel.sinceText(1855) == "1855'ten beri")
        #expect(MapInfoPanel.sinceText(1837) == "1837'den beri")
        #expect(MapInfoPanel.sinceText(1840) == "1840'tan beri")
        #expect(MapInfoPanel.sinceText(1870) == "1870'ten beri")
        #expect(MapInfoPanel.sinceText(1869) == "1869'dan beri")
    }

    @Test func headerShowsOnlyForARulerAndKeepsButtonsClickable() throws {
        let panel = MapInfoPanel()
        let economy = EconomyReadout(metrics: [.init(label: "NÜFUS", value: "1")], source: nil)
        let plain = ScenarioTerritory(name: "Türkiye", owner: "Türkiye", color: .red, economy: economy, troops: nil, detail: nil)
        panel.show(territory: plain, action: .diplomacy)
        #expect(!panel.baselineRulerShown)
        let plainHeight = panel.hitBounds.height
        let center = panel.baselineActionCenter
        #expect(panel.action(at: center) == .diplomacy)

        var ottoman = plain
        ottoman.ruler = "ottoman"
        panel.show(territory: ottoman, action: .diplomacy)
        #expect(panel.baselineRulerShown)
        #expect(panel.hitBounds.height > plainHeight + 100)
        ottoman.standing = EconomicStanding(daily: 61, rank: 3, total: 49, share: 0.7)
        panel.show(territory: ottoman, action: .diplomacy)
        #expect(panel.hitBounds.height > plainHeight + 180)
        #expect(panel.action(at: panel.baselineActionCenter) == .diplomacy)

        if let folder = ProcessInfo.processInfo.environment["OTTOMAN_PREVIEW"] {
            let scene = SKScene(size: CGSize(width: 960, height: 560))
            scene.backgroundColor = NSColor(srgbRed: 0.12, green: 0.18, blue: 0.27, alpha: 1)
            for (index, power) in ["ottoman", "britain", "japan", "kuwait"].enumerated() {
                let card = MapInfoPanel()
                var territory = plain
                territory.ruler = power
                territory.standing = EconomicStanding(daily: [61, 88, 34, 3][index], rank: [3, 1, 9, 41][index], total: 49,
                                                      share: [61, 88, 34, 3][index] / 88)
                card.show(territory: territory, action: .diplomacy)
                card.position = CGPoint(x: 10 + CGFloat(index) * 237, y: 550)
                card.resize(to: 228)
                scene.addChild(card)
            }
            let view = SKView(frame: CGRect(x: 0, y: 0, width: 960, height: 560))
            view.presentScene(scene)
            if let texture = view.texture(from: scene) {
                let data = NSBitmapImageRep(cgImage: texture.cgImage()).representation(using: .png, properties: [:])
                try data?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("ruler-cards.png"))
            }
        }
    }
}
