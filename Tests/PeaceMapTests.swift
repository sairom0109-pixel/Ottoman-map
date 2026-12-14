import CoreGraphics
import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct PeaceMapTests {
    @Test func cededCityStopsLookingOccupiedAfterPeace() throws {
        let scene = MapScene(size: CGSize(width: 1200, height: 800))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var engine = try #require(scene.military.engine)
        engine.switchPlayer(to: "ottoman")
        let budapest = "city-0110"
        let austria = try #require(engine.cityOwner(budapest))
        _ = engine.setWar(with: austria, declared: true)
        if engine.state.cityOwners == nil { engine.state.cityOwners = [:] }
        engine.state.cityOwners?[budapest] = "ottoman"
        let controls = engine.state.cityOwners ?? [:]
        // Savaş sürerken: işgal, taranır.
        #expect(MapScene.annexedCities(controls, provinceOwners: engine.state.owners, engine: engine).isEmpty)
        // Barıştan sonra: antlaşmayla kesinleşmiş, Osmanlı toprağı gibi boyanır.
        _ = engine.setWar(with: austria, declared: false)
        #expect(!engine.hostile("ottoman", austria))
        // Antlaşma şehri Osmanlı'ya bırakır (barış görüşmesindeki toprak maddesi gibi).
        if engine.state.cityOwners == nil { engine.state.cityOwners = [:] }
        engine.state.cityOwners?[budapest] = "ottoman"
        let annexed = MapScene.annexedCities(engine.state.cityOwners ?? [:], provinceOwners: engine.state.owners, engine: engine)
        #expect(annexed[budapest] == "ottoman")
    }
}
