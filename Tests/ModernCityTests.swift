import CoreGraphics
import Foundation
import Testing
@testable import OttomanMap

/// 2026 modu da 1877 ile aynı şehir sistemini kullanır: iller şehir bölgesidir.
@MainActor
struct ModernCityTests {
    @Test func atlasCoversTheWorldWithTurkeysProvinces() throws {
        let atlas = try #require(HistoricalCityAtlas.modern)
        #expect((1_300...1_800).contains(atlas.cities.count))
        let turkey = atlas.cities.filter { $0.province == "TUR" }
        #expect(turkey.count == 81)
        #expect(Set(turkey.map(\.name)).isSuperset(of: ["Ankara", "İstanbul", "İzmir", "Antalya", "Van"]))
        // Kimlikler 1877 şehirleriyle çakışmaz.
        #expect(atlas.cities.allSatisfy { $0.id.hasPrefix("m-") })
    }

    @Test func modernArmyMarchesToACityAndTakesIt() throws {
        let scene = MapScene(size: CGSize(width: 1200, height: 800))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .modern, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        #expect(engine.theater.era == .modern)
        engine.switchPlayer(to: "TUR")
        let turkey = try #require(engine.theater.provinceIDsByKey["TUR"])
        #expect(engine.theater.cities(in: turkey).count == 81)
        #expect(engine.state.cityOwners != nil)
        let ankara = try #require(engine.theater.cities(in: turkey).first { $0.name == "Ankara" })
        #expect(engine.cityOwner(ankara.id) == "TUR")

        // Komşu ülkenin bir iline tek emirle yürünür ve kuşatma sonunda şehir el değiştirir.
        let army = try #require(engine.state.armies.values.filter { $0.owner == "TUR" }.min { $0.id < $1.id })
        var target: (city: String, enemy: String)?
        for enemy in ["SYR", "GEO", "ARM", "IRQ", "BGR", "GRC"] {
            guard let province = engine.theater.provinceIDsByKey[enemy] else { continue }
            var trial = engine
            _ = trial.setWar(with: enemy, declared: true)
            if let city = trial.theater.cities(in: province).first(where: { trial.cityMarchPlan(army, to: $0.id) != nil }) {
                engine = trial
                target = (city.id, enemy)
                break
            }
        }
        let goal = try #require(target)
        let result = engine.orderCity(army.id, to: goal.city)
        guard case .accepted = result else {
            Issue.record("2026 şehir emri reddedildi: \(result.message)")
            return
        }
        for _ in 0..<120 where engine.cityOwner(goal.city) != "TUR" {
            engine.advanceDay()
        }
        #expect(engine.cityOwner(goal.city) == "TUR")
    }
}
