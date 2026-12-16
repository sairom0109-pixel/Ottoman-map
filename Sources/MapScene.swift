import AppKit
import SpriteKit
import QuartzCore

struct Region: Decodable {
    let id: Int
    let code: String?
    let name: String
    let color: String?
    let ownerId: Int?
    let population: Double?
    let economy: Double?
    let economyYear: Int?
    let troops: Int
    let polygons: [[[[Double]]]]
    let center: [Double]
    let labelCenter: [Double]?
    let labelName: String?
}

final class MapScene: SKScene {
    private struct Country {
        let region: Region
        let node: SKShapeNode
        let overview: CGPath
        let overviewBounds: CGRect
        let historicalArea: HistoricalAtlas.Area?
        var displayedDetail = 0
    }

    private struct DetailRegion: Decodable {
        let id: Int
        let name: String
        let polygons: [[[[Double]]]]
    }

    private struct DetailPath {
        let name: String
        let path: CGPath
        let bounds: CGRect
    }

    private static let detailLevels: [(resource: String, zoom: CGFloat, minimumArea: CGFloat)] = [
        ("map_data_medium", 1.5, 0.018),
        ("map_data_high", 3.8, 0.0008),
        ("map_data_coast", 10, 0),
    ]
    // SpriteKit scales world-space strokes with the camera. These widths are in view points.
    private static let countryStroke: CGFloat = 0.52
    private static let subdivisionStroke: CGFloat = 0.38
    private static let selectionStroke: CGFloat = 0.90

    private let mapCamera = SKCameraNode()
    private let highlight = SKShapeNode()
    private let citySelectionEdge = SKShapeNode()
    private let cityControlLayer = SKNode()
    private var cityControlNodes: [String: SKNode] = [:]
    private let citySieges = CitySiegeLayer()
    private let fog = FogOfWarLayer()
    /// Görüntü testleri sisi beklemeden, hemen çizer.
    var fogSynchronous = false
    private var paintedCityOwners: [String: String] = [:]
    /// Barışla kesinleşmiş şehirler (şehir → yeni sahip): taranmaz, ülkenin kendi toprağı gibi boyanır.
    private var paintedAnnexed: [String: String] = [:]
    /// Savaş sürerken işgal edilmiş, taranarak gösterilen şehirler.
    private var paintedHatches: [String: String] = [:]
    private var controlledSelectionOutlines: [String: CGPath] = [:]
    private var pendingCityTarget: (army: Int, city: String)?
    private let cityTargetMark = SKShapeNode()
    private let cityHover = SKShapeNode()
    private let panel = MapInfoPanel()
    private var hoverReadout: (revision: Int, province: Int, value: String?)?
    private let hoverCard = MapHoverCard()
    let navigation = MapNavigationState()
    private let scalePlate = SKShapeNode()
    private let mapLabels = MapLabels()
    // AoH3 tarzı kıvrık ülke adları (yalnız 1877 haritası).
    private let countryNames = CountryNameLayer()
    private var sceneryNames: [(name: String, path: CGPath)] = []
    private var countryNamesStale = true
    private var lastCountryNameRebuild = Date.distantPast
    private var countryNamesDeferred = false
    private static let countryNameInterval: TimeInterval = 1
    /// Ülke adı yerleşimleri, ülkenin vilayet kümesine göre saklanır: fetihte yalnız sınırı değişen ülkeler yeniden hesaplanır.
    private var countryNameCache: [String: (signature: String, labels: [CountryNameLayer.Label])] = [:]
    private struct CityOutline {
        let city: HistoricalCityAtlas.City
        let era: MapScenario
        let province: Int
        let path: CGPath
        let bounds: CGRect
    }
    private var cityCells: [CityCell: [CityOutline]] = [:]
    private var citySelectionEnabled = false

    private struct CityCell: Hashable {
        let column: Int
        let row: Int

        init(_ point: CGPoint) {
            column = Int(floor(point.x / 16))
            row = Int(floor(point.y / 16))
        }
    }
    private var citiesByID: [String: CityOutline] = [:]
    private var selectedCity: CityOutline?
    private var standingKey = ""
    private var standingTable: [String: Double] = [:]
    private let administrativeLayer = SKNode()
    private let historicalBoundaryLayer = HistoricalBoundaryLayer()
    private let modernBoundaryLayer = HistoricalBoundaryLayer()
    // Şehir bölgesi yüklenmiş dönemler; şehir seçimi, kuşatma ve şehir sınırları yalnız bunlarda çalışır.
    private var cityEras: Set<MapScenario> = []
    private var showsCities: Bool { cityEras.contains(scenario) }
    private var boundaryLayer: HistoricalBoundaryLayer {
        scenario == .historical ? historicalBoundaryLayer : modernBoundaryLayer
    }
    private var historicalAdministrativeTiles: [MapBorderGeometry.Tile] = []
    private var modernAdministrativeTiles: [MapBorderGeometry.Tile] = []
    private var displayedAdministrativeLevel: Int?
    private let surface = MapRasterSurface()
    private var globalBoundariesRequested = false
    private var importedBoundaries = false
    private var administrativeBorders: [(node: SKShapeNode, bounds: CGRect)] = []
    private var renderPlans: [Int: MapRasterSurface.Plan] = [:]
    private struct ViewportState: Equatable {
        let area: CGRect
        let scale: CGFloat
        let zoom: CGFloat
        let level: Int
    }
    private var lastViewport: ViewportState?
    private var lastLabelCityID: String?
    private var cameraLayoutPending = false
    private var lastOverlayExclusions: [CGRect] = []
    private var lastScaleDistance: CGFloat?
    private var lastScaleLength: CGFloat?
    private var politicalGeometry: [Int: MapBorderGeometry.PoliticalMap] = [:]
    private var ownerPalette: [String: NSColor] = [:]
    private var historicalTerrain: [CGPath] = []
    private var sceneryFills: [(path: CGPath, color: NSColor)] = []
    private var sceneryTiles: [MapBorderGeometry.Tile] = []
    private var fillerPaths: [String: [CGPath]] = [:]
    private var riverTiles: [MapBorderGeometry.Tile] = []
    private var historicalShoreline: CGPath?
    // Büyük kıyılar her zaman, küçük adaların kıyısı yalnız yakından çizilir (uzaktan kabarcık gibi görünmesin).
    private var majorCoastTiles: [MapBorderGeometry.Tile] = []
    private var minorCoastTiles: [MapBorderGeometry.Tile] = []
    private var historicalMap = HistoricalMap.empty
    private var scenario = MapScenario.modern
    private let scaleBar = SKShapeNode()
    private let scaleLabel = SKLabelNode(fontNamed: AtlasFonts.interface)
    private var countries: [Country] = []
    private var detailPaths: [Int: [Int: DetailPath]] = [:]
    private var selectedCountry: Country?
    private var selectedPoint: CGPoint?
    private var selectedDetailName: String?
    private var pendingSessionState: MapSessionState?
    var military = MilitaryController()
    weak var clock: StrategyClock?
    private var lastFrameTime: TimeInterval?

    #if DEBUG
    /// Sahiplik değişikliğinin haritaya kaç kez işlendiği (ölçüm).
    var baselinePoliticalApplies = 0
    var baselineDetailFilesReady: Bool { detailPaths[Self.detailLevels.count] != nil }
    var baselineSurface: MapRasterSurface { surface }
    var baselineLayers: (labels: SKNode, markers: SKNode, administrative: SKNode) {
        (mapLabels, militaryMarkers, showsCities ? boundaryLayer : administrativeLayer)
    }
    var baselineView: (scale: CGFloat, level: Int, barKM: CGFloat, adminAlpha: CGFloat) {
        (mapCamera.xScale, lastViewport?.level ?? 0, lastScaleDistance ?? 0,
         showsCities ? boundaryLayer.cityOpacity : administrativeLayer.parent == nil ? 0 : administrativeLayer.alpha)
    }

    func baselineUseMilitary(_ controller: MilitaryController, era: MapScenario, theater: MilitaryTheater) {
        military = controller
        military.onChange = { [weak self] in self?.updateMilitary() }
        military.activate(era) { theater }
    }

    func baselineUseBundledMapData() {
        globalBoundariesRequested = true
    }

    func baselineCamera(center: CGPoint, scale: CGFloat) {
        mapCamera.position = center
        applyCameraScale(scale)
        constrainCamera()
        cameraLayoutPending = true
    }

    func baselineSelectCityAt(_ point: CGPoint) { select(at: point, visibleOnly: false) }
    func baselineCityHit(at point: CGPoint) -> String? { cityOutline(at: point)?.city.id }
    func baselinePrimaryClick(_ p: CGPoint) { resolvePrimaryClick(at: p) }
    /// Test: 60 fps sürüklemeyi (kare başına `perFrame` dünya birimi, ölçek 1'de) taklit edip bırakır.
    func baselineFling(_ perFrame: CGVector, frames: Int = 6) {
        cameraInertia.stop()
        for frame in 0...frames { cameraInertia.track(delta: perFrame, at: Double(frame) / 60) }
        cameraInertia.release(at: Double(frames) / 60 + 0.005, screenScale: 1)
    }
    func baselineCameraPosition() -> CGPoint { mapCamera.position }
    func baselineCityLabelPoint(_ id: String) -> CGPoint? {
        mapLabels.baselineCityLabelPoint(id).map { convert($0, from: mapLabels) }
    }
    @discardableResult
    func baselineClickInfoAction() -> Bool { handleInfoClick(at: panel.baselineActionCenter) }
    func baselineClickRecruitmentAction() -> Bool { handleInfoClick(at: panel.baselineRecruitmentCenter) }
    var baselineCityCard: ScenarioTerritory? { panel.baselineTerritory }
    var baselinePoliticalHighlight: CGPath? { highlight.path }
    var baselineCityHighlight: CGPath? { selectedCity == nil ? nil : highlight.path }

    var baselineCityOverlay: SKShapeNode? { selectedCity == nil ? nil : highlight }
    var baselineCityControl: SKNode { cityControlLayer }

    var baselineCityOpacity: CGFloat { historicalBoundaryLayer.cityOpacity }

    func baselineCityWidth(_ width: CGFloat) {
        historicalBoundaryLayer.sampleWidth = width
        lastViewport = nil
    }

    func baselineResetTime() { lastFrameTime = nil }
    #endif

    override func update(_ currentTime: TimeInterval) {
        defer { lastFrameTime = currentTime }
        if let lastFrameTime { coastCamera(currentTime - lastFrameTime) }
        // Ertelenen ülke adı güncellemesi zamanı gelince yapılır.
        if countryNamesDeferred, Date().timeIntervalSince(lastCountryNameRebuild) >= Self.countryNameInterval {
            countryNamesDeferred = false
            cameraLayoutPending = true
        }
        if cameraLayoutPending { updateMapDetail() }
        if let pending = pendingNavigationViewport, CACurrentMediaTime() - lastNavigationPublish >= Self.navigationInterval {
            pendingNavigationViewport = nil
            lastNavigationPublish = CACurrentMediaTime()
            if navigation.viewport != pending { navigation.viewport = pending }
        }
        guard let clock else { return }
        if let lastFrameTime { clock.tick(elapsed: currentTime - lastFrameTime) }
        if militaryMarkers.interpolate(dayProgress: clock.dayProgress) {
            mapLabels.avoidMarkerFrames(militaryMarkers.visibleFrames)
        }
    }
    private var militaryOverlayKey: (ObjectIdentifier, MapScenario, String?, Int, Int, [Int])?
    private var routeShowsSupply: Bool?
    private let militaryMarkers = MilitaryMarkers()
    private let militaryOrders = MilitaryMapOrders()
    private var paintedOwners: [Int: String] = [:]
    private var paintedVassals: [String: String] = [:]
    private var militaryPanelShown = false
    private var infoPointerDown: CGPoint?
    private var pointerDown: CGPoint?
    private var lastPointer: CGPoint?
    private var dragging = false
    /// Sağ ve orta tuşla sürükleme (sağ tık bırakılırken sürüklenmediyse emir verir).
    private var auxiliaryDown: (point: CGPoint, button: Int)?
    /// Bırakınca süzülen kamera (atalet ve sürtünme).
    private(set) var cameraInertia = CameraInertia()
    private var fittedScale: CGFloat = 1
    private let world = MapProjection.bounds

    override func didMove(to view: SKView) {
        prepareMap()
    }

    func prepareMap() {
        guard camera == nil else { return }
        if let pendingSessionState { scenario = pendingSessionState.scenario }
        backgroundColor = MapArtwork.ocean
        addChild(MapArtwork.oceanNode(size: world.size))
        addChild(mapCamera)
        camera = mapCamera
        mapCamera.addChild(panel)
        mapCamera.addChild(hoverCard)
        panel.setScale(interfaceScale)
        hoverCard.setScale(interfaceScale)
        configureScaleBar()
        countryNames.zPosition = 2.6
        addChild(countryNames)
        // Arka planda sığdırılan adlar gelince görünürlükleri hemen hesaplansın.
        countryNames.installed = { [weak self] in self?.lastViewport = nil; self?.updateMapDetail() }
        mapLabels.zPosition = 3
        addChild(mapLabels)
        militaryMarkers.zPosition = 4
        addChild(militaryMarkers)
        militaryOrders.zPosition = 2
        addChild(militaryOrders)
        citySieges.zPosition = 3.5
        citySieges.name = "map.citySieges"
        addChild(citySieges)
        // Sis haritanın üstünde, yazı ve işaretlerin altında.
        fog.zPosition = 1.5
        addChild(fog)
        militaryOrders.attachReason(to: mapCamera)
        administrativeLayer.name = "map.administration"
        administrativeLayer.zPosition = 0.5
        addChild(historicalBoundaryLayer)
        modernBoundaryLayer.name = "map.modernBoundaries"
        addChild(modernBoundaryLayer)
        surface.name = "map.surface"
        surface.zPosition = 0
        addChild(surface)
        highlight.strokeColor = MapArtwork.atlasSelection
        highlight.fillColor = .clear
        highlight.glowWidth = 0
        highlight.zPosition = 1
        highlight.lineJoin = .round
        highlight.isAntialiased = false
        cityControlLayer.zPosition = 0.35
        addChild(cityControlLayer)
        cityTargetMark.zPosition = 2.5
        cityTargetMark.strokeColor = MapArtwork.combat
        addChild(cityTargetMark)
        addChild(highlight)
        citySelectionEdge.name = "map.citySelectionEdge"
        citySelectionEdge.zPosition = 1.01
        citySelectionEdge.strokeColor = MapArtwork.atlasSelection.withAlphaComponent(0.58)
        citySelectionEdge.lineCap = .butt
        citySelectionEdge.isAntialiased = false
        addChild(citySelectionEdge)
        cityHover.name = "map.cityHover"
        cityHover.zPosition = 0.75
        cityHover.strokeColor = .clear
        cityHover.fillColor = MapArtwork.atlasSelection.withAlphaComponent(0.06)
        cityHover.lineJoin = .round
        addChild(cityHover)

        do {
            guard let url = Bundle.module.url(forResource: "map_data", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let regions = try JSONDecoder().decode([Region].self, from: Data(contentsOf: url))
            if let history = Bundle.module.url(forResource: "scenario_1877", withExtension: "json") {
                do {
                    let data = try Data(contentsOf: history)
                    let modern = Bundle.module.url(forResource: "economy_2026", withExtension: "json").flatMap {
                        try? JSONDecoder().decode(ModernEconomy.self, from: Data(contentsOf: $0))
                    }
                    historicalMap = HistoricalMap(source: try JSONDecoder().decode(HistoricalMap.Source.self, from: data),
                                                  modern: modern)
                } catch {
                    NSLog("1877 senaryosu yüklenemedi: %@", error.localizedDescription)
                }
            }
            let seamOutlines = regions.compactMap { region -> (Int, String, CGPath)? in
                guard Self.redSeaBorderAreas.contains(region.name),
                      let path = Self.makePath(region.polygons, minimumArea: 0.9) else { return nil }
                return (region.id, region.name, path)
            }
            let repaired = Self.repairRedSeaSeams(seamOutlines)
            countries = regions.compactMap { region in drawCountry(region, outline: repaired[region.id]) }
            configureMapLabels()
            do {
                try loadHistoricalGeography()
            } catch {
                NSLog("1877 coğrafyası yüklenemedi: %@", error.localizedDescription)
            }
            loadModernCities()
            military.onChange = { [weak self] in self?.updateMilitary() }
            activateMilitary()
            loadDetailPaths()
        } catch {
            panel.show(territory: nil, message: "Harita yüklenemedi")
            NSLog("Harita yüklenemedi: %@", error.localizedDescription)
        }
        resizeCamera()
        if let pendingSessionState {
            self.pendingSessionState = nil
            restoreSession(pendingSessionState)
        }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard camera != nil else { return }
        resizeCamera()
    }

    private static func project(_ coordinate: [Double]) -> CGPoint {
        MapProjection.point(longitude: coordinate[0], latitude: coordinate[1])
    }

    private lazy var capitals: [String: MilitaryMap.Capital] = {
        guard let url = Bundle.module.url(forResource: "military_capitals", withExtension: "json") else { return [:] }
        return (try? JSONDecoder().decode([String: MilitaryMap.Capital].self, from: Data(contentsOf: url))) ?? [:]
    }()

    private func activateMilitary() {
        military.activate(scenario) { [self] in
            let available = countries.filter { ($0.historicalArea != nil) == (scenario == .historical) }
            let seeds = available.compactMap { country -> MilitaryMap.Seed? in
                let region = country.region
                guard region.code.map({ !Self.uninhabitedAreas.contains($0) }) ?? true,
                      !region.name.contains("Ice Field") else { return nil }
                let area = country.historicalArea
                let code = region.code == "AUS" && region.name != "Australia" ? nil : region.code
                let key = area?.id ?? code ?? "region-\(region.id)"
                let owner = area?.power ?? key
                let base = baseTerritory(for: country)
                let capital = code.flatMap { capitals[$0] }
                let historicalCapital = area.flatMap { historicalMap.capital(for: $0.power) }
                let seat = historicalCapital?.components(separatedBy: " / ").first
                let city = area?.cities.first { $0.name == seat || (owner == "ottoman" && $0.name == "Dersaadet") }
                let capitalPoint = city.map { Self.project($0.coordinate) } ?? capital?.point
                var candidates: [CGPoint] = []
                if let capitalPoint {
                    candidates.append(capitalPoint)
                    for offset in [0.05, 0.15, 0.4] {
                        candidates += [CGPoint(x: capitalPoint.x + offset, y: capitalPoint.y),
                                       CGPoint(x: capitalPoint.x - offset, y: capitalPoint.y),
                                       CGPoint(x: capitalPoint.x, y: capitalPoint.y + offset),
                                       CGPoint(x: capitalPoint.x, y: capitalPoint.y - offset)]
                    }
                }
                candidates += [Self.project(region.labelCenter ?? region.center),
                               CGPoint(x: country.overviewBounds.midX, y: country.overviewBounds.midY)]
                let center = candidates.first { country.overview.contains($0) }
                    ?? Self.interiorLabelPoint(ring: region.polygons.first?.first?.map(Self.project) ?? [],
                                              country: country.overview)
                    ?? Self.project(region.center)
                let isCapital = area == nil || city != nil || area?.capital == seat
                let estimate = area == nil ? 200_000 : Self.historicalPopulation[key] ?? 1_600_000
                let population = Int(max(0, min(2_000_000_000, region.population ?? Double(estimate))).rounded())
                let income = min(24, 3.1 + Double(max(0, population)) / 6_000_000 + (isCapital ? 2.6 : 0))
                let territory = MilitaryTerritory(id: region.id, name: base.name, owner: owner, ownerName: base.owner,
                                                  center: center, population: max(0, population), income: income,
                                                  terrain: MilitaryMap.terrain(for: key, center: center),
                                                  fort: isCapital ? 2 : 1, isCapital: isCapital)
                return MilitaryMap.Seed(territory: territory, outline: country.overview, key: key)
            }
            return MilitaryMap.theater(era: scenario, seeds: seeds)
        }
    }

    private static let historicalPopulation = [
        "anadolu": 11_000_000, "osmanli-rumeli": 8_000_000, "misir": 6_000_000, "hicaz": 500_000,
        "rusya-avrupa": 80_000_000, "sibirya": 4_000_000, "alman-imparatorlugu": 43_000_000,
        "avusturya-macaristan": 39_000_000, "britanya-irlanda": 33_000_000,
        "britanya-hindistan": 210_000_000, "fransa": 37_000_000, "italya": 28_000_000, "cing": 340_000_000,
        "abd": 46_000_000, "japonya": 35_000_000
    ]
    private static let uninhabitedAreas: Set<String> = ["ATA", "KAS", "HMD", "UMI", "IOT", "SGS", "ATF"]

    private func updateMilitary() {
        guard let engine = military.engine else { fog.clear(); return }
        let key = (ObjectIdentifier(military), engine.theater.era, military.player, engine.state.day,
                   military.mapCommandRevision,
                   [military.selectedArmy ?? -1, -2 - (military.selectedFleet ?? -1)] + military.groupArmies)
        let unitsChanged = militaryOverlayKey.map { $0 != key } ?? true
        if unitsChanged {
            militaryOverlayKey = key
            militaryMarkers.rebuild(using: engine, player: military.player, selected: military.selectedArmy,
                                    group: Set(military.groupArmies), selectedFleet: military.selectedFleet,
                                    dayProgress: clock?.dayProgress ?? 0)
            updateFog(engine)
        }
        if unitsChanged || routeShowsSupply != military.showsSupply {
            routeShowsSupply = military.showsSupply
            militaryOrders.updateRoute(using: engine, player: military.player, selected: military.selectedArmy, showsSupply: military.showsSupply)
        }
        let controls = showsCities ? engine.state.cityOwners ?? [:] : [:]
        let annexed = Self.annexedCities(controls, provinceOwners: engine.state.owners, engine: engine)
        let paint = PoliticalPaint(owners: engine.state.owners, vassals: engine.state.vassals ?? [:], annexed: annexed)
        if paint != PoliticalPaint(owners: paintedOwners, vassals: paintedVassals, annexed: paintedAnnexed) {
            // İlk boyama (açılış, dönem değişimi) hemen yapılır; oyun içindeki değişiklikler arka planda hesaplanır.
            let sameLand = paintedOwners.count == paint.owners.count && paint.owners.keys.allSatisfy { paintedOwners[$0] != nil }
            if !sameLand {
                politicalRequest = nil
                applyPolitical(paint, engine: engine, prepared: nil)
            } else if politicalRequest != paint {
                requestPolitical(paint)
            }
        } else if politicalRequest != nil {
            politicalRequest = nil
        }
        let hatches = controls.filter { annexed[$0.key] == nil }
        if hatches != paintedHatches {
            for id in Set(hatches.keys).union(paintedHatches.keys) where hatches[id] != paintedHatches[id] {
                cityControlNodes.removeValue(forKey: id)?.removeFromParent()
                guard let outline = citiesByID[id], let owner = hatches[id], let color = ownerPalette[owner] else { continue }
                // Geçici el değiştirme: bölge düşene kadar şehir ele geçirenin renginde taranır.
                let fill = OccupationHatch.node(outline: outline.path, bounds: outline.bounds, color: color)
                cityControlNodes[id] = fill
                cityControlLayer.addChild(fill)
            }
            paintedHatches = hatches
        }
        if controls != paintedCityOwners {
            controlledSelectionOutlines.removeAll()
            paintedCityOwners = controls
            if let viewport = lastViewport, showsCities {
                boundaryLayer.updateControl(provinces: paintedOwners, cities: controls, colors: ownerPalette)
                let distance = MapProjection.kilometersPerUnit(at: mapCamera.position) * mapCamera.xScale * MapProjection.scaleBarWidth
                boundaryLayer.layout(viewport: viewport.area, scale: mapCamera.xScale, distance: distance)
            }
        }
        if lastViewport == nil, showsCities {
            boundaryLayer.updateControl(provinces: paintedOwners, cities: controls, colors: ownerPalette)
        }
        let sieges = showsCities ? engine.state.citySieges ?? [:] : [:]
        citySieges.update(sieges.keys.sorted().compactMap { id in
            guard let siege = sieges[id], let outline = citiesByID[id] else { return nil }
            return CitySiegeLayer.Site(city: id, point: outline.city.selectionPoint, outline: outline.path,
                                       attacker: ownerPalette[siege.attacker] ?? MapArtwork.combat,
                                       progress: Int(siege.progress))
        })
        if !military.moving { pendingCityTarget = nil }
        let targetID = military.selectedArmy.flatMap { engine.state.armies[$0]?.cityMarch?.target }
            ?? pendingCityTarget?.city
        let targetPath = targetID.flatMap { citiesByID[$0]?.path }
        if cityTargetMark.path !== targetPath { cityTargetMark.path = targetPath }
        let targetWidth = MapProjection.strokeScale(mapCamera.xScale)
        if cityTargetMark.lineWidth != targetWidth { cityTargetMark.lineWidth = targetWidth }
        updateSelectedTerritory()
        if selectedCountry != nil, let level = lastViewport?.level {
            updateHighlight(level: level)
        }
        updateMapDetail()
    }

    /// Savaş sisi: oyuncunun kendi toprağı, ordularının bulunduğu ve bugün gözlenen vilayetler açık;
    /// daha önce gözlenmiş vilayetler az, hiç gözlenmemiş yerler (sömürgeler dahil) biraz daha kararır.
    private func updateFog(_ engine: MilitaryEngine) {
        guard scenario == .historical, engine.theater.era == .historical, let player = military.player else {
            fog.clear()
            return
        }
        let today = engine.state.day
        let ledger = engine.state.intelligence?[player]
        let present = Set(engine.state.armies.values.filter { $0.owner == player }.map(\.province))
        var levels: [Int: FogOfWarLayer.Level] = [:]
        var areas: [FogOfWarLayer.Area] = []
        for country in countries where country.historicalArea != nil {
            let id = country.region.id
            areas.append(.init(id: id, path: country.overview))
            if engine.state.owners[id] == player || present.contains(id) {
                levels[id] = .visible
            } else if let seen = ledger?.provinces[id] {
                levels[id] = seen.day >= today ? .visible : .stale
            } else {
                levels[id] = .unknown
            }
        }
        fog.update(areas: areas, levels: levels, extras: sceneryFills.map(\.path), synchronous: fogSynchronous)
    }

    nonisolated private static func signedArea(_ points: [CGPoint]) -> CGFloat {
        guard let origin = points.first else { return 0 }
        return zip(points, points.dropFirst()).reduce(0) { area, edge in
            let (a, b) = edge
            return area + (a.x - origin.x) * (b.y - origin.y)
                - (b.x - origin.x) * (a.y - origin.y)
        } / 2
    }

    private func drawCountry(_ region: Region, outline: CGPath?) -> Country? {
        guard let path = outline ?? Self.makePath(region.polygons, minimumArea: 0.9) else { return nil }
        return drawCountry(region, path: path, historicalArea: nil)
    }

    private func drawCountry(_ region: Region, path: CGPath, historicalArea: HistoricalAtlas.Area?) -> Country {
        let node = SKShapeNode(path: path)
        // Retain the vector paths for hit testing and label fitting only.
        node.isHidden = historicalArea != nil
        return Country(region: region, node: node, overview: path,
                       overviewBounds: path.boundingBoxOfPath, historicalArea: historicalArea)
    }

    private func loadHistoricalGeography() throws {
        guard let atlasURL = Bundle.module.url(forResource: "historical_geography_1877", withExtension: "json"),
              let shapesURL = Bundle.module.url(forResource: "historical_shapes_1877", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let decoder = JSONDecoder()
        let atlas = try decoder.decode(HistoricalAtlas.self, from: Data(contentsOf: atlasURL))
        let geometry = try decoder.decode(HistoricalAtlas.Geometry.self, from: Data(contentsOf: shapesURL))
        let cityAtlas = HistoricalCityAtlas.bundled
        let byProvince = Dictionary(grouping: cityAtlas?.cities ?? [], by: \.province)
        historicalTerrain = geometry.terrain.map(HistoricalAtlas.path)

        // The physical shoreline goes through the same border pass everywhere, including neutral terrain.
        historicalShoreline = HistoricalAtlas.path(geometry.shoreline)
        let shoreRings = geometry.shoreline.filter { $0.count >= 3 }
        func ringArea(_ ring: [[Double]]) -> Double {
            var twice = 0.0
            for index in ring.indices {
                let next = ring[(index + 1) % ring.count]
                twice += ring[index][0] * next[1] - next[0] * ring[index][1]
            }
            return abs(twice) / 2 * 16
        }
        // 2 harita birimi² ≈ 0,125 derece² ≈ 1.500 km² altı küçük ada sayılır.
        var major: [[[Double]]] = [], minor: [[[Double]]] = []
        for ring in shoreRings {
            if ringArea(ring) >= 2 { major.append(ring) } else { minor.append(ring) }
        }
        majorCoastTiles = MapBorderGeometry.makeTiles([HistoricalAtlas.path(major)])
        minorCoastTiles = MapBorderGeometry.makeTiles([HistoricalAtlas.path(minor)])
        var periodCities: [(city: HistoricalAtlas.City, capital: Bool)] = []
        for (index, area) in atlas.displayedRegions.enumerated() {
            guard let rings = geometry.regions[area.id], !rings.isEmpty else { continue }
            let path = HistoricalAtlas.path(rings)
            let region = Region(id: 10_000 + index, code: nil, name: area.name, color: nil, ownerId: nil,
                                population: nil, economy: nil, economyYear: nil, troops: 0, polygons: [], center: area.center,
                                labelCenter: nil, labelName: nil)
            let country = drawCountry(region, path: path, historicalArea: area)
            countries.append(country)
            let bounds = path.boundingBoxOfPath
            let anchor = Self.project(area.center)
            let middle = CGPoint(x: bounds.midX, y: bounds.midY)
            mapLabels.addCountry(area.name, anchors: [anchor, middle], area: bounds.width * bounds.height * 0.6,
                                 outline: country.node, scenario: .historical, regionID: region.id,
                                 isRegion: !area.boundary)
            let outlines = (byProvince[area.id] ?? []).map { city in
                let outline = HistoricalAtlas.path(city.rings)
                return CityOutline(city: city, era: .historical, province: region.id, path: outline,
                                   bounds: outline.boundingBoxOfPath)
            }
            for model in outlines {
                let minimum = CityCell(CGPoint(x: model.bounds.minX, y: model.bounds.minY))
                let maximum = CityCell(CGPoint(x: model.bounds.maxX, y: model.bounds.maxY))
                for x in minimum.column...maximum.column {
                    for y in minimum.row...maximum.row {
                        let cell = CityCell(CGPoint(x: Double(x) * 16, y: Double(y) * 16))
                        cityCells[cell, default: []].append(model)
                    }
                }
                citiesByID[model.city.id] = model
                let capital = model.city.name == area.capital || (area.power == "ottoman" && model.city.name == "Dersaadet")
                mapLabels.addCity(model.city.name, at: model.city.selectionPoint,
                                  minimumZoom: capital ? model.city.zoom : max(7, model.city.zoom),
                                  scenario: .historical, isCapital: capital, cityID: model.city.id)
            }
            if cityAtlas == nil { periodCities.append(contentsOf: area.cities.filter { path.contains(Self.project($0.coordinate)) }
                .map { ($0, $0.name == area.capital || (area.power == "ottoman" && $0.name == "Dersaadet")) }) }
        }
        for (city, capital) in periodCities {
            mapLabels.addCity(city.name, at: Self.project(city.coordinate), minimumZoom: city.zoom,
                              scenario: .historical, isCapital: capital)
        }
        let legacy = MapBorderGeometry.uniqueCityLinework((geometry.internalLines ?? []).map { $0.map(Self.project) })
        let outlines = countries.filter { $0.historicalArea != nil }
        let sharedProvinces = MapBorderGeometry.makeTiles(outlines.map(\.overview), sharedOnly: true)
        // The atlas city's shared outlines supersede the schematic subdivisions.
        // Keep actual gameplay province boundaries in their own stroke layer.
        let administrativePaths = sharedProvinces.map(\.path) + (cityAtlas == nil ? [legacy] : [])
        historicalAdministrativeTiles = MapBorderGeometry.makeTiles(administrativePaths)
        if let cityAtlas {
            cityEras.insert(.historical)
            let idByKey = Dictionary(uniqueKeysWithValues: outlines.compactMap { country in
                country.historicalArea.map { ($0.id, country.region.id) }
            })
            var strokes: [Int: [HistoricalBoundaryLayer.Seam]] = [:]
            for (province, lines) in cityAtlas.internalLinesByProvince {
                guard let id = idByKey[province], let pairs = cityAtlas.lineCitiesByProvince[province] else { continue }
                var paths: [[String]: CGMutablePath] = [:]
                for (line, cities) in zip(lines, pairs) {
                    let path = paths[cities] ?? CGMutablePath()
                    path.addLines(between: line.map(Self.project))
                    paths[cities] = path
                }
                strokes[id] = paths.keys.sorted { $0.lexicographicallyPrecedes($1) }.map {
                    .init(cities: $0, path: paths[$0]!)
                }
            }
            historicalBoundaryLayer.installCities(strokes)
            historicalBoundaryLayer.installShades(Self.cityShades(citiesByID.values.map { ($0.city.id, $0.path, $0.province) },
                                                                  seams: strokes.values.flatMap { $0 }))
        }
        loadRivers()
        loadScenery()
        mapLabels.addGeographyLabels()
    }

    /// 2026 şehir bölgeleri (iller): ülkelerin içinde, 1877 ile aynı seçim, sınır ve kuşatma katmanlarıyla.
    private func loadModernCities() {
        guard let atlas = HistoricalCityAtlas.modern else { return }
        var idByKey: [String: Int] = [:]
        for country in countries where country.historicalArea == nil {
            let region = country.region
            let code = region.code == "AUS" && region.name != "Australia" ? nil : region.code
            idByKey[code ?? "region-\(region.id)"] = region.id
        }
        var models: [CityOutline] = []
        for city in atlas.cities {
            guard let province = idByKey[city.province] else { continue }
            let outline = HistoricalAtlas.path(city.rings)
            let model = CityOutline(city: city, era: .modern, province: province, path: outline,
                                    bounds: outline.boundingBoxOfPath)
            models.append(model)
            let minimum = CityCell(CGPoint(x: model.bounds.minX, y: model.bounds.minY))
            let maximum = CityCell(CGPoint(x: model.bounds.maxX, y: model.bounds.maxY))
            for x in minimum.column...maximum.column {
                for y in minimum.row...maximum.row {
                    cityCells[CityCell(CGPoint(x: Double(x) * 16, y: Double(y) * 16)), default: []].append(model)
                }
            }
            citiesByID[city.id] = model
        }
        // Başkent: ülkenin başkent noktasını içeren il.
        let capitalIDs = Set(models.filter { model in
            capitals[model.city.province].map { model.path.contains($0.point, using: .evenOdd) } ?? false
        }.map(\.city.id))
        for model in models {
            let capital = capitalIDs.contains(model.city.id)
            mapLabels.addCity(model.city.name, at: model.city.selectionPoint,
                              minimumZoom: capital ? model.city.zoom : max(7, model.city.zoom),
                              scenario: .modern, isCapital: capital, cityID: model.city.id)
        }
        var strokes: [Int: [HistoricalBoundaryLayer.Seam]] = [:]
        for (province, lines) in atlas.internalLinesByProvince {
            guard let id = idByKey[province], let pairs = atlas.lineCitiesByProvince[province] else { continue }
            var paths: [[String]: CGMutablePath] = [:]
            for (line, cities) in zip(lines, pairs) {
                let path = paths[cities] ?? CGMutablePath()
                path.addLines(between: line.map(Self.project))
                paths[cities] = path
            }
            strokes[id] = paths.keys.sorted { $0.lexicographicallyPrecedes($1) }.map { .init(cities: $0, path: paths[$0]!) }
        }
        modernBoundaryLayer.installCities(strokes)
        modernBoundaryLayer.installShades(Self.cityShades(models.map { ($0.city.id, $0.path, $0.province) },
                                                          seams: strokes.values.flatMap { $0 }))
        cityEras.insert(.modern)
    }

    private func loadScenery() {
        struct Territory: Decodable {
            let name: String, group: String, rings: [[[Double]]]
            let label: [Double]?, color: String?, owner: String?
        }
        guard let url = Bundle.module.url(forResource: "scenery_1877", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let territories = try? JSONDecoder().decode([Territory].self, from: data) else { return }
        sceneryFills = territories.map { territory in
            // Boşluk dolgusu sahibinin rengini aynen alır; oynanmayan devletler biraz solgun görünür.
            (HistoricalAtlas.path(territory.rings),
             territory.color.flatMap { MapArtwork.atlasColor($0).map(MapArtwork.atlasTone) } ?? MapArtwork.sceneryColor(territory.group))
        }
        sceneryTiles = MapBorderGeometry.makeTiles(zip(territories, sceneryFills).filter { $0.0.color == nil }.map { $0.1.path })
        fillerPaths = Dictionary(grouping: territories.indices.filter { territories[$0].owner != nil }) { territories[$0].owner! }
            .mapValues { $0.map { sceneryFills[$0].path } }
        for (territory, fill) in zip(territories, sceneryFills) {
            guard let label = territory.label, !territory.name.isEmpty else { continue }
            let bounds = fill.path.boundingBoxOfPath
            mapLabels.addCountry(territory.name, anchors: [Self.project(label)],
                                 area: bounds.width * bounds.height * 0.6, outline: SKShapeNode(path: fill.path),
                                 scenario: .historical, isRegion: true, owner: "scenery:\(territory.name)")
            sceneryNames.append((territory.name, fill.path))
        }
    }

    // Komşu şehirler farklı ton alır (harita boyama), böylece sınır çizgisi olmadan da seçilirler.
    private static func cityShades(_ cities: [(String, CGPath, Int)],
                                   seams: [HistoricalBoundaryLayer.Seam]) -> [(path: CGPath, tone: Int, province: Int)] {
        var neighbors: [String: Set<String>] = [:]
        for seam in seams where seam.cities.count == 2 {
            neighbors[seam.cities[0], default: []].insert(seam.cities[1])
            neighbors[seam.cities[1], default: []].insert(seam.cities[0])
        }
        var tones: [String: Int] = [:]
        return cities.sorted { $0.0 < $1.0 }.map { id, path, province in
            let used = Set((neighbors[id] ?? []).compactMap { tones[$0] })
            let start = id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
            let tone = (0..<5).map { ($0 + start) % 5 }.first { !used.contains($0) } ?? start % 5
            tones[id] = tone
            return (path, tone, province)
        }
    }

    private func loadRivers() {
        struct Rivers: Decodable { let rivers: [[[Double]]] }
        guard let url = Bundle.module.url(forResource: "rivers_1877", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(Rivers.self, from: data) else { return }
        riverTiles = MapBorderGeometry.makeTiles(file.rivers.map { line in
            let path = CGMutablePath()
            path.addLines(between: line.map(Self.project))
            return path as CGPath
        })
    }

    private static func detailPath(for name: String, path: CGPath) -> DetailPath {
        DetailPath(name: name, path: path, bounds: path.boundingBoxOfPath)
    }

    private func configureMapLabels() {
        let labelRegions = countries.map { country -> (country: Country, ring: [CGPoint], area: CGFloat) in
            let exteriorRings = country.region.polygons.compactMap(\.first)
            let projectedRings = exteriorRings.map { $0.map(Self.project) }
            let mainRing = projectedRings.max { abs(Self.signedArea($0)) < abs(Self.signedArea($1)) } ?? []
            return (country: country, ring: mainRing, area: abs(Self.signedArea(mainRing)))
        }
        let countriesBySize = labelRegions.sorted {
            if $0.area != $1.area { return $0.area > $1.area }
            return $0.country.region.id < $1.country.region.id
        }
        for (country, ring, area) in countriesBySize {
            let region = country.region
            let point = Self.project(region.labelCenter ?? region.center)
            var anchors = [point]
            if let interior = Self.interiorLabelPoint(ring: ring, country: country.overview), interior != point {
                anchors.append(interior)
            }
            let name = region.labelName ?? region.name
            mapLabels.addCountry(name, anchors: anchors, area: area, outline: country.node, scenario: .modern, regionID: region.id)
        }
        mapLabels.addCities(capitals: Array(capitals.values))
        mapLabels.addWaterLabels()
    }

    nonisolated private static func interiorLabelPoint(ring: [CGPoint], country: CGPath) -> CGPoint? {
        guard ring.count >= 4 else { return nil }
        let main = CGMutablePath()
        main.addLines(between: ring)
        main.closeSubpath()
        let bounds = main.boundingBoxOfPath
        var safest: CGPoint?
        var bestClearance: CGFloat = -1
        for row in 1...7 {
            for column in 1...7 {
                let point = CGPoint(x: bounds.minX + bounds.width * CGFloat(column) / 8,
                                    y: bounds.minY + bounds.height * CGFloat(row) / 8)
                guard main.contains(point), country.contains(point) else { continue }
                var clearance = CGFloat.infinity
                for (start, end) in zip(ring, ring.dropFirst()) {
                    let dx = end.x - start.x
                    let dy = end.y - start.y
                    let lengthSquared = dx * dx + dy * dy
                    guard lengthSquared > 0 else { continue }
                    let ratio = min(1, max(0, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
                    let x = point.x - start.x - ratio * dx
                    let y = point.y - start.y - ratio * dy
                    clearance = min(clearance, x * x + y * y)
                    if clearance <= bestClearance { break }
                }
                if clearance > bestClearance {
                    safest = point
                    bestClearance = clearance
                }
            }
        }
        return safest
    }

    private static func makePath(_ coordinates: [[[[Double]]]], minimumArea: CGFloat) -> CGPath? {
        let polygons = coordinates.compactMap { polygon -> (rings: [[CGPoint]], area: CGFloat)? in
            let rings = polygon.map { $0.map(project) }
            guard let outer = rings.first else { return nil }
            return (rings, abs(signedArea(outer)))
        }
        guard let largest = polygons.indices.max(by: { polygons[$0].area < polygons[$1].area }) else {
            return nil
        }

        let path = CGMutablePath()
        for (index, polygon) in polygons.enumerated() where index == largest || polygon.area >= minimumArea {
            for (ringIndex, ring) in polygon.rings.enumerated() {
                // Opposite winding lets SpriteKit render holes with the nonzero fill rule.
                let points = (signedArea(ring) > 0) == (ringIndex == 0) ? ring : Array(ring.reversed())
                guard points.count >= 4 else { continue }
                path.addLines(between: points)
                path.closeSubpath()
            }
        }
        return path.copy()
    }

    private static let redSeaBorderAreas: Set<String> = ["Egypt", "Sudan", "Bir Tawil"]

    static func repairRedSeaSeams(_ outlines: [(Int, String, CGPath)]) -> [Int: CGPath] {
        let scope = CGPath(rect: CGRect(x: 33.9 * 4, y: 21.9 * 4, width: 1.2 * 4, height: 0.9 * 4),
                           transform: nil)
        let local = outlines.filter { redSeaBorderAreas.contains($0.1) }.map {
            ($0.0, $0.2, $0.2.intersection(scope, using: .winding))
        }
        let coverage = CGMutablePath()
        for (_, _, path) in local { coverage.addPath(path) }
        let paths = Dictionary(uniqueKeysWithValues: local.map { ($0.0, $0.1) })
        var repairs: [Int: CGPath] = [:]
        for ring in MapBorderGeometry.rings(in: coverage.normalized(using: .winding)) {
            let area = signedArea(ring)
            // Only repair enclosed slivers in the inland border. Water and open neutral areas retain their shape.
            guard area < 0, abs(area) < 0.032 else { continue }
            let sliver = CGMutablePath()
            sliver.addLines(between: Array(ring.reversed()))
            sliver.closeSubpath()
            let band = sliver.copy(strokingWithWidth: 0.004, lineCap: .butt, lineJoin: .round, miterLimit: 2)
            let contacts = local.map { entry in
                let contact = entry.2.lineIntersection(band, using: .winding)
                return (entry.0, MapBorderGeometry.lineLength(contact))
            }
            guard let owner = contacts.max(by: { $0.1 < $1.1 }), owner.1 > 0.004,
                  let outline = repairs[owner.0] ?? paths[owner.0] else { continue }
            repairs[owner.0] = outline.union(sliver, using: .winding)
        }
        return repairs
    }

    private func loadDetailPaths() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for (index, detail) in Self.detailLevels.enumerated() {
                do {
                    guard let url = Bundle.module.url(forResource: detail.resource, withExtension: "json") else {
                        throw CocoaError(.fileNoSuchFile)
                    }
                    let regions = try JSONDecoder().decode([DetailRegion].self, from: Data(contentsOf: url))
                    var paths: [Int: DetailPath] = [:]
                    for region in regions {
                        guard let path = Self.makePath(region.polygons, minimumArea: detail.minimumArea) else { continue }
                        paths[region.id] = Self.detailPath(for: region.name, path: path)
                    }
                    let repaired = Self.repairRedSeaSeams(paths.sorted { $0.key < $1.key }.map {
                        ($0.key, $0.value.name, $0.value.path)
                    })
                    for (id, outline) in repaired {
                        if let part = paths[id] { paths[id] = Self.detailPath(for: part.name, path: outline) }
                    }
                    let loadedPaths = paths
                    DispatchQueue.main.async { [weak self] in
                        self?.detailPaths[index + 1] = loadedPaths
                        self?.updateMapDetail()
                    }
                } catch {
                    NSLog("Harita ayrıntıları yüklenemedi (%@): %@", detail.resource, error.localizedDescription)
                }
            }
        }
    }

    private func loadGlobalBoundaries() {
        guard !globalBoundariesRequested, !importedBoundaries else { return }
        globalBoundariesRequested = true
        let source = URL(string: "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/geojson/ne_10m_admin_1_states_provinces_lines.geojson")!
        let cacheFolder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("OttomanMap", isDirectory: true)
        let cache = cacheFolder?.appendingPathComponent("natural-earth-5.1.2-admin1-lines.geojson")

        func decodeTiles(_ data: Data) -> [MapBorderGeometry.Tile] {
            guard let collection = try? JSONDecoder().decode(AdministrativeLinework.self, from: data),
                  collection.type == "FeatureCollection" else { return [] }
            let path = CGMutablePath()
            for feature in collection.features {
                for line in feature.geometry?.lines ?? [] where line.count >= 2 {
                    guard line.allSatisfy({ $0.count >= 2 && abs($0[0]) <= 180 && abs($0[1]) <= 90 }) else { continue }
                    path.addLines(between: line.map(Self.project))
                }
            }
            return MapBorderGeometry.makeTiles([path])
        }

        func install(_ tiles: [MapBorderGeometry.Tile]) {
            DispatchQueue.main.async { [weak self] in
                guard let self, !importedBoundaries else { return }
                if tiles.isEmpty {
                    NSLog("Dünya idari sınırları yüklenemedi.")
                    return
                }
                modernAdministrativeTiles = tiles
                displayedAdministrativeLevel = nil
                lastViewport = nil
                updateMapDetail()
            }
        }

        DispatchQueue.global(qos: .utility).async {
            if let cache, let data = try? Data(contentsOf: cache) {
                let tiles = decodeTiles(data)
                if !tiles.isEmpty {
                    install(tiles)
                    return
                }
            }
            let request = URLRequest(url: source, timeoutInterval: 25)
            URLSession.shared.dataTask(with: request) { data, response, _ in
                guard let data, (response as? HTTPURLResponse)?.statusCode == 200 else {
                    install([])
                    return
                }
                let tiles = decodeTiles(data)
                if !tiles.isEmpty, let cache, let cacheFolder {
                    try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
                    try? data.write(to: cache, options: .atomic)
                }
                install(tiles)
            }.resume()
        }
    }

    func loadAdministrativeBoundaries(from url: URL, completion: @escaping (Int) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let collection = try JSONDecoder().decode(AdministrativeBoundaries.self, from: data)
                guard collection.type == "FeatureCollection" else {
                    DispatchQueue.main.async { completion(0) }
                    return
                }
                let divisions = collection.features.compactMap { feature -> (String, CGPath, [CGPoint], CGFloat)? in
                    guard let polygons = feature.geometry?.polygons,
                          polygons.allSatisfy({ polygon in
                              polygon.allSatisfy { ring in
                                  ring.count >= 4 && ring.allSatisfy { point in
                                      point.count >= 2 && abs(point[0]) <= 180 && abs(point[1]) <= 90
                                  }
                              }
                          }),
                          let path = Self.makePath(polygons, minimumArea: 0.001),
                          let name = feature.properties?.displayName, !name.isEmpty else { return nil }
                    let rings = polygons.compactMap(\.first).map { $0.map(Self.project) }
                    guard let main = rings.max(by: { abs(Self.signedArea($0)) < abs(Self.signedArea($1)) }) else { return nil }
                    let preferred = feature.properties?.labelCoordinate.map(Self.project)
                    var anchors = preferred.map { [$0] } ?? []
                    if let interior = Self.interiorLabelPoint(ring: main, country: path) { anchors.append(interior) }
                    return (name, path, anchors, abs(Self.signedArea(main)))
                }
                let tiles = MapBorderGeometry.makeTiles(divisions.map { $0.1 }, sharedOnly: true)
                DispatchQueue.main.async { [weak self] in
                    if !divisions.isEmpty { self?.showAdministrativeBoundaries(divisions, tiles: tiles) }
                    completion(divisions.count)
                }
            } catch {
                NSLog("İdari sınır verisi yüklenemedi: %@", error.localizedDescription)
                DispatchQueue.main.async { completion(0) }
            }
        }
    }

    private func showAdministrativeBoundaries(_ divisions: [(String, CGPath, [CGPoint], CGFloat)],
                                              tiles: [MapBorderGeometry.Tile]) {
        importedBoundaries = true
        mapLabels.removeSubdivisions()
        for (name, path, anchors, area) in divisions.sorted(by: { $0.3 > $1.3 }) {
            mapLabels.addSubdivision(name, anchors: anchors, area: area, outline: SKShapeNode(path: path))
        }
        modernAdministrativeTiles = tiles
        displayedAdministrativeLevel = nil
        lastViewport = nil
        updateMapDetail()
    }

    private func installBorders(_ tiles: [MapBorderGeometry.Tile], in layer: SKNode,
                                color: NSColor) -> [(node: SKShapeNode, bounds: CGRect)] {
        layer.removeAllChildren()
        return tiles.map { tile in
            let node = SKShapeNode(path: tile.path)
            node.fillColor = .clear
            node.strokeColor = color
            node.glowWidth = 0
            node.isAntialiased = false
            node.lineJoin = .round
            node.lineCap = .butt
            layer.addChild(node)
            return (node, tile.bounds)
        }
    }

    private func updateBorders(_ borders: [(node: SKShapeNode, bounds: CGRect)],
                               in viewport: CGRect, width: CGFloat) {
        let padded = viewport.insetBy(dx: -width, dy: -width)
        for (node, bounds) in borders {
            node.isHidden = !padded.intersects(bounds.insetBy(dx: -width, dy: -width))
            if !node.isHidden, node.lineWidth != width { node.lineWidth = width }
        }
    }

    private func politicalMap(at level: Int) -> MapBorderGeometry.PoliticalMap {
        if let cached = politicalGeometry[level] { return cached }
        let land = politicalTerritories(at: level, owners: paintedOwners)
        let map = MapBorderGeometry.politicalMap(land, shoreline: level == -1 ? historicalShoreline : nil, cache: mergeCache)
        politicalGeometry[level] = map
        return map
    }

    private func politicalTerritories(at level: Int, owners: [Int: String]) -> [MapBorderGeometry.Territory] {
        let isHistorical = level == -1
        return countries.compactMap { country -> MapBorderGeometry.Territory? in
            guard (country.historicalArea != nil) == isHistorical else { return nil }
            let id = country.region.id
            let detail = detailPaths[level]?[id]
            return MapBorderGeometry.Territory(
                owner: owners[id] ?? "region-\(id)",
                outline: detail?.name == country.region.name ? detail?.path ?? country.overview : country.overview,
                showsBorder: (country.historicalArea?.boundary ?? true)
                    || military.engine?.theater.territories[id]?.owner != owners[id]
            )
        }
    }

    /// Sahiplik (fetih, barış, tabi devlet) değişince ülke şekilleri ve sınırlar arka planda yeniden hesaplanır.
    /// Bu hesap ana iş parçacığında saniyeler sürüp oyunu donduruyordu; şimdi harita eski haliyle akmaya devam eder,
    /// yeni sınırlar hazır olunca tek seferde boyanır.
    private struct PoliticalPaint: Equatable {
        let owners: [Int: String]
        let vassals: [String: String]
        let annexed: [String: String]
    }
    private let mergeCache = MapBorderGeometry.MergeCache()
    private var politicalRequest: PoliticalPaint?
    private static let politicalQueue = DispatchQueue(label: "map.political", qos: .userInitiated)

    /// Aynı anda tek hesap çalışır. Hesap sürerken gelen değişiklikler birikmez: yalnız en sonuncusu,
    /// eldeki hesap bitince başlar. Biten hesap, daha yenisi beklese bile uygulanır (art arda fetihlerde
    /// harita hiç güncellenmeden kalmasın).
    private var politicalInFlight = false

    private func requestPolitical(_ paint: PoliticalPaint) {
        politicalRequest = paint
        if !politicalInFlight { startPolitical(paint) }
    }

    private func startPolitical(_ paint: PoliticalPaint) {
        politicalInFlight = true
        let level = scenario == .historical ? -1 : (lastViewport?.level ?? 0)
        let land = politicalTerritories(at: level, owners: paint.owners)
        let shoreline = level == -1 ? historicalShoreline : nil
        let provinceSource = level == -1 ? historicalAdministrativeTiles : []
        let fillers = fillerPaths
        let cache = mergeCache
        let era = scenario
        let labelFallbacks = military.engine.map { engine in
            politicalLabelGroups(paint.owners, engine: engine).compactMapValues { $0.first?.overview }
        } ?? [:]
        Self.politicalQueue.async { [weak self] in
            let map = MapBorderGeometry.politicalMap(land, shoreline: shoreline, cache: cache)
            let provinces = MapBorderGeometry.prioritizedProvinceLines(provinceSource, behind: map.tiles)
            var placements: [String: LabelPlacement] = [:]
            for (owner, fallback) in labelFallbacks {
                placements[owner] = Self.labelPlacement(for: map.merged[owner] ?? fallback)
            }
            // Boşluk dolguları da burada birleştirilir; boyama planı ana iş parçacığında hazırını alır.
            for (owner, outline) in map.merged {
                guard let extra = fillers[owner] else { continue }
                _ = cache.filled(owner, base: outline) { Self.addingFillers(extra, to: outline) }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                politicalInFlight = false
                if politicalRequest == paint { politicalRequest = nil }
                let sameLand = scenario == era && paintedOwners.count == paint.owners.count
                    && paint.owners.keys.allSatisfy { self.paintedOwners[$0] != nil }
                if let engine = military.engine, sameLand,
                   paint != PoliticalPaint(owners: paintedOwners, vassals: paintedVassals, annexed: paintedAnnexed) {
                    applyPolitical(paint, engine: engine, prepared: (level, map, provinces, placements))
                }
                if let next = politicalRequest { startPolitical(next) }
                updateMilitary()
            }
        }
    }

    private func applyPolitical(_ paint: PoliticalPaint, engine: MilitaryEngine,
                                prepared: (level: Int, map: MapBorderGeometry.PoliticalMap, provinces: [MapBorderGeometry.Tile],
                                           placements: [String: LabelPlacement])?) {
        #if DEBUG
        baselinePoliticalApplies += 1
        #endif
        // Değişen yerler: sahibi değişen vilayetler, metbuu değişen tabi devletlerin bütün toprağı, barışla el
        // değiştiren şehirler ve ilgili sahiplerin boşluk dolguları. Haritanın geri kalanı yeniden çizilmez.
        var dirty: [CGRect] = []
        if prepared != nil, !paintedOwners.isEmpty {
            let bounds = Dictionary(countries.filter { ($0.historicalArea != nil) == (scenario == .historical) }
                .map { ($0.region.id, $0.overviewBounds) }, uniquingKeysWith: { $0.union($1) })
            var owners: Set<String> = []
            for id in Set(paint.owners.keys).union(paintedOwners.keys) where paint.owners[id] != paintedOwners[id] {
                if let box = bounds[id] { dirty.append(box) }
                if let old = paintedOwners[id] { owners.insert(old) }
                if let new = paint.owners[id] { owners.insert(new) }
            }
            for vassal in Set(paint.vassals.keys).union(paintedVassals.keys) where paint.vassals[vassal] != paintedVassals[vassal] {
                dirty += paint.owners.filter { $0.value == vassal }.compactMap { bounds[$0.key] }
            }
            for city in Set(paint.annexed.keys).union(paintedAnnexed.keys) where paint.annexed[city] != paintedAnnexed[city] {
                if let outline = citiesByID[city] { dirty.append(outline.bounds) }
                if let owner = paint.annexed[city] ?? paintedAnnexed[city] { owners.insert(owner) }
            }
            for owner in owners { dirty += (fillerPaths[owner] ?? []).map(\.boundingBoxOfPath) }
        }
        paintedAnnexed = paint.annexed
        controlledSelectionOutlines.removeAll()
        paintedOwners = paint.owners
        politicalGeometry.removeAll()
        if let prepared { politicalGeometry[prepared.level] = prepared.map }
        renderPlans.removeAll()
        if dirty.isEmpty { surface.reset() } else { surface.invalidate(dirty) }
        displayedAdministrativeLevel = nil
        administrativeLayer.removeAllChildren()
        administrativeBorders.removeAll()
        lastViewport = nil
        updateOwnerPalette(engine, vassals: paint.vassals)
        if scenario == .historical {
            let provinces = prepared.flatMap { $0.level == -1 ? $0.provinces : nil }
                ?? MapBorderGeometry.prioritizedProvinceLines(historicalAdministrativeTiles, behind: politicalMap(at: -1).tiles)
            let colors = countries.filter { $0.historicalArea != nil }.reduce(into: [Int: NSColor]()) { result, area in
                let id = area.region.id
                result[id] = paintedOwners[id].flatMap { ownerPalette[$0] } ?? baseTerritory(for: area).color
            }
            historicalBoundaryLayer.updateProvinces(provinces, colors: colors)
        }
        updateScenarioColors()
        updatePoliticalLabels(engine, placements: prepared?.placements)
        countryNamesStale = true
    }

    private func updateOwnerPalette(_ engine: MilitaryEngine, vassals: [String: String]) {
        ownerPalette.removeAll(keepingCapacity: true)
        let originals = countries.filter { engine.theater.territories[$0.region.id] != nil }
        let byPower = Dictionary(grouping: originals) { engine.theater.territories[$0.region.id]?.owner ?? "" }
        for (owner, land) in byPower {
            let homeland = land.max {
                let firstCapital = engine.theater.territories[$0.region.id]?.isCapital == true
                let secondCapital = engine.theater.territories[$1.region.id]?.isCapital == true
                if firstCapital != secondCapital { return secondCapital }
                return $0.overviewBounds.width * $0.overviewBounds.height
                    < $1.overviewBounds.width * $1.overviewBounds.height
            }
            if let homeland { ownerPalette[owner] = baseTerritory(for: homeland).color }
        }
        // Tabi devletler metbuunun rengine yaklaşır: aynı aileden olduğu haritadan okunur.
        paintedVassals = vassals
        for (vassal, overlord) in paintedVassals {
            guard let own = ownerPalette[vassal]?.usingColorSpace(.sRGB),
                  let lord = ownerPalette[overlord]?.usingColorSpace(.sRGB) else { continue }
            ownerPalette[vassal] = own.blended(withFraction: 0.62, of: lord) ?? own
        }
    }

    /// Her sahibin topraklarını birleştirip adını en geniş gövde(ler)ine kıvrık yazar.
    private func rebuildCountryNames() {
        let areas = countries.filter { $0.historicalArea != nil }
        let byOwner = Dictionary(grouping: areas) { paintedOwners[$0.region.id] ?? $0.historicalArea?.power ?? "" }
        var labels: [CountryNameLayer.Label] = []
        var cache: [String: (signature: String, labels: [CountryNameLayer.Label])] = [:]
        for owner in byOwner.keys.sorted() {
            guard let land = byOwner[owner], let first = land.first else { continue }
            let engineName = military.engine?.ownerName(owner)
            guard let name = (engineName != owner ? engineName : nil) ?? historicalMap.powerName(owner) else { continue }
            let signature = name + "|" + land.map { String($0.region.id) }.sorted().joined(separator: ",")
            if let saved = countryNameCache[owner], saved.signature == signature {
                labels += saved.labels
                cache[owner] = saved
                continue
            }
            let before = labels.count
            defer { cache[owner] = (signature, Array(labels[before...])) }
            // Birleşik şekil sınır hesabından hazır gelir; yoksa (tek parça vb.) burada birleştirilir.
            let union = politicalGeometry[-1]?.merged[owner] ?? land.dropFirst().reduce(first.overview) { $0.union($1.overview) }
            let rings = MapBorderGeometry.rings(in: union)
                .map { (ring: $0, area: abs(Self.signedArea($0))) }
                .sorted { $0.area > $1.area }
            guard let largest = rings.first?.area, largest > 0 else { continue }
            // Ayrı büyük parçalar (ör. sömürgeler) da adını taşır; en çok üç parça.
            for part in rings.prefix(3) where part.area >= largest * 0.3 {
                let ring = CGMutablePath()
                ring.addLines(between: part.ring)
                ring.closeSubpath()
                let covers = Set(land.filter { country in
                    country.historicalArea.map { ring.contains(Self.project($0.center)) } ?? false
                }.map(\.region.id))
                labels.append(.init(name: name, owner: owner, ring: part.ring, covers: covers))
            }
        }
        for (name, path) in sceneryNames {
            if let saved = countryNameCache["scenery:\(name)"] {
                labels += saved.labels
                cache["scenery:\(name)"] = saved
                continue
            }
            let before = labels.count
            defer { cache["scenery:\(name)"] = ("", Array(labels[before...])) }
            guard let ring = MapBorderGeometry.rings(in: path).max(by: { abs(Self.signedArea($0)) < abs(Self.signedArea($1)) })
            else { continue }
            labels.append(.init(name: name, owner: "scenery:\(name)", ring: ring, covers: []))
        }
        countryNameCache = cache
        countryNames.replace(labels)
    }

    /// Ad etiketinin yeri: ana kara parçasının içinde en geniş boşluk ve parçanın ortası.
    private struct LabelPlacement {
        let anchors: [CGPoint]
        let area: CGFloat
    }

    nonisolated private static func labelPlacement(for outline: CGPath) -> LabelPlacement? {
        guard let mainland = MapBorderGeometry.rings(in: outline).max(by: {
            abs(signedArea($0)) < abs(signedArea($1))
        }) else { return nil }
        let ringPath = CGMutablePath()
        ringPath.addLines(between: mainland)
        ringPath.closeSubpath()
        let bounds = ringPath.boundingBoxOfPath
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        let interior = interiorLabelPoint(ring: mainland, country: outline)
        return LabelPlacement(anchors: [interior, middle].compactMap { $0 }, area: abs(signedArea(mainland)))
    }

    /// Toprağı ilk halinden farklı olan sahipler ve onların ilk ülke parçası (birleşik şekil yoksa kullanılır).
    private func politicalLabelGroups(_ owners: [Int: String], engine: MilitaryEngine) -> [String: [Country]] {
        var affected: Set<String> = []
        for (id, owner) in owners {
            if let original = engine.theater.territories[id]?.owner, original != owner {
                affected.insert(original)
                affected.insert(owner)
            }
        }
        return Dictionary(grouping: countries.filter {
            guard let owner = owners[$0.region.id] else { return false }
            return affected.contains(owner)
        }, by: { owners[$0.region.id] ?? "" })
    }

    private func updatePoliticalLabels(_ engine: MilitaryEngine, placements: [String: LabelPlacement]? = nil) {
        let groups = politicalLabelGroups(paintedOwners, engine: engine)
        mapLabels.replacePoliticalLabels(suppressing: Set(groups.values.flatMap { $0.map(\.region.id) }))
        guard !groups.isEmpty else { return }
        let overview = politicalMap(at: scenario == .historical ? -1 : 0)
        for owner in groups.keys.sorted() {
            guard let regions = groups[owner], let fallback = regions.first else { continue }
            let outline = overview.merged[owner] ?? fallback.overview
            guard let placement = placements?[owner] ?? Self.labelPlacement(for: outline) else { continue }
            mapLabels.addCountry(engine.ownerName(owner), anchors: placement.anchors, area: placement.area,
                                 outline: SKShapeNode(path: outline), scenario: scenario, isMerged: true, owner: owner)
        }
    }

    /// Küçük haritadaki görünüm çerçevesi saniyede en çok 10 kez yayınlanır: her yakınlaştırma karesinde
    /// SwiftUI'nin yeniden yerleşim yapması kare düşürüyordu. Son konum bir sonraki fırsatta mutlaka yazılır.
    private static let navigationInterval: TimeInterval = 0.1
    private var pendingNavigationViewport: CGRect?
    private var lastNavigationPublish: TimeInterval = -.infinity

    private func publishNavigation(_ viewport: CGRect) {
        guard navigation.viewport != viewport else { pendingNavigationViewport = nil; return }
        let now = CACurrentMediaTime()
        if lastFrameTime == nil || now - lastNavigationPublish >= Self.navigationInterval {
            lastNavigationPublish = now
            pendingNavigationViewport = nil
            navigation.viewport = viewport
        } else {
            pendingNavigationViewport = viewport
        }
    }

    private func updateMapDetail() {
        cameraLayoutPending = false
        let zoom = fittedScale / mapCamera.xScale
        let modernLevel = Self.detailLevels.indices.last {
            zoom >= Self.detailLevels[$0].zoom && detailPaths[$0 + 1] != nil
        }.map { $0 + 1 } ?? 0
        let width = size.width * mapCamera.xScale
        let height = size.height * mapCamera.yScale
        let viewport = CGRect(x: mapCamera.position.x - width / 2, y: mapCamera.position.y - height / 2,
                              width: width, height: height)
        publishNavigation(viewport)
        let isHistorical = scenario == .historical
        let level = isHistorical ? -1 : modernLevel
        let cameraState = ViewportState(area: viewport, scale: mapCamera.xScale, zoom: zoom, level: level)
        let kilometersPerPoint = MapProjection.kilometersPerUnit(at: mapCamera.position) * mapCamera.xScale
        let scaleDistance = kilometersPerPoint * MapProjection.scaleBarWidth
        let detailOpacity = MapProjection.detailOpacity(for: scaleDistance)
        updateCitySelectionMode(distance: scaleDistance)
        let cameraChanged = cameraState != lastViewport
        if !cameraChanged {
            refreshOverlays(in: cameraState, detailOpacity: detailOpacity, distance: scaleDistance, cameraChanged: false)
            return
        }
        lastViewport = cameraState
        let bufferedViewport = viewport.insetBy(dx: -width * 0.1, dy: -height * 0.1)
        surface.layout(plan: renderPlan(at: level), level: level, viewport: viewport, scale: mapCamera.xScale,
                       reliefCloseness: MapProjection.reliefOpacity(for: scaleDistance))
        let idleLayer = isHistorical ? modernBoundaryLayer : historicalBoundaryLayer
        if !idleLayer.isHidden { idleLayer.isHidden = true }
        if showsCities {
            // 2026'da il çizgilerini şehir katmanı çizer; indirilen eski il çizgileri gerekmez.
            if administrativeLayer.parent != nil { administrativeLayer.removeFromParent() }
            boundaryLayer.layout(viewport: bufferedViewport, scale: mapCamera.xScale, distance: scaleDistance)
        } else {
            boundaryLayer.isHidden = true
            updateAdministrativeLayer(level: level, opacity: detailOpacity, viewport: bufferedViewport)
        }
        for index in countries.indices {
            let country = countries[index]
            if (country.historicalArea != nil) != isHistorical {
                country.node.isHidden = true
                continue
            }
            let id = country.region.id
            let detail = detailPaths[level]?[id]
            let displayedDetail: Int
            let path: CGPath
            let bounds: CGRect
            if let detail, detail.name == country.region.name {
                displayedDetail = level
                path = detail.path
                bounds = detail.bounds
            } else {
                displayedDetail = 0
                path = country.overview
                bounds = country.overviewBounds
            }
            country.node.isHidden = !bounds.intersects(bufferedViewport)
            if !country.node.isHidden, country.displayedDetail != displayedDetail {
                country.node.path = path
                countries[index].displayedDetail = displayedDetail
            }
        }
        updateHighlight(level: level)
        updateScaleBar(kilometersPerPoint: kilometersPerPoint, targetDistance: scaleDistance)
        refreshOverlays(in: cameraState, detailOpacity: detailOpacity, distance: scaleDistance, cameraChanged: true)
    }

    private func updateAdministrativeLayer(level: Int, opacity: CGFloat, viewport: CGRect) {
        guard opacity > 0 else {
            // Reattach the same paths on the next scale crossing. Source and
            // owner changes invalidate them independently of the opacity gate.
            if administrativeLayer.parent != nil { administrativeLayer.removeFromParent() }
            return
        }
        loadGlobalBoundaries()
        if displayedAdministrativeLevel != level {
            let tiles = MapBorderGeometry.excludingOverlaps(modernAdministrativeTiles, with: politicalMap(at: level).tiles)
            administrativeBorders = installBorders(tiles, in: administrativeLayer, color: MapArtwork.atlasInternalLine)
            displayedAdministrativeLevel = level
        }
        if administrativeLayer.parent == nil { addChild(administrativeLayer) }
        administrativeLayer.alpha = opacity
        updateBorders(administrativeBorders, in: viewport, width: MapProjection.strokeScale(mapCamera.xScale) * Self.subdivisionStroke)
    }

    private func updateHighlight(level: Int) {
        let sharedEdge = selectedCity.flatMap { boundaryLayer.selectionPath(for: $0.city.id) }
        if citySelectionEdge.path !== sharedEdge { citySelectionEdge.path = sharedEdge }
        let edgeWidth = 0.72 * MapProjection.strokeScale(mapCamera.xScale)
        if citySelectionEdge.lineWidth != edgeWidth { citySelectionEdge.lineWidth = edgeWidth }
        guard let selectedCountry else { return }
        let owner = paintedOwners[selectedCountry.region.id]
        let city = selectedCity != nil
        // Özellikler yalnız değişince yazılır: SpriteKit her yazımda (aynı değer olsa da) büyük ülke sınırını
        // yeniden üçgenliyor, kaydırırken her kare onlarca ms gidiyordu. Kalınlık da kademeli ölçekten gelir.
        let fill = city ? MapArtwork.atlasSelection.withAlphaComponent(0.10) : .clear
        let stroke = city ? NSColor.clear : MapArtwork.atlasSelection
        let width = (military.choosingCountry ? 1.8 : Self.selectionStroke) * MapProjection.strokeScale(mapCamera.xScale)
        if highlight.fillColor != fill { highlight.fillColor = fill }
        if highlight.strokeColor != stroke { highlight.strokeColor = stroke }
        if highlight.lineWidth != width { highlight.lineWidth = width }
        let outline = selectedCity?.path ?? owner.flatMap { selectionOutline(for: $0, level: level) }
            ?? selectedCountry.node.path
        if highlight.path !== outline { highlight.path = outline }
    }

    /// Vilayetinden farklı birinin elindeki şehir, iki taraf artık savaşta değilse barışla kesinleşmiştir.
    static func annexedCities(_ controls: [String: String], provinceOwners: [Int: String], engine: MilitaryEngine) -> [String: String] {
        controls.filter { city, controller in
            guard let province = engine.theater.province(forCity: city), let holder = provinceOwners[province] else { return false }
            return holder != controller && !engine.hostile(controller, holder)
        }
    }

    private func selectionOutline(for owner: String, level: Int) -> CGPath? {
        let base = politicalMap(at: level).merged[owner]
        guard (level == -1) == (scenario == .historical), !paintedCityOwners.isEmpty else { return base }
        if let cached = controlledSelectionOutlines[owner] { return cached }

        var outline = base
        for (id, controller) in paintedCityOwners.sorted(by: { $0.key < $1.key }) {
            guard let city = citiesByID[id], let parentOwner = paintedOwners[city.province],
                  parentOwner != controller else { continue }
            if owner == parentOwner {
                outline = outline?.subtracting(city.path, using: .winding)
            } else if owner == controller {
                outline = outline?.union(city.path, using: .winding) ?? city.path
            }
        }
        controlledSelectionOutlines[owner] = outline
        return outline
    }

    /// Sahibine ait boşluk dolgularını ülke şekline katar; kenar bandı yalnız gerçek sınırda çıkar.
    private func withFillers(_ outline: CGPath, _ owner: String) -> CGPath {
        guard let extra = fillerPaths[owner] else { return outline }
        return mergeCache.filled(owner, base: outline) { Self.addingFillers(extra, to: outline) }
    }

    nonisolated private static func addingFillers(_ extra: [CGPath], to outline: CGPath) -> CGPath {
        let box = outline.boundingBoxOfPath.insetBy(dx: -1, dy: -1)
        return extra.filter { $0.boundingBoxOfPath.intersects(box) }.reduce(outline) { $0.union($1, using: .winding) }
    }

    func renderPlan(at level: Int) -> MapRasterSurface.Plan {
        if let cached = renderPlans[level] { return cached }
        let map = politicalMap(at: level)
        let isHistorical = level == -1
        var fills = isHistorical ? historicalTerrain.map {
            MapRasterSurface.Fill($0, color: ($0.boundingBoxOfPath.maxY <= -236 ? MapArtwork.atlasIce : MapArtwork.atlasNeutralLand).cgColor)
        } + sceneryFills.map { MapRasterSurface.Fill($0.path, color: $0.color.cgColor) } : []
        var merged: Set<String> = []
        for country in countries where (country.historicalArea != nil) == isHistorical {
            let id = country.region.id
            let owner = paintedOwners[id]
            let color = owner.flatMap { ownerPalette[$0] } ?? baseTerritory(for: country).color
            if let owner, let outline = map.merged[owner] {
                if merged.insert(owner).inserted {
                    fills.append(.init(withFillers(outline, owner), color: color.cgColor))
                }
            } else {
                let detail = detailPaths[level]?[id]
                var outline = detail?.name == country.region.name ? detail?.path ?? country.overview : country.overview
                if let power = owner ?? country.historicalArea?.power { outline = withFillers(outline, power) }
                fills.append(.init(outline, color: color.cgColor))
            }
        }
        do {
            // Barışla alınan şehirler yeni sahibinin rengiyle, kendi toprağı gibi boyanır.
            for (id, owner) in paintedAnnexed.sorted(by: { $0.key < $1.key }) {
                guard let city = citiesByID[id], (city.era == .historical) == isHistorical,
                      let color = ownerPalette[owner] else { continue }
                fills.append(.init(city.path, color: color.cgColor))
            }
        }
        let inland = isHistorical ? MapRasterSurface.FrontierStyle(tiles: map.frontiers,
            color: MapArtwork.atlasCountryFrontier.cgColor, width: 1.45) : nil
        var plan = MapRasterSurface.Plan(fills: fills, borders: isHistorical ? majorCoastTiles : map.tiles,
                                        stroke: MapArtwork.countryBorder.cgColor, strokeWidth: isHistorical ? 0.82 : Self.countryStroke,
                                        inland: inland)
        plan.shallows = isHistorical ? majorCoastTiles : []
        plan.minorCoast = isHistorical ? minorCoastTiles : []
        plan.scenery = isHistorical ? sceneryTiles : []
        plan.rivers = isHistorical ? riverTiles : []
        plan.relief = isHistorical
        renderPlans[level] = plan
        return plan
    }

    private func refreshOverlays(in state: ViewportState, detailOpacity: CGFloat, distance: CGFloat, cameraChanged: Bool) {
        militaryOrders.resize(to: state.scale * overlayScale)
        citySieges.resize(to: state.scale * overlayScale)
        let exclusions = hudObstructions.map {
            $0.insetBy(dx: -5, dy: -5).applying(CGAffineTransform(scaleX: state.scale, y: state.scale))
                .offsetBy(dx: mapCamera.position.x, dy: mapCamera.position.y)
        }
        let selectedCityID = selectedCity?.city.id
        let revealChanged = updateCityReveal(in: state, distance: distance)
        // Zaman akarken art arda fetihlerde adlar en çok saniyede bir yeniden yerleştirilir (her gün değil).
        let namesDue = clock?.playing != true || Date().timeIntervalSince(lastCountryNameRebuild) >= Self.countryNameInterval
        if countryNamesStale, !namesDue { countryNamesDeferred = true }
        if countryNamesStale, namesDue, scenario == .historical, countries.contains(where: { $0.historicalArea != nil }) {
            countryNamesStale = false
            lastCountryNameRebuild = Date()
            rebuildCountryNames()
        }
        countryNames.isHidden = scenario != .historical || mapLabels.isHidden
        let arcs = countryNames.update(viewport: state.area, scale: state.scale)
        let arcsChanged = arcs.regions != mapLabels.arcRegions || arcs.owners != mapLabels.arcOwners
            || arcs.blocks != mapLabels.arcBlocks
        mapLabels.arcRegions = arcs.regions
        mapLabels.arcOwners = arcs.owners
        mapLabels.arcBlocks = arcs.blocks
        if cameraChanged || revealChanged || arcsChanged || lastOverlayExclusions != exclusions || selectedCityID != lastLabelCityID {
            lastLabelCityID = selectedCityID
            lastOverlayExclusions = exclusions
            mapLabels.update(viewport: state.area, scale: state.scale * overlayScale, zoom: state.zoom, exclusions: exclusions,
                             scenario: scenario, detailOpacity: detailOpacity,
                             cityOpacity: showsCities ? MapProjection.cityLabelOpacity(for: distance) : nil,
                             selectedCityID: selectedCityID)
        }
        militaryMarkers.layout(in: state.area, scale: state.scale * overlayScale, exclusions: exclusions)
        mapLabels.avoidMarkerFrames(militaryMarkers.visibleFrames)
    }

    // Görüntü kirliliğini önlemek için şehirler yalnız oyuncunun ülkesinde ve tıklanan ülkede görünür.
    private func updateCityReveal(in state: ViewportState, distance: CGFloat) -> Bool {
        guard showsCities, let engine = military.engine else { return false }
        let player: String? = military.choosingCountry ? nil : engine.state.player
        // Yürüyüş hedefi seçilirken hedef ülkenin şehirleri de açılır.
        let targeted = pendingCityTarget.flatMap { citiesByID[$0.city]?.province }.flatMap { paintedOwners[$0] }
        let focused = selectedCountry.flatMap { paintedOwners[$0.region.id] }
        var provinces = Set(paintedOwners.filter { $0.value == player || $0.value == focused || $0.value == targeted }.keys)
        if let selectedCountry { provinces.insert(selectedCountry.region.id) }
        for (city, owner) in paintedCityOwners where owner == player {
            if let province = citiesByID[city]?.province { provinces.insert(province) }
        }
        guard boundaryLayer.revealed != provinces else { return false }
        boundaryLayer.revealed = provinces
        mapLabels.revealedCities = Set(citiesByID.values.filter { provinces.contains($0.province) }.map(\.city.id))
        boundaryLayer.layout(viewport: state.area.insetBy(dx: -state.area.width * 0.1, dy: -state.area.height * 0.1),
                                       scale: state.scale, distance: distance)
        return true
    }

    private var cameraFrame: CGRect {
        CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
    }

    /// Panellerin ekrandaki ölçeği (MapView.updateInterfaceScale verir). Kamera altındaki göstergeler de bununla çizilir.
    var interfaceScale: CGFloat = 1 {
        didSet {
            guard abs(interfaceScale - oldValue) > 0.001, camera != nil else { return }
            panel.setScale(interfaceScale)
            hoverCard.setScale(interfaceScale)
            scaleBar.setScale(interfaceScale)
            lastScaleLength = nil
            lastViewport = nil
            resizeCamera()
        }
    }

    /// Harita üstü yazı ve işaretler yalnız büyür: küçük pencerede okunaklı kalsınlar.
    private var overlayScale: CGFloat { max(1, interfaceScale) }

    private func hud(_ value: CGFloat) -> CGFloat { value * interfaceScale }

    private var hudObstructions: [CGRect] {
        let frame = cameraFrame
        let margin = hud(StrategyHUDLayout.margin)
        let barHeight = hud(StrategyHUDLayout.barHeight)
        let toolTop = frame.maxY - 2 * margin - barHeight
        let plate = scalePlate.frame
        var frames = [
            CGRect(x: frame.minX + margin, y: frame.maxY - margin - barHeight,
                   width: frame.width - 2 * margin, height: barHeight),
            CGRect(x: frame.minX + margin, y: toolTop - hud(StrategyHUDLayout.railHeight),
                   width: hud(StrategyHUDLayout.railWidth), height: hud(StrategyHUDLayout.railHeight)),
            CGRect(x: frame.maxX - margin - hud(StrategyHUDLayout.navigatorWidth), y: frame.minY + margin,
                   width: hud(StrategyHUDLayout.navigatorWidth), height: hud(StrategyHUDLayout.navigatorHeight)),
            CGRect(x: scaleBar.position.x + plate.minX * interfaceScale, y: scaleBar.position.y + plate.minY * interfaceScale,
                   width: plate.width * interfaceScale, height: plate.height * interfaceScale)
        ]
        if !panel.isHidden {
            let bounds = panel.hitBounds
            frames.append(CGRect(x: panel.position.x + bounds.minX * interfaceScale,
                                 y: panel.position.y + bounds.minY * interfaceScale,
                                 width: bounds.width * interfaceScale, height: bounds.height * interfaceScale))
        }
        if militaryPanelShown {
            let bottom = max(frame.minY + margin + hud(StrategyHUDLayout.navigatorHeight + 6), toolTop - hud(365))
            frames.append(CGRect(x: frame.maxX - margin - hud(StrategyHUDLayout.militaryWidth), y: bottom,
                                 width: hud(StrategyHUDLayout.militaryWidth), height: max(0, toolTop - bottom)))
        }
        return frames
    }

    private func configureScaleBar() {
        scaleBar.strokeColor = MapArtwork.brass
        scaleBar.lineWidth = 1
        scaleBar.zPosition = 10
        scalePlate.zPosition = -1
        scalePlate.fillColor = MapArtwork.panelFill
        scalePlate.strokeColor = MapArtwork.panelEdge
        scalePlate.lineWidth = 0.8
        scaleBar.addChild(scalePlate)
        scaleLabel.fontSize = 11
        scaleLabel.fontColor = MapArtwork.ivory
        scaleLabel.horizontalAlignmentMode = .left
        scaleLabel.position.y = 11
        scaleBar.addChild(scaleLabel)
        mapCamera.addChild(scaleBar)
        scaleBar.setScale(interfaceScale)
    }

    private func updateScaleBar(kilometersPerPoint: CGFloat, targetDistance: CGFloat) {
        let magnitude = pow(10, floor(log10(targetDistance)))
        let rounded = ([5.0, 2.0, 1.0].first { $0 * magnitude <= targetDistance } ?? 1) * magnitude
        let distance: CGFloat
        switch targetDistance {
        case 160...200: distance = 200
        case 200..<500: distance = 250
        default: distance = rounded
        }
        let length = distance / kilometersPerPoint / interfaceScale
        guard length != lastScaleLength || distance != lastScaleDistance else { return }
        lastScaleLength = length
        if distance != lastScaleDistance {
            scaleLabel.text = "\(Double(distance).formatted(.number.locale(Locale(identifier: "tr_TR")))) km"
            lastScaleDistance = distance
        }
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: 0, y: 5), .zero,
                                CGPoint(x: length, y: 0), CGPoint(x: length, y: 5)])
        scaleBar.path = path
        let plateWidth = max(length, scaleLabel.frame.width) + 22
        scalePlate.path = CGPath(roundedRect: CGRect(x: -11, y: -9, width: plateWidth, height: 36),
                                 cornerWidth: 7, cornerHeight: 7, transform: nil)
    }

    private func resizeCamera() {
        let relativeScale = mapCamera.xScale / fittedScale
        fittedScale = max(world.width / max(size.width - 28, 1),
                          world.height / max(size.height - 28, 1))
        let margin = hud(StrategyHUDLayout.margin)
        let panelTop = cameraFrame.maxY - 2 * margin - hud(StrategyHUDLayout.barHeight)
        let panelLeft = cameraFrame.minX + 2 * margin + hud(StrategyHUDLayout.railWidth)
        let navigatorTop = cameraFrame.minY + margin + hud(StrategyHUDLayout.navigatorHeight)
        let navigatorLeft = cameraFrame.maxX - margin - hud(StrategyHUDLayout.navigatorWidth)
        let availableWidth = panelTop - hud(MapInfoPanel.selectedHeight) < navigatorTop + margin
            ? (navigatorLeft - panelLeft - margin) / interfaceScale
            : MapInfoPanel.preferredWidth
        panel.resize(to: min(MapInfoPanel.preferredWidth, max(180, availableWidth)))
        panel.position = CGPoint(x: panelLeft, y: panelTop)
        updateInfoPanelVisibility()
        scaleBar.position = CGPoint(x: -size.width / 2 + hud(27), y: -size.height / 2 + hud(25))
        setCameraScale(fittedScale * relativeScale)
    }

    private func constrainCamera() {
        let x = max(0, (world.width - size.width * mapCamera.xScale) / 2 + 14)
        let y = max(0, (world.height - size.height * mapCamera.yScale) / 2 + 14)
        mapCamera.position.x = min(x, max(-x, mapCamera.position.x))
        mapCamera.position.y = min(y, max(-y, mapCamera.position.y))
    }

    private func setCameraScale(_ scale: CGFloat) {
        applyCameraScale(scale)
        constrainCamera()
        updateMapDetail()
    }

    private func applyCameraScale(_ scale: CGFloat) {
        mapCamera.setScale(min(fittedScale, max(fittedScale / 192, scale)))
        let targetWidth = MapProjection.strokeScale(mapCamera.xScale)
        if cityTargetMark.lineWidth != targetWidth { cityTargetMark.lineWidth = targetWidth }
    }

    private func country(at point: CGPoint, visibleOnly: Bool = true) -> Country? {
        countries.reversed().first { country in
            guard (country.historicalArea != nil) == (scenario == .historical),
                  !visibleOnly || !country.node.isHidden else { return false }
            let detail = detailPaths[country.displayedDetail]?[country.region.id]
            let bounds = detail?.bounds ?? country.overviewBounds
            guard bounds.contains(point), let path = country.node.path else { return false }
            return path.contains(point, using: .winding)
        }
    }

    private func select(at point: CGPoint, visibleOnly: Bool = true, detailName: String? = nil) {
        if let city = cityOutline(at: point, includeTransferredCities: true),
           let parent = countries.first(where: { $0.region.id == city.province }) {
            select(parent, at: point, city: city)
            return
        }
        var country = country(at: point, visibleOnly: visibleOnly)
        if country == nil, detailName != nil {
            // Shoreline points can lie just outside the active polygon LOD.
            let offsets: [CGFloat] = [0.1, 0.25, 0.5]
            for offset in offsets {
                for (x, y) in [(offset, 0), (-offset, 0), (0, offset), (0, -offset)] {
                    country = self.country(at: CGPoint(x: point.x + x, y: point.y + y), visibleOnly: visibleOnly)
                    if country != nil { break }
                }
                if country != nil { break }
            }
        }
        select(country, at: point, detailName: detailName)
    }

    private func updateCitySelectionMode(distance: CGFloat) {
        let previous = citySelectionEnabled
        citySelectionEnabled = showsCities && distance <= (previous ? 188 : 175)
        if previous && !citySelectionEnabled {
            clearHover()
            if let city = selectedCity, paintedCityOwners[city.city.id] == nil {
                selectedCity = nil
                selectedDetailName = nil
                updateSelectedTerritory()
            }
        }
    }

    private func cityOutline(at point: CGPoint, includeTransferredCities: Bool = false) -> CityOutline? {
        guard showsCities, !military.choosingCountry,
              citySelectionEnabled || (includeTransferredCities && !paintedCityOwners.isEmpty) else { return nil }
        return atlasCity(at: point, transferredOnly: !citySelectionEnabled)
    }

    private func atlasCity(at point: CGPoint, transferredOnly: Bool = false) -> CityOutline? {
        let tolerance = 0.000001
        let probes = [CGPoint(x: -tolerance, y: 0), CGPoint(x: tolerance, y: 0),
                      CGPoint(x: 0, y: -tolerance), CGPoint(x: 0, y: tolerance)]
        let nearby = [point] + probes.map { CGPoint(x: point.x + $0.x, y: point.y + $0.y) }
        var candidates: [String: CityOutline] = [:]
        for position in nearby {
            for candidate in cityCells[CityCell(position)] ?? [] {
                guard candidate.era == scenario,
                      !transferredOnly || paintedCityOwners[candidate.city.id] != nil else { continue }
                if candidate.bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point) {
                    candidates[candidate.city.id] = candidate
                }
            }
        }
        let ordered = candidates.values.sorted { $0.city.id < $1.city.id }
        let hits = ordered.filter { $0.path.contains(point, using: .winding) }
        if hits.count > 1 { return hits.first }
        let adjacent = ordered.filter { outline in
            nearby.contains { outline.path.contains($0, using: .winding) }
        }
        return adjacent.count > 1 ? adjacent.first : hits.first
    }

    func focusStartingCity() {
        guard showsCities, let engine = military.engine, let player = military.player else { return }
        let land = engine.held(by: player)
        let province = land.first(where: \.isCapital)?.id ?? military.selectedProvince ?? land.first?.id
        guard let province else { return }
        if let id = engine.theater.defaultCity(in: province) { focusInvestmentCity(id) }
        else { focusProvince(province) }
    }

    func selectStartingCountry(province: Int) {
        guard military.choosingCountry else { return }
        focusProvince(province)
    }

    /// Büyük anların haritadaki karşılığı: fetihte alınan şehirlerin sınırı altınla parlar,
    /// merkezinden bir halka yayılır ve kıvılcımlar saçılır. Boyutlar ekrana göre sabittir.
    func playMoment(_ moment: GameMoment) {
        guard moment.kind == .conquest else { return }
        var targets: [(point: CGPoint, path: CGPath?)] = moment.cityIDs.compactMap { id in
            citiesByID[id].map { ($0.city.selectionPoint, $0.path) }
        }
        if targets.isEmpty, let engine = military.engine {
            targets = moment.provinces.compactMap { province in
                let path = countries.first(where: { $0.region.id == province
                    && ($0.historicalArea != nil) == (scenario == .historical) })?.node.path
                return engine.theater.territories[province].map { ($0.center, path) }
            }
        }
        let screen = mapCamera.xScale
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let gold = NSColor(srgbRed: 1, green: 0.82, blue: 0.4, alpha: 1)
        for (index, target) in targets.prefix(6).enumerated() {
            let delay = SKAction.wait(forDuration: 0.12 * Double(index))
            if let path = target.path {
                let flash = SKShapeNode(path: path)
                flash.fillColor = gold.withAlphaComponent(0.55)
                flash.strokeColor = NSColor(srgbRed: 1, green: 0.95, blue: 0.75, alpha: 1)
                flash.lineWidth = 2.2 * screen
                flash.glowWidth = reduceMotion ? 0 : 3 * screen
                flash.zPosition = 3.4
                flash.alpha = 0
                flash.blendMode = .add
                addChild(flash)
                flash.run(.sequence([delay, .fadeAlpha(to: 1, duration: 0.12), .wait(forDuration: 0.5),
                                     .fadeOut(withDuration: 1.6), .removeFromParent()]))
            }
            guard !reduceMotion else { continue }
            for ring in 0..<2 {
                let circle = SKShapeNode(circleOfRadius: 14)
                circle.strokeColor = gold
                circle.lineWidth = 2.5
                circle.glowWidth = 2
                circle.fillColor = .clear
                circle.position = target.point
                circle.zPosition = 3.6
                circle.setScale(screen)
                circle.alpha = 0
                addChild(circle)
                let grow = SKAction.scale(to: screen * 5.5, duration: 1.1)
                grow.timingMode = .easeOut
                circle.run(.sequence([delay, .wait(forDuration: 0.25 * Double(ring)), .fadeAlpha(to: 0.95, duration: 0.05),
                                      .group([grow, .fadeOut(withDuration: 1.1)]), .removeFromParent()]))
            }
            let sparks = SKNode()
            sparks.position = target.point
            sparks.zPosition = 3.7
            sparks.setScale(screen)
            addChild(sparks)
            for spark in 0..<26 {
                let dot = SKShapeNode(circleOfRadius: CGFloat.random(in: 1.2...2.6))
                dot.fillColor = NSColor(srgbRed: 1, green: .random(in: 0.75...0.95), blue: .random(in: 0.35...0.7), alpha: 1)
                dot.strokeColor = .clear
                dot.blendMode = .add
                dot.alpha = 0
                sparks.addChild(dot)
                let angle = Double(spark) / 26 * 2 * .pi + .random(in: -0.15...0.15)
                let distance = CGFloat.random(in: 40...95)
                let move = SKAction.moveBy(x: cos(angle) * distance, y: sin(angle) * distance + 10, duration: 0.9)
                move.timingMode = .easeOut
                dot.run(.sequence([delay, .fadeIn(withDuration: 0.05),
                                   .group([move, .sequence([.wait(forDuration: 0.35), .fadeOut(withDuration: 0.55)])])]))
            }
            sparks.run(.sequence([.wait(forDuration: 1.8 + 0.12 * Double(index)), .removeFromParent()]))
        }
    }

    func focusProvince(_ province: Int, animated: Bool = false) {
        guard camera != nil,
              let country = countries.first(where: { $0.region.id == province
                  && ($0.historicalArea != nil) == (scenario == .historical) }),
              let area = military.engine?.theater.territories[province] else { return }
        select(country, at: area.center)
        centerCamera(on: area.center, animated: animated)
    }

    func openInvestment(in province: Int, cityID: String?) {
        if let cityID {
            guard let city = citiesByID[cityID], city.province == province,
                  let parent = countries.first(where: { $0.region.id == province }) else { return }
            select(parent, at: city.city.selectionPoint, city: city)
        }
        military.open(province: province, construction: true, cityID: cityID)
    }

    func openRecruitmentCity(_ id: String) {
        guard showsCities, let city = citiesByID[id],
              military.engine?.cityOwner(id) == military.player,
              let parent = countries.first(where: { $0.region.id == city.province }) else { return }
        centerCamera(on: city.city.selectionPoint)
        select(parent, at: city.city.selectionPoint, city: city)
        military.open(province: city.province, cityID: id, recruitment: true)
    }

    func focusNoticeArmy(_ id: Int) {
        guard let engine = military.engine, let army = engine.state.armies[id], army.owner == military.player,
              let origin = engine.armyMapOrigin(army) else { return }
        let point: CGPoint
        if let movement = army.movement, let destination = engine.theater.territories[movement.destination]?.center {
            let fraction = movement.visualProgress(at: clock?.dayProgress ?? 0)
            point = CGPoint(x: origin.x + (destination.x - origin.x) * fraction,
                            y: origin.y + (destination.y - origin.y) * fraction)
        } else {
            point = origin
        }
        if let parent = countries.first(where: { $0.region.id == army.province }) {
            select(parent, at: point)
        }
        centerCamera(on: point, animated: true)
        military.chooseArmy(id)
    }

    func focusInvestmentCity(_ id: String) {
        guard showsCities, let city = citiesByID[id],
              let parent = countries.first(where: { $0.region.id == city.province }) else { return }
        let point = city.city.selectionPoint
        if size.width / 2 < hud(StrategyHUDLayout.militaryWidth + StrategyHUDLayout.margin) {
            military.visible = false
        }
        centerCamera(on: point)
        let detailScale = 115 / (MapProjection.kilometersPerUnit(at: point) * MapProjection.scaleBarWidth)
        setCameraScale(min(mapCamera.xScale, detailScale))
        select(parent, at: point, city: city)
    }

    private func select(_ country: Country?, at point: CGPoint, detailName: String? = nil, city: CityOutline? = nil) {
        cityHover.path = nil
        selectedCity = country == nil ? nil : city
        selectedDetailName = country == nil ? nil : city?.city.name ?? detailName
        selectedCountry = country
        selectedPoint = country == nil ? nil : point
        if navigation.hasSelection != (country != nil) { navigation.hasSelection = country != nil }
        highlight.path = city?.path ?? country?.node.path
        citySelectionEdge.path = city.flatMap { boundaryLayer.selectionPath(for: $0.city.id) }
        if city != nil, military.visible, !military.showingConstruction, !military.showingRecruitment { military.visible = false }
        military.observeProvince(country?.region.id, cityID: city?.city.id)
    }

    func changeScenario(to scenario: MapScenario) {
        guard scenario != self.scenario else { return }
        mapCamera.removeAction(forKey: "map.focus")
        let previousPoint = selectedPoint
        self.scenario = scenario
        citySelectionEnabled = false
        selectedCountry = nil
        selectedCity = nil
        selectedDetailName = nil
        highlight.path = nil
        citySelectionEdge.path = nil
        clearHover()
        activateMilitary()
        if let previousPoint { select(at: previousPoint, visibleOnly: false) }
    }

    func captureSession() -> MapSessionState {
        pendingSessionState ?? MapSessionState(scenario: scenario, center: mapCamera.position,
                                               zoom: min(192, max(1, fittedScale / mapCamera.xScale)),
                                               selection: selectedPoint, selectedArmy: military.selectedArmy,
                                               selectedCityID: selectedCity?.city.id)
    }

    func restoreSession(_ state: MapSessionState) {
        guard camera != nil else {
            pendingSessionState = state
            return
        }
        militaryOrders.clearFeedback()
        military.observeProvince(nil)
        selectedPoint = nil
        selectedCity = nil
        selectedDetailName = nil
        selectedCountry = nil
        highlight.path = nil
        citySelectionEdge.path = nil
        navigation.hasSelection = false
        changeScenario(to: state.scenario)
        mapCamera.position = state.center
        setCameraScale(fittedScale / state.zoom)
        if let city = state.selectedCityID.flatMap({ citiesByID[$0] }),
           citySelectionEnabled || paintedCityOwners[city.city.id] != nil,
           let parent = countries.first(where: { $0.region.id == city.province }) {
            select(parent, at: state.selection ?? city.city.selectionPoint, city: city)
        } else if let selection = state.selection {
            select(at: selection, visibleOnly: false)
        } else {
            updateSelectedTerritory()
            updateMapDetail()
        }
        if let army = state.selectedArmy { military.restoreMapArmy(army) }
    }

    func setMapLabelsVisible(_ visible: Bool) {
        guard mapLabels.isHidden == visible else { return }
        mapLabels.isHidden = !visible
        lastViewport = nil
        if camera != nil { updateMapDetail() }
    }

    func setMilitaryPanelVisible(_ visible: Bool) {
        militaryPanelShown = visible
        updateInfoPanelVisibility()
        guard camera != nil else { return }
        updateMapDetail()
    }

    private func baseTerritory(for country: Country) -> ScenarioTerritory {
        if let area = country.historicalArea {
            return historicalMap.historicalTerritory(for: area)
        }
        return historicalMap.modernTerritory(for: country.region)
    }

    private func territory(for country: Country) -> ScenarioTerritory {
        let base = baseTerritory(for: country)
        guard let engine = military.engine, engine.theater.era == scenario,
              let province = engine.theater.territories[country.region.id],
              let controller = engine.state.owners[country.region.id] else { return base }
        let ownArmies = military.ownArmies(in: province.id)
        let troops = controller == military.player || !ownArmies.isEmpty
            ? ownArmies.reduce(0) { $0 + $1.strength }
            : nil
        let detail = engine.economyProfile(in: province.id)?.remittance != nil && engine.remittance(in: province.id) == nil
            ? country.historicalArea.map { "Merkez · \($0.capital)" } : base.detail
        return ScenarioTerritory(name: engine.territoryName(in: province.id) ?? base.name,
                                 owner: controller == province.owner ? base.owner : engine.ownerName(controller),
                                 color: ownerPalette[controller] ?? base.color,
                                 economy: base.economy, troops: troops, detail: detail)
    }

    private func updateScenarioColors() {
        let isHistorical = scenario == .historical
        var preview = isHistorical ? historicalTerrain.map { ($0, MapArtwork.atlasNeutralLand) }
            + sceneryFills.map { ($0.path, $0.color) } : []
        for country in countries where (country.historicalArea != nil) == isHistorical {
            let color = territory(for: country).color
            preview.append((country.overview, color))
        }
        navigation.makePreview(preview)
    }

    private func updateInfoPanelVisibility() {
        let emptyDuringPlay = military.player != nil && selectedCountry == nil
        panel.isHidden = emptyDuringPlay || (militaryPanelShown && size.width < 650)
    }

    private func updateSelectedTerritory() {
        updateInfoPanelVisibility()
        guard let country = selectedCountry else {
            panel.show(territory: nil)
            return
        }
        let selection = territory(for: country)
        let province = country.region.id
        var metrics = selection.economy.metrics
        var source = selection.economy.source
        let control = military.engine?.cityControl(in: province) ?? [:]
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "tr_TR"))
        if let engine = military.engine {
            let buildingBonus = EconomicBuilding.allCases.reduce(0) { $0 + engine.treasuryBuildingIncome($1, in: province) }
            if let profile = engine.economyProfile(in: province) {
                let revenue = engine.regionalRevenue(in: province)
                metrics = [.init(label: "ÜRETİM / GÜN", value: "\(revenue.produced.formatted(number)) altın"),
                           .init(label: "HAZİNE / GÜN", value: "\(revenue.treasury.formatted(number)) altın")]
                if let rule = engine.remittance(in: province) {
                    metrics.append(.init(label: "YERELDE / GÜN", value: "\(revenue.retained.formatted(number)) altın"))
                    source = "Merkez payı %\(rule.treasuryPercent) · Oyun dengesi"
                } else if let specialty = profile.specialty {
                    let name = specialty.building.name(in: engine.theater.era)
                    source = "\(name) geliri +%\(specialty.incomePercent - 100) · Oyun dengesi"
                } else {
                    source = nil
                }
            }
            if buildingBonus > 0 {
                metrics.append(.init(label: "BİNA PAYI / GÜN", value: "+\(buildingBonus.formatted(number)) altın"))
            }
            if let player = military.player, let commitment = engine.regionalStatus(in: province, observer: player) {
                metrics.insert(.init(label: "BÖLGESEL ÖNCELİK", value: commitment), at: 0)
            }
            if let trade = engine.tradeStatus(in: province) {
                metrics.insert(.init(label: "TİCARET HATTI", value: trade), at: 0)
            }
            if engine.state.owners[province] != nil {
                let order = Int(engine.stability(in: province).rounded())
                metrics.append(.init(label: "ASAYİŞ", value: engine.inRevolt(province) ? "İsyan · \(order)" : "\(order)/100"))
            }
        }
        let detail = selectedDetailName == nil ? selection.detail
            : [selection.name, selection.detail].compactMap { $0 }.joined(separator: " · ")
        let holder = military.engine?.state.owners[province]
        let heldCities = holder.map { control[$0, default: 0] } ?? 0
        let localDetail = control.count > 1 ? "\(heldCities)/\(control.values.reduce(0, +)) şehir bu yönetimde" : detail
        let territory = ScenarioTerritory(name: selectedDetailName ?? selection.name, owner: selection.owner,
                                          color: selection.color,
                                          economy: EconomyReadout(metrics: metrics, source: source),
                                          troops: selection.troops, detail: localDetail,
                                          ruler: scenario == .historical ? holder ?? country.historicalArea?.power : nil,
                                          standing: (holder ?? country.historicalArea?.power).flatMap(economicStanding))
        let controller = selectedCity.flatMap { military.engine?.cityOwner($0.city.id) } ?? military.engine?.state.owners[province]
        let relation = military.player.flatMap { player in
            controller.flatMap { military.engine?.relation(between: player, and: $0) }
        }
        let action: MapInfoPanel.Action? = relation?.request != nil ? .diplomaticRequest : relation != nil ? .diplomacy
            : military.player != nil && military.player == controller ? .construction : nil
        if let city = selectedCity {
            let origin = city.city.center
            let latitude = "\(abs(origin[1]).formatted(number))° \(origin[1] < 0 ? "G" : "K")"
            let longitude = "\(abs(origin[0]).formatted(number))° \(origin[0] < 0 ? "B" : "D")"
            var cityMetrics = [EconomyReadout.Metric(label: "ŞEHİR MERKEZİ", value: "\(latitude) · \(longitude)")]
            if let engine = military.engine, let player = military.player, controller == player {
                let projects = engine.ongoingInvestments(in: province).filter { $0.cityID == city.city.id }
                if let project = projects.first {
                    let name = project.building.name(in: scenario)
                    let additional = projects.count > 1 ? " · +\(projects.count - 1) proje" : ""
                    cityMetrics.insert(.init(label: "İNŞAAT", value: "\(name)\(additional) · \(project.status)"), at: 0)
                }
                if let order = engine.state.regimentTraining?.first(where: { $0.cityID == city.city.id && $0.owner == player }) {
                    let pause = engine.trainingPauseReason(in: province, owner: player)
                    let status = order.remainingDays == 0 ? "Konuşlanma bekliyor"
                        : pause.map { "\($0) · \(order.remainingDays) gün kaldı" } ?? "\(order.remainingDays) gün kaldı"
                    cityMetrics.insert(.init(label: "ALAY EĞİTİMİ", value: "\(order.kind.rawValue) · \(status)"), at: 0)
                }
            }
            if let revenue = military.engine?.cityBuildingIncome(city.city.id).produced {
                cityMetrics.append(.init(label: "ŞEHİR BİNALARININ KATKISI", value: "\(revenue.formatted(number)) altın/gün"))
            }
            if let engine = military.engine {
                let own = controller == military.player
                let fort = engine.cityFortLevel(city.city.id)
                let siege = engine.state.citySieges?[city.city.id]
                let visibleSiege = own || siege?.attacker == military.player
                let status = visibleSiege ? siege.map { " · Kuşatma %\(Int($0.progress))" } ?? "" : ""
                let detail = own ? (fort == 0 ? "Kalesiz" : "Seviye \(fort)") : "Bilinmiyor"
                cityMetrics.insert(.init(label: "KALE", value: detail + status), at: 0)
            }
            let cityDetail: String
            if let engine = military.engine, let controller, let holder, controller != holder {
                cityDetail = engine.hostile(controller, holder) ? "İşgal altındaki şehir" : "Barış sonrası şehir toprağı"
            } else if let autonomy = country.historicalArea?.status, autonomy.hasPrefix("Osmanlı’ya bağlı"),
                      holder == military.engine?.theater.territories[province]?.owner {
                cityDetail = autonomy
            } else {
                cityDetail = "Vilayet · \(selection.name)"
            }
            let card = ScenarioTerritory(name: city.city.name, owner: controller.flatMap { military.engine?.ownerName($0) } ?? selection.owner,
                                          color: controller.flatMap { ownerPalette[$0] } ?? selection.color,
                                          economy: .init(metrics: cityMetrics, source: nil), troops: nil,
                                          detail: cityDetail,
                                          ruler: scenario == .historical ? controller ?? country.historicalArea?.power : nil,
                                          standing: (controller ?? country.historicalArea?.power).flatMap(economicStanding))
            panel.show(territory: card, action: action == .construction ? .cityEconomy : action, relation: relation, city: true)
        } else {
            panel.show(territory: territory, action: action, relation: relation)
        }
    }

    /// Bir gücün günlük üretimi ve dünya ekonomileri arasındaki sırası (oyun günü başına bir kez hesaplanır).
    private func economicStanding(_ owner: String) -> EconomicStanding? {
        guard let engine = military.engine, engine.theater.era == scenario else { return nil }
        let key = "\(scenario.rawValue)-\(engine.state.day)-\(engine.state.owners.count)"
        if standingKey != key {
            var totals: [String: Double] = [:]
            for (province, holder) in engine.state.owners { totals[holder, default: 0] += engine.dailyIncome(in: province) }
            standingTable = totals
            standingKey = key
        }
        guard let daily = standingTable[owner] else { return nil }
        let ranked = standingTable.values.sorted(by: >)
        let rank = (ranked.firstIndex { $0 <= daily } ?? ranked.count - 1) + 1
        return EconomicStanding(daily: daily, rank: rank, total: ranked.count, share: daily / max(1, ranked.first ?? 1))
    }

    private func viewPoint(_ event: NSEvent) -> CGPoint? {
        view?.convert(event.locationInWindow, from: nil)
    }

    @discardableResult
    private func handleInfoClick(at point: CGPoint) -> Bool {
        guard let action = panel.action(at: point), let province = selectedCountry?.region.id else { return false }
        if action == .diplomaticRequest, let owner = military.engine?.state.owners[province],
           military.openDiplomacyFirman(from: owner) { return true }
        if action == .cityEconomy || action == .cityRecruitment {
            guard let city = selectedCity, !military.moving, let player = military.player,
                  military.engine?.cityOwner(city.city.id) == player else { return false }
            military.open(province: province, construction: action == .cityEconomy, cityID: city.city.id,
                          recruitment: action == .cityRecruitment)
        } else {
            military.open(province: province, construction: action == .construction)
        }
        return true
    }

    override func mouseDown(with event: NSEvent) {
        cameraInertia.stop()
        infoPointerDown = nil
        clearHover()
        pointerDown = nil
        guard let point = viewPoint(event) else { return }
        if !panel.isHidden {
            let local = panel.convert(convertPoint(fromView: point), from: self)
            if panel.hitBounds.contains(local) {
                if !event.modifierFlags.contains(.control), panel.action(at: local) != nil {
                    infoPointerDown = point
                }
                return
            }
        }
        guard !blocksMapInput(at: point) else { return }
        pointerDown = point
        lastPointer = point
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        if let down = infoPointerDown, let point = viewPoint(event),
           hypot(point.x - down.x, point.y - down.y) >= 4 {
            infoPointerDown = nil
        }
        guard let start = pointerDown, let point = viewPoint(event) else { return }
        dragCamera(from: start, to: point, at: event.timestamp)
    }

    /// Kamerayı farenin tersine 1:1 kaydırır ve hız ölçümü için hareketi kaydeder.
    private func dragCamera(from start: CGPoint, to point: CGPoint, at time: TimeInterval) {
        guard let last = lastPointer else { return }
        if !dragging {
            guard hypot(point.x - start.x, point.y - start.y) >= 4 else { return }
            mapCamera.removeAction(forKey: "map.focus")
            cameraInertia.stop()
            clearHover()
            dragging = true
        }
        let previous = convertPoint(fromView: last)
        let current = convertPoint(fromView: point)
        let before = mapCamera.position
        mapCamera.position.x += previous.x - current.x
        mapCamera.position.y += previous.y - current.y
        constrainCamera()
        let scale = max(mapCamera.xScale, 0.000_001)
        cameraInertia.track(delta: CGVector(dx: (mapCamera.position.x - before.x) / scale,
                                            dy: (mapCamera.position.y - before.y) / scale), at: time)
        cameraLayoutPending = true
        lastPointer = point
    }

    /// Ekran noktası başına (kamera ölçeği 1'de) sahne birimi.
    private var sceneUnitsPerPoint: CGFloat {
        guard let width = view?.bounds.width, width > 0 else { return 1 }
        return size.width / width
    }

    private func releaseCamera(at time: TimeInterval) {
        guard dragging else { return }
        cameraInertia.release(at: time, screenScale: sceneUnitsPerPoint)
    }

    /// Süzülme: her karede hız sürtünmeyle azalır; harita kenarına dayanan eksen durur.
    private func coastCamera(_ dt: TimeInterval) {
        guard cameraInertia.isCoasting else { return }
        guard pointerDown == nil || !dragging, mapCamera.action(forKey: "map.focus") == nil else {
            cameraInertia.stop()
            return
        }
        let move = cameraInertia.step(dt, screenScale: sceneUnitsPerPoint)
        let target = CGPoint(x: mapCamera.position.x + move.dx * mapCamera.xScale,
                             y: mapCamera.position.y + move.dy * mapCamera.xScale)
        mapCamera.position = target
        constrainCamera()
        cameraInertia.blocked(x: abs(mapCamera.position.x - target.x) > 0.0001,
                              y: abs(mapCamera.position.y - target.y) > 0.0001)
        cameraLayoutPending = true
    }

    static func isMapClick(from down: CGPoint, to up: CGPoint, dragged: Bool) -> Bool {
        !dragged && hypot(up.x - down.x, up.y - down.y) < 4
    }

    override func mouseUp(with event: NSEvent) {
        if let down = infoPointerDown {
            infoPointerDown = nil
            if let point = viewPoint(event), Self.isMapClick(from: down, to: point, dragged: false) {
                handleInfoClick(at: panel.convert(convertPoint(fromView: point), from: self))
            }
            return
        }
        releaseCamera(at: event.timestamp)
        defer {
            pointerDown = nil
            lastPointer = nil
            dragging = false
        }
        guard let down = pointerDown, let point = viewPoint(event),
              Self.isMapClick(from: down, to: point, dragged: dragging), !blocksMapInput(at: point) else { return }
        if event.modifierFlags.contains(.control) {
            secondaryClick(at: point)
            return
        }
        if cameraLayoutPending { updateMapDetail() }
        let target = convertPoint(fromView: point)
        if resolvePrimaryClick(at: target, double: event.clickCount == 2) { zoom(by: 1 / 1.7, at: point) }
    }

    @discardableResult
    private func resolvePrimaryClick(at target: CGPoint, double: Bool = false) -> Bool {
        if military.choosingCountry {
            if double { return true }
            select(at: target)
            return false
        }
        let marker = militaryMarkers.target(at: militaryMarkers.convert(target, from: self))
        if let marker, let fleet = marker.fleet {
            military.selectFleet(fleet)
            return false
        }
        if let marker, let army = marker.army {
            let overlapping = militaryMarkers.armyIDs(at: militaryMarkers.convert(target, from: self), over: marker)
            if selectedCity != nil,
               let parent = countries.first(where: { $0.region.id == marker.province }) {
                select(parent, at: target)
            }
            if showsCities { military.chooseFromMapArmies(overlapping, preferred: army) }
            else { military.selectMapArmy(army) }
            return false
        }
        if showsCities, military.moving {
            issueMapOrder(at: target)
            return false
        }
        if let marker {
            military.open(province: marker.province)
            return false
        }
        if let detail = mapLabels.detail(at: mapLabels.convert(target, from: self)) {
            if citySelectionEnabled, let id = detail.cityID, let city = citiesByID[id],
               let parent = countries.first(where: { $0.region.id == city.province }) {
                select(parent, at: city.city.selectionPoint, city: city)
            } else {
                select(at: detail.anchor, detailName: scenario == .historical ? nil : detail.name)
            }
            return false
        }
        if double { return true }
        select(at: target)
        return false
    }

    /// Donanma emri: kıyı şehrine. Sağ tık hemen gönderir; "Hareket Emri" sonrası sol tık iki adımda onaylar.
    private func issueFleetOrder(_ fleet: MilitaryFleet, at target: CGPoint, engine: MilitaryEngine, immediate: Bool) {
        func feedback(_ message: String) {
            militaryOrders.showReason(message, near: mapCamera.convert(target, from: self),
                                      in: cameraFrame, avoiding: hudObstructions)
        }
        let province = country(at: target)?.region.id
        let near = cityOutline(at: target)
            ?? mapLabels.detail(at: mapLabels.convert(target, from: self))?.cityID.flatMap { citiesByID[$0] }
        let city = near ?? province.flatMap { province in
            // Denize tıklandıysa en yakın kıyı şehri hedef olur.
            let cities = engine.theater.cities(in: province)
            return cities.count == 1 ? citiesByID[cities[0].id] : nil
        } ?? nearestCoastalCity(to: target, engine: engine)
        guard let city else {
            feedback("Donanma için bir kıyı şehri seç.")
            return
        }
        guard let plan = engine.fleetPlan(fleet, to: city.city.id) else {
            pendingCityTarget = nil
            cityTargetMark.path = nil
            feedback(fleet.docked ? engine.fleetIssue(fleet, to: city.city.id) : "Donanma yolda; limana varınca yeni emir ver.")
            return
        }
        let key = -1 - fleet.id
        if immediate || (pendingCityTarget?.army == key && pendingCityTarget?.city == city.city.id) {
            cityTargetMark.path = nil
            pendingCityTarget = nil
            switch military.sendFleet(toCity: city.city.id, dayProgress: clock?.dayProgress ?? 0) {
            case .accepted: militaryOrders.showConfirmation(at: city.city.selectionPoint)
            case .rejected(let reason): feedback(reason)
            }
        } else {
            pendingCityTarget = (key, city.city.id)
            cityTargetMark.path = city.path
            cityTargetMark.lineWidth = MapProjection.strokeScale(mapCamera.xScale)
            let holder = engine.cityOwner(city.city.id).map(engine.ownerName) ?? ""
            feedback("\(city.city.name) · \(holder) · \(plan.days) gün deniz yolu. Onaylamak için tekrar tıkla.")
        }
    }

    /// Denizdeki bir tıklamaya en yakın kıyı şehri (ekranda yakınsa).
    private func nearestCoastalCity(to point: CGPoint, engine: MilitaryEngine) -> CityOutline? {
        let limit = 40 * mapCamera.xScale + 3
        return citiesByID.values.filter { $0.era == scenario && engine.isCoastal($0.city.id) }.min { a, b in
            hypot(a.city.selectionPoint.x - point.x, a.city.selectionPoint.y - point.y)
                < hypot(b.city.selectionPoint.x - point.x, b.city.selectionPoint.y - point.y)
        }.flatMap { hypot($0.city.selectionPoint.x - point.x, $0.city.selectionPoint.y - point.y) <= limit ? $0 : nil }
    }

    private func blocksMapInput(at point: CGPoint) -> Bool {
        let cameraPoint = mapCamera.convert(convertPoint(fromView: point), from: self)
        return hudObstructions.contains { $0.contains(cameraPoint) }
    }

    // Sağ tuş: sürüklenirse haritayı kaydırır (ataletli), sürüklenmeden bırakılırsa emir verir.
    // Orta tuş: yalnız kaydırır.
    override func rightMouseDown(with event: NSEvent) { auxiliaryMouseDown(event, button: 1) }
    override func rightMouseDragged(with event: NSEvent) { auxiliaryMouseDragged(event) }
    override func rightMouseUp(with event: NSEvent) { auxiliaryMouseUp(event) }
    override func otherMouseDown(with event: NSEvent) { auxiliaryMouseDown(event, button: Int(event.buttonNumber)) }
    override func otherMouseDragged(with event: NSEvent) { auxiliaryMouseDragged(event) }
    override func otherMouseUp(with event: NSEvent) { auxiliaryMouseUp(event) }

    private func auxiliaryMouseDown(_ event: NSEvent, button: Int) {
        cameraInertia.stop()
        guard pointerDown == nil, let point = viewPoint(event), !blocksMapInput(at: point) else { return }
        auxiliaryDown = (point, button)
        lastPointer = point
        dragging = false
    }

    private func auxiliaryMouseDragged(_ event: NSEvent) {
        guard let down = auxiliaryDown, let point = viewPoint(event) else { return }
        dragCamera(from: down.point, to: point, at: event.timestamp)
    }

    private func auxiliaryMouseUp(_ event: NSEvent) {
        guard let down = auxiliaryDown else { return }
        let wasDragging = dragging
        releaseCamera(at: event.timestamp)
        auxiliaryDown = nil
        lastPointer = nil
        dragging = false
        guard !wasDragging, down.button == 1, let point = viewPoint(event),
              Self.isMapClick(from: down.point, to: point, dragged: false) else { return }
        secondaryClick(at: point)
    }

    private func secondaryClick(at point: CGPoint) {
        guard pointerDown == nil || !dragging, !military.choosingCountry, !blocksMapInput(at: point) else { return }
        clearHover()
        if cameraLayoutPending { updateMapDetail() }
        issueMapOrder(at: convertPoint(fromView: point), immediate: true)
    }

    /// Seçili ordu(lar) için haritadaki noktaya emir verir. Sağ tık (`immediate`) şehri tek tıkla onaylar;
    /// "Hareket Emri" sonrası sol tık ise önce hedefi gösterir, ikinci tıkta onaylar.
    private func issueMapOrder(at target: CGPoint, immediate: Bool = false) {
        let province = country(at: target)?.region.id
        if scenario == .historical, let engine = military.engine,
           let id = military.selectedFleet, let fleet = engine.state.fleets?[id] {
            issueFleetOrder(fleet, at: target, engine: engine, immediate: immediate)
            return
        }
        if showsCities, let engine = military.engine,
           let id = military.selectedArmy, let army = engine.state.armies[id] {
            let nearCity = cityOutline(at: target)
                ?? mapLabels.detail(at: mapLabels.convert(target, from: self))?.cityID.flatMap { citiesByID[$0] }
            let city = nearCity ?? province.flatMap { province in
                let cities = engine.theater.cities(in: province)
                return cities.count == 1 ? citiesByID[cities[0].id] : nil
            }
            func feedback(_ message: String) {
                militaryOrders.showReason(message, near: mapCamera.convert(target, from: self),
                                          in: cameraFrame, avoiding: hudObstructions)
            }
            guard let city else {
                if province != nil {
                    centerCamera(on: target)
                    setCameraScale(min(mapCamera.xScale, 115 / (MapProjection.kilometersPerUnit(at: target) * MapProjection.scaleBarWidth)))
                }
                feedback("Emir için bir kara şehri seç.")
                return
            }
            guard let holder = engine.cityOwner(city.city.id), let plan = engine.cityMarchPlan(army, to: city.city.id) else {
                pendingCityTarget = nil
                cityTargetMark.path = nil
                feedback(engine.cityMarchIssue(army, to: city.city.id))
                return
            }
            if immediate || (pendingCityTarget?.army == id && pendingCityTarget?.city == city.city.id) {
                cityTargetMark.path = nil
                pendingCityTarget = nil
                switch military.send(toCity: city.city.id, dayProgress: clock?.dayProgress ?? 0) {
                case .accepted: militaryOrders.showConfirmation(at: city.city.selectionPoint)
                case .rejected(let reason): feedback(reason)
                }
            } else {
                pendingCityTarget = (id, city.city.id)
                cityTargetMark.path = city.path
                cityTargetMark.lineWidth = MapProjection.strokeScale(mapCamera.xScale)
                let fort = holder == army.owner ? " · Kale \(engine.cityFortLevel(city.city.id))" : ""
                feedback("\(city.city.name) · \(engine.ownerName(holder)) · \(plan.days) gün\(fort). Onaylamak için tekrar tıkla.")
            }
            return
        }
        if military.selectedArmy != nil {
            switch military.send(to: province, dayProgress: clock?.dayProgress ?? 0) {
            case .accepted:
                militaryOrders.showConfirmation(at: target)
            case .rejected(let reason):
                militaryOrders.showReason(reason, near: mapCamera.convert(target, from: self),
                                          in: cameraFrame, avoiding: hudObstructions)
            }
        } else if let province {
            military.open(province: province)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        clearHover()
        guard let point = viewPoint(event) else { return }
        let sensitivity: CGFloat = event.hasPreciseScrollingDeltas ? 0.009 : 0.16
        let exponent = min(0.45, max(-0.45, -event.scrollingDeltaY * sensitivity))
        zoom(by: exp(exponent), at: point)
    }

    override func magnify(with event: NSEvent) {
        clearHover()
        guard let point = viewPoint(event) else { return }
        zoom(by: 1 / max(0.2, 1 + event.magnification), at: point)
    }

    func zoomFromCenter(by factor: CGFloat) {
        clearHover()
        guard let view else { return }
        zoom(by: factor, at: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
    }

    func showWholeWorld() {
        clearHover()
        mapCamera.position = .zero
        setCameraScale(fittedScale)
    }

    func centerCamera(on point: CGPoint, animated: Bool = false) {
        cameraInertia.stop()
        clearHover()
        mapCamera.removeAction(forKey: "map.focus")
        let scale = min(mapCamera.xScale, fittedScale / 2.5)
        guard animated, view != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            mapCamera.position = point
            setCameraScale(scale)
            return
        }
        let origin = mapCamera.position
        let initialScale = mapCamera.xScale
        mapCamera.run(.customAction(withDuration: 0.18) { [weak self] _, elapsed in
            let t = min(1, elapsed / 0.18)
            let progress = t * t * (3 - 2 * t)
            guard let self else { return }
            mapCamera.position = CGPoint(x: origin.x + (point.x - origin.x) * progress,
                                         y: origin.y + (point.y - origin.y) * progress)
            applyCameraScale(initialScale + (scale - initialScale) * progress)
            constrainCamera()
            cameraLayoutPending = true
        }, withKey: "map.focus")
    }

    func focusSelection() {
        if let selectedPoint { centerCamera(on: selectedPoint) }
    }

    func updateHover(with event: NSEvent) {
        guard pointerDown == nil, !cameraLayoutPending, let point = viewPoint(event) else { return }
        let scenePoint = convertPoint(fromView: point)
        let cameraPoint = mapCamera.convert(scenePoint, from: self)
        let exclusions = hudObstructions
        guard !exclusions.contains(where: { $0.contains(cameraPoint) }) else {
            clearHover()
            return
        }
        let city: CityOutline?
        if citySelectionEnabled, !military.choosingCountry, !military.moving,
           militaryMarkers.target(at: militaryMarkers.convert(scenePoint, from: self)) == nil {
            let labelID = mapLabels.detail(at: mapLabels.convert(scenePoint, from: self))?.cityID
            city = labelID.flatMap { citiesByID[$0] } ?? cityOutline(at: scenePoint)
        } else {
            city = nil
        }
        guard let country = city.flatMap({ city in countries.first { $0.region.id == city.province } })
                ?? country(at: scenePoint) else {
            clearHover()
            return
        }
        let region = territory(for: country)
        let province = country.region.id
        cityHover.path = city?.city.id == selectedCity?.city.id ? nil : city?.path
        let territory = city.map {
            ScenarioTerritory(name: $0.city.name, owner: region.owner, color: region.color,
                              economy: .init(metrics: [], source: nil), troops: nil, detail: region.name)
        } ?? region
        if hoverReadout?.revision != military.revision || hoverReadout?.province != province {
            hoverReadout = (military.revision, province, military.mapOrderReadout(in: province))
        }
        hoverCard.show(territory, regionID: country.region.id, scenario: scenario,
                       preview: hoverReadout?.value, near: cameraPoint, available: cameraFrame.insetBy(dx: 8, dy: 8),
                       avoiding: exclusions)
    }

    func clearHover() {
        cityHover.path = nil
        hoverCard.isHidden = true
    }

    private func zoom(by factor: CGFloat, at point: CGPoint) {
        mapCamera.removeAction(forKey: "map.focus")
        let anchor = convertPoint(fromView: point)
        let previousScale = mapCamera.xScale
        applyCameraScale(previousScale * factor)
        let offset = 1 - mapCamera.xScale / previousScale
        mapCamera.position.x += (anchor.x - mapCamera.position.x) * offset
        mapCamera.position.y += (anchor.y - mapCamera.position.y) * offset
        constrainCamera()
        cameraLayoutPending = true
    }
}
