import CoreGraphics
import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct ArmyRoutingTests {
    @Test func oneOrderCrossesEnemyProvincesToADeepCity() throws {
        let scene = MapScene(size: CGSize(width: 1200, height: 800))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        engine.switchPlayer(to: "ottoman")
        let theater = engine.theater
        // Osmanlı'ya komşu olmayan, yolu başka bir düşman vilayetinden geçen şehri olan bir güç bul.
        var found: (army: MilitaryArmy, city: String, enemy: String, legs: [Int])?
        let armies = engine.state.armies.values.filter { $0.owner == "ottoman" }.sorted { $0.id < $1.id }
        search: for enemy in ["russia", "austria-hungary", "iran", "serbia", "greece"] {
            var trial = engine
            _ = trial.setWar(with: enemy, declared: true)
            for army in armies {
                for province in theater.territories.keys.sorted() where trial.state.owners[province] == enemy {
                    guard let legs = trial.route(from: army.province, to: province, owner: "ottoman"), legs.count >= 2,
                          legs.dropLast().contains(where: { trial.state.owners[$0] == enemy }),
                          let city = theater.cities(in: province).first?.id else { continue }
                    found = (army, city, enemy, legs)
                    engine = trial
                    break search
                }
            }
        }
        let route = try #require(found)
        let result = engine.orderCity(route.army.id, to: route.city)
        guard case .accepted = result else {
            Issue.record("Tek emir reddedildi: \(result.message)")
            return
        }
        #expect(engine.state.armies[route.army.id]?.cityMarch?.route == route.legs)
        engine.advanceDay()
        let marching = engine.state.armies[route.army.id]
        #expect(marching?.cityMarch != nil || marching?.stationCity == route.city)

        // Barıştaki bir ülkenin şehri: açıklayıcı ret.
        var peaceful = engine
        _ = peaceful.setWar(with: route.enemy, declared: false)
        let refused = peaceful.orderCity(route.army.id, to: route.city)
        #expect(refused.message.contains("barışta"))
    }
}
