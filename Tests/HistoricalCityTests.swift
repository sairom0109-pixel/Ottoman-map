import AppKit
import SpriteKit
import Testing
@testable import OttomanMap

@MainActor
struct HistoricalCityTests {
    private func atlas() throws -> HistoricalCityAtlas {
        let url = try #require(Bundle.module.url(forResource: "historical_city_regions_1877", withExtension: "json"))
        return try JSONDecoder().decode(HistoricalCityAtlas.self, from: Data(contentsOf: url))
    }

    @Test func referenceRegionsAreSelectableAndOldWorldRestores() throws {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let opening = try #require(scene.military.engine)
        let theater = opening.theater
        let expected = ["jabal-shammar": "jabal-shammar", "abu-dhabi": "abu-dhabi", "aden": "aden",
                        "bornu": "bornu", "dahomey": "dahomey", "ethiopia": "ethiopia",
                        "yettishar": "yettishar", "pondicherry": "france", "faroe": "denmark", "kuwait": "kuwait", "bahrain": "bahrain"]
        var removed: Set<Int> = []
        for (key, owner) in expected {
            let city = try #require(HistoricalCityAtlas.citiesByID["reference-city-" + key])
            let province = try #require(theater.provinceIDsByKey[key])
            #expect(opening.cityOwner(city.id) == owner)
            #expect(theater.province(forCity: city.id) == province)
            removed.insert(province)
        }
        let previous = MilitaryTheater(era: .historical, territories: theater.territories.filter { !removed.contains($0.key) },
                                       links: theater.links.filter { !removed.contains($0.key) }.mapValues { $0.subtracting(removed) },
                                       provinceIDsByKey: theater.provinceIDsByKey.filter { !removed.contains($0.value) })
        var old = MilitaryEngine(theater: previous)
        old.state.day = 27
        let restored = MilitaryEngine(theater: theater, saved: old.state)
        #expect(restored.restoredFromSave && restored.state.day == 27)
        #expect(restored.state.armies.keys.sorted() == old.state.armies.keys.sorted())
        #expect(restored.state.treasuries["ottoman"]?.gold == old.state.treasuries["ottoman"]?.gold)
        for (key, owner) in expected {
            #expect(restored.cityOwner("reference-city-" + key) == owner)
        }
    }

    @Test func citiesCoverEveryPublishedProvinceAndResolveToTheMilitaryMap() throws {
        let data = try atlas()
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let theater = try #require(scene.military.engine?.theater)
        #expect(Set(data.cities.map(\.province)) == Set(theater.provinceIDsByKey.keys))
        #expect(Set(data.cities.map(\.id)).count == data.cities.count)
        #expect(Set(theater.territories.values.map(\.owner)).count == 49)
        for city in data.cities {
            let shape = HistoricalAtlas.path(city.rings)
            #expect(shape.contains(city.selectionPoint, using: .winding))
        }

        let kinds = RegimentKind.allCases.filter { $0.era == .historical }
        let initial = try #require(scene.military.engine)
        var tested = 0
        for country in Set(initial.state.owners.values).sorted() {
            var engine = initial
            engine.switchPlayer(to: country)
            #expect(engine.state.player == country)
            let cities = engine.recruitmentCities(in: nil)
            #expect(!cities.isEmpty)
            var ready = 0
            var blockers = Set<String>()
            for city in cities {
                let province = try #require(theater.province(forCity: city.id))
                for kind in kinds {
                    let quote = engine.recruitmentQuote(kind, cityID: city.id)
                    #expect(quote.province == province && quote.owner == country && quote.gold >= quote.baseGold)
                    #expect(quote.terrain == (city.terrain ?? theater.territories[province]?.terrain))
                    #expect(quote.usesCityTerrain == (city.terrain != nil) && (3...11).contains(quote.trainingDays))
                    if let issue = quote.issue { blockers.insert(issue) } else { ready += 1 }
                    tested += 1
                }
            }
            print("1877 \(country): \(cities.count) şehir, \(ready) açık teklif. \(blockers.sorted())")
            #expect(ready > 0 || !blockers.isEmpty)
        }
        #expect(tested == 7 * data.cities.count)
        var mobilized = initial
        var ordersByCountry: [String: String] = [:]
        for country in Set(initial.state.owners.values).sorted() {
            let land = initial.held(by: country)
            let capital = try #require(land.first { $0.isCapital } ?? land.first)
            let cityID = try #require(theater.defaultCity(in: capital.id))
            let quote = mobilized.recruitmentQuote(.redif, cityID: cityID, as: country)
            #expect(quote.issue == nil)
            _ = mobilized.recruit(.redif, province: capital.id, cityID: cityID, as: country)
            ordersByCountry[country] = cityID
        }
        for _ in 0..<3 { mobilized.advanceDay() }
        #expect(mobilized.state.regimentTraining == nil)
        #expect(mobilized.state.armies.count == initial.state.armies.count + Set(initial.state.owners.values).count)
        for (country, cityID) in ordersByCountry {
            let army = try #require(mobilized.state.armies.values.first { $0.owner == country && $0.commission?.cityID == cityID })
            #expect(army.regiments.count == 1 && mobilized.general(for: army) != nil)
            #expect(mobilized.armyMapOrigin(army) == HistoricalCityAtlas.citiesByID[cityID]?.selectionPoint)
        }
        var montenegro = initial
        montenegro.switchPlayer(to: "montenegro")
        let cetine = try #require(montenegro.recruitmentCities(in: nil).first)
        let redif = montenegro.recruitmentQuote(.redif, cityID: cetine.id)
        #expect(redif.issue == nil)
        let priorCount = montenegro.regimentCount("montenegro")
        _ = montenegro.recruit(.redif, province: redif.province, cityID: cetine.id)
        for _ in 0..<redif.trainingDays { montenegro.advanceDay() }
        #expect(montenegro.regimentCount("montenegro") == priorCount + 1)
        print("Karadağ \(cetine.name): Redif \(redif.gold) altın, \(redif.trainingDays) gün.")

        let ottoman = initial.recruitmentCities(in: nil)
        let guns = ottoman.map { initial.recruitmentQuote(.siegeGun, cityID: $0.id) }
        let cheapest = try #require(guns.min { $0.gold < $1.gold })
        let dearest = try #require(guns.max { $0.gold < $1.gold })
        #expect(cheapest.gold < dearest.gold && cheapest.terrain != dearest.terrain)
        print("Osmanlı kuşatma topu: \(cheapest.terrain?.rawValue ?? "") \(cheapest.gold)/\(cheapest.trainingDays), \(dearest.terrain?.rawValue ?? "") \(dearest.gold)/\(dearest.trainingDays).")

        var parallel = initial
        let openingGold = try #require(parallel.state.treasuries["ottoman"]?.gold)
        var paid = 0
        for city in ottoman.prefix(3) {
            let quote = parallel.recruitmentQuote(.redif, cityID: city.id)
            #expect(quote.issue == nil)
            _ = parallel.recruit(.redif, province: quote.province, cityID: city.id)
            paid += quote.gold
        }
        #expect(parallel.state.regimentTraining?.count == 3)
        #expect(parallel.state.treasuries["ottoman"]?.gold == openingGold - Double(paid))
        print("Osmanlı paralel: 3 şehir, \(paid) altın, 1500 insan gücü.")

        let city = try #require(data.cities.first { $0.name == "Dersaadet" })
        let province = try #require(theater.provinceIDsByKey[city.province])
        scene.military.observeProvince(province)
        #expect(scene.military.confirmCountry())
        scene.focusStartingCity()
        let player = try #require(scene.military.player)
        let capitals = scene.military.engine?.held(by: player).filter { $0.isCapital }
        let capital = try #require(capitals?.first)
        #expect(scene.captureSession().selectedCityID == theater.defaultCity(in: capital.id))
        let scale = 115 / (MapProjection.scaleBarWidth * MapProjection.kilometersPerUnit(at: city.selectionPoint))
        scene.baselineCamera(center: city.selectionPoint, scale: scale)
        scene.update(0)
        scene.baselineSelectCityAt(city.selectionPoint)
        #expect(scene.captureSession().selectedCityID == city.id)
        #expect(scene.military.selectedProvince == province)

        let snapshot = scene.captureSession()
        let decoded = try JSONDecoder().decode(MapSessionState.self, from: JSONEncoder().encode(snapshot))
        scene.restoreSession(decoded)
        #expect(scene.captureSession().selectedCityID == city.id)
        #expect(scene.military.selectedProvince == province)
    }

    @Test func allPublishedCityHitsAndSeamSides() throws {
        let data = try atlas()
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let theater = try #require(scene.military.engine?.theater)
        let province = try #require(theater.provinceIDsByKey["anadolu"])
        scene.military.observeProvince(province)
        try #require(scene.military.confirmCountry())
        let center = MapProjection.point(longitude: 26.5, latitude: 40)
        let scale = 115 / (MapProjection.scaleBarWidth * MapProjection.kilometersPerUnit(at: center))
        scene.baselineCamera(center: center, scale: scale)
        scene.update(0)
        for city in data.cities {
            #expect(scene.baselineCityHit(at: city.selectionPoint) == city.id, "\(city.name) · \(city.id)")
        }

        let cityProvinces = Dictionary(uniqueKeysWithValues: data.cities.map { ($0.id, $0.province) })
        var sampled = 0
        for (key, lines) in data.internalLinesByProvince {
            for line in lines {
                // Her çizginin ortasındaki parça iki ayrı şehri ayırmalı.
                let a = line[line.count / 2 - 1], b = line[line.count / 2]
                let start = MapProjection.point(longitude: a[0], latitude: a[1])
                let end = MapProjection.point(longitude: b[0], latitude: b[1])
                let length = hypot(end.x - start.x, end.y - start.y)
                guard length > 0.000004 else { continue }
                let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
                let valid = [0.001, 0.0001, 0.00001, 0.000004].contains { offset in
                    let delta = CGPoint(x: (end.y - start.y) * offset / length, y: (start.x - end.x) * offset / length)
                    let l = scene.baselineCityHit(at: CGPoint(x: mid.x + delta.x, y: mid.y + delta.y))
                    let r = scene.baselineCityHit(at: CGPoint(x: mid.x - delta.x, y: mid.y - delta.y))
                    guard let l, let r, l != r else { return false }
                    return cityProvinces[l] == key && cityProvinces[r] == key
                }
                #expect(valid, "\(key) · \(a) · \(b)")
                sampled += 1
            }
        }
        #expect(sampled >= 500)
        for (lon, lat) in [(26.38, 40.18), (25.45, 38.90), (32.70, 29.30)] {
            #expect(scene.baselineCityHit(at: MapProjection.point(longitude: lon, latitude: lat)) == nil)
        }
        let enclave = MapProjection.point(longitude: 131.467964149, latitude: -11.586169218)
        // Kuzey kıyısındaki bu ada en yakın şehre bağlıdır.
        let darwin = try #require(data.cities.first { $0.name == "Palmerston" })
        #expect(scene.baselineCityHit(at: enclave) == darwin.id)
    }

    @Test func labelLandWaterBorderOrdersAndZoomHysteresis() throws {
        let data = try atlas()
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let theater = try #require(scene.military.engine?.theater)
        let izmir = try #require(data.cities.first { $0.name == "İzmir" })
        let aydin = try #require(data.cities.first { $0.name == "Aydın" })
        let island = try #require(data.cities.first { $0.name == "Midilli" })
        let anatolia = try #require(theater.provinceIDsByKey[izmir.province])
        scene.military.observeProvince(anatolia)
        #expect(scene.military.confirmCountry())
        func camera(_ center: CGPoint, _ km: CGFloat) {
            scene.baselineCamera(center: center, scale: km / (MapProjection.scaleBarWidth * MapProjection.kilometersPerUnit(at: center)))
            scene.update(0)
        }
        camera(izmir.selectionPoint, 100)
        let label = try #require(scene.baselineCityLabelPoint(izmir.id))
        scene.baselinePrimaryClick(label)
        #expect(scene.captureSession().selectedCityID == izmir.id)
        let card = try #require(scene.baselineCityCard)
        #expect(card.name == "İzmir" && card.detail?.contains("Anadolu") == true)
        #expect(card.economy.metrics.contains { $0.label == "ŞEHİR BİNALARININ KATKISI" })
        let shape = HistoricalAtlas.path(izmir.rings)
        let otherLand = try #require((1...6).map { CGPoint(x: izmir.selectionPoint.x + Double($0) * 0.15, y: izmir.selectionPoint.y) }
            .last { shape.contains($0, using: .winding) })
        scene.setMapLabelsVisible(false)
        scene.military.open(province: anatolia)
        scene.baselinePrimaryClick(otherLand)
        #expect(!scene.military.visible)
        #expect(scene.baselineCityCard == card)
        let highlight = scene.baselineCityHighlight
        camera(aydin.selectionPoint, 100)
        scene.baselinePrimaryClick(aydin.selectionPoint)
        #expect(scene.captureSession().selectedCityID == aydin.id && scene.baselineCityHighlight != highlight)
        camera(island.selectionPoint, 100)
        scene.baselinePrimaryClick(island.selectionPoint)
        #expect(scene.captureSession().selectedCityID == island.id)
        let sea = MapProjection.point(longitude: 26.38, latitude: 40.18)
        #expect(!data.cities.contains { HistoricalAtlas.path($0.rings).contains(sea, using: .winding) })
        camera(sea, 100)
        scene.baselinePrimaryClick(sea)
        #expect(scene.baselineCityCard == nil && scene.baselineCityHighlight == nil)
        // Both probes are about 300 m inside the same published Edirne–Filibe seam.
        let edirneSide = MapProjection.point(longitude: 25.62145, latitude: 41.62842)
        let filibeSide = MapProjection.point(longitude: 25.61975, latitude: 41.63418)
        camera(edirneSide, 100)
        scene.baselinePrimaryClick(edirneSide)
        #expect(scene.baselineCityCard?.name == "Edirne")
        let edirneEdge = (scene.childNode(withName: "map.citySelectionEdge") as? SKShapeNode)?.path
        #expect(edirneEdge != nil)
        scene.baselinePrimaryClick(filibeSide)
        #expect(scene.baselineCityCard?.name == "Filibe")
        #expect((scene.childNode(withName: "map.citySelectionEdge") as? SKShapeNode)?.path != edirneEdge)
        let segments = (data.internalLinesByProvince["sirbistan"] ?? []).flatMap { line in
            zip(line, line.dropFirst()).map { [$0, $1] }
        }
        let segment = try #require(segments.max { a, b in
            hypot(a[0][0] - a[1][0], a[0][1] - a[1][1]) < hypot(b[0][0] - b[1][0], b[0][1] - b[1][1])
        })
        let edge = MapProjection.point(longitude: (segment[0][0] + segment[1][0]) / 2,
                                       latitude: (segment[0][1] + segment[1][1]) / 2)
        camera(edge, 100)
        scene.baselinePrimaryClick(edge)
        let edgeID = try #require(scene.captureSession().selectedCityID)
        scene.baselinePrimaryClick(edge)
        #expect(scene.captureSession().selectedCityID == edgeID)
        camera(izmir.selectionPoint, 100)
        scene.baselinePrimaryClick(izmir.selectionPoint)
        camera(izmir.selectionPoint, 180)
        #expect(scene.captureSession().selectedCityID == izmir.id)
        camera(izmir.selectionPoint, 195)
        #expect(scene.captureSession().selectedCityID == nil && scene.baselineCityCard?.name == "Anadolu")
        camera(izmir.selectionPoint, 180)
        scene.baselinePrimaryClick(izmir.selectionPoint)
        #expect(scene.captureSession().selectedCityID == nil)
        #expect(!MapScene.isMapClick(from: .zero, to: .zero, dragged: true))
        #expect(!MapScene.isMapClick(from: .zero, to: CGPoint(x: 8, y: 0), dragged: false))

        let engine = try #require(scene.military.engine)
        let rumelia = try #require(theater.provinceIDsByKey["osmanli-rumeli"])
        let army = try #require(engine.state.armies.values.filter {
            $0.owner == "ottoman" && $0.province == rumelia
        }.min { $0.id < $1.id })
        let origin = try #require(theater.territories[army.province]?.center)
        camera(origin, 100)
        let scale = scene.baselineView.scale
        scene.baselinePrimaryClick(CGPoint(x: origin.x, y: origin.y + 16 * scale))
        #expect(scene.military.selectedArmy == army.id)
        scene.military.armMovement()
        camera(izmir.selectionPoint, 100)
        scene.baselinePrimaryClick(izmir.selectionPoint)
        scene.baselinePrimaryClick(izmir.selectionPoint)
        #expect(scene.military.engine?.state.armies[army.id]?.cityMarch?.target == izmir.id)
        #expect(scene.captureSession().selectedCityID == nil)

        let campaign = try CampaignDefinition.load(id: CampaignDefinition.featuredID)
        let run = CampaignRun(definition: campaign)
        let controller = MilitaryController(confirmedEras: [.historical], campaign: run)
        scene.baselineUseMilitary(controller, era: .historical, theater: theater)
        #expect(controller.player == "ottoman" && controller.campaign != nil)
        camera(izmir.selectionPoint, 100)
        scene.baselinePrimaryClick(izmir.selectionPoint)
        #expect(scene.captureSession().selectedCityID == izmir.id)

        scene.changeScenario(to: .modern)
        let modern = try #require(scene.military.engine)
        let turkey = try #require(modern.theater.territory(withKey: "TUR"))
        camera(turkey.center, 100)
        scene.baselinePrimaryClick(turkey.center)
        #expect(scene.captureSession().selectedCityID == nil)
        #expect(scene.military.selectedProvince == turkey.id)
    }

    @Test func peaceKeepsTransferredCityOutsideTheFormerOwnersSelection() throws {
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let opening = try #require(scene.military.engine)
        let odessa = try #require(HistoricalCityAtlas.citiesByID["city-0140"])
        let kiev = try #require(HistoricalCityAtlas.citiesByID["city-0139"])
        let province = try #require(opening.theater.province(forCity: odessa.id))
        var war = opening.state
        war.cityOwners = [odessa.id: "ottoman"]
        war.wars = [.init("ottoman", "russia")]
        let armyID = war.nextArmy
        war.nextArmy += 1
        war.armies[armyID] = .init(id: armyID, owner: "ottoman", province: province,
                                  regiments: [.init(.regular)], stationCity: odessa.id)
        var engine = MilitaryEngine(theater: opening.theater, saved: war)
        _ = engine.setWar(with: "russia", declared: false)
        #expect(!engine.hostile("ottoman", "russia"))
        #expect(engine.cityOwner(odessa.id) == "ottoman" && engine.cityOwner(kiev.id) == "russia")
        #expect(engine.state.armies[armyID]?.stationCity == odessa.id)
        let restored = try JSONDecoder().decode(MilitaryState.self, from: JSONEncoder().encode(engine.state))
        let controller = MilitaryController(restored: [.historical: restored], confirmedEras: [.historical])
        scene.baselineUseMilitary(controller, era: .historical, theater: opening.theater)

        let center = odessa.selectionPoint
        scene.baselineCamera(center: center, scale: 250 / (MapProjection.kilometersPerUnit(at: center) * MapProjection.scaleBarWidth))
        scene.update(0)
        scene.baselineSelectCityAt(kiev.selectionPoint)
        let russian = try #require(scene.baselinePoliticalHighlight)
        #expect(russian.contains(kiev.selectionPoint, using: .winding))
        #expect(!russian.contains(odessa.selectionPoint, using: .winding))
        #expect(scene.baselineCityCard?.owner == opening.ownerName("russia"))
        let edirne = try #require(HistoricalCityAtlas.citiesByID["city-0010"])
        scene.baselineSelectCityAt(edirne.selectionPoint)
        let ottoman = try #require(scene.baselinePoliticalHighlight)
        #expect(ottoman.contains(odessa.selectionPoint, using: .winding))
        #expect(!ottoman.contains(kiev.selectionPoint, using: .winding))
        scene.baselineSelectCityAt(odessa.selectionPoint)
        #expect(scene.captureSession().selectedCityID == odessa.id)
        #expect(scene.baselineCityCard?.name == odessa.name)
        #expect(scene.baselineCityCard?.detail == "Barış sonrası şehir toprağı")
        #expect(scene.baselineCityCard?.owner == opening.ownerName("ottoman"))
    }

    @Test func cityIdentitySurvivesTheProvinceChangingHands() throws {
        let data = try atlas()
        let scene = MapScene(size: CGSize(width: 1100, height: 680))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let engine = try #require(scene.military.engine)
        let city = try #require(data.cities.first { $0.name == "Belgrad" })
        let province = try #require(engine.theater.provinceIDsByKey[city.province])
        var occupied = engine.state
        occupied.owners[province] = "ottoman"
        let controller = MilitaryController(restored: [.historical: occupied], confirmedEras: [.historical])
        scene.baselineUseMilitary(controller, era: .historical, theater: engine.theater)
        scene.restoreSession(.init(scenario: .historical, center: city.selectionPoint, zoom: 32,
                                   selection: city.selectionPoint, selectedCityID: city.id))
        #expect(scene.military.selectedProvince == province)
        #expect(scene.military.engine?.state.owners[province] == "ottoman")
        #expect(scene.baselineCityCard?.owner == "Osmanlı İmparatorluğu")
        #expect(scene.captureSession().selectedCityID == city.id)
    }
}
