import AppKit
import SpriteKit

/// Harita yazılarının hangi ölçekte görüneceği: TEK TABLO.
/// Aralık, sol alttaki ölçek çubuğunun gösterdiği km'dir (yazının bulunduğu enlemde).
/// Ülke ve vilayet adları alanlarına göre, şehir adları MapProjection.cityLabelOpacity ile,
/// kıvrık ülke adları ekrandaki boylarına göre (CountryNameLayer) açılır.
enum LabelKind: CaseIterable {
    case ocean, sea, gulf, strait, island, landArea, mountain, river

    static let scaleRange: [LabelKind: ClosedRange<CGFloat>] = [
        .ocean: 700...100_000,     // Atlas, Hint, Büyük Okyanus
        .sea: 110...4_500,         // Akdeniz, Karadeniz, Hazar…
        .gulf: 60...1_300,         // Basra Körfezi, Marmara, Adriyatik…
        .strait: 0...420,          // İstanbul, Çanakkale, Cebelitarık, Süveyş…
        .island: 0...700,          // Girit, Midilli, Rodos…
        .landArea: 180...3_800,    // Büyük Sahra, Gobi, Sibirya Ormanları…
        .mountain: 0...MapProjection.reliefThreshold, // kabartmayla birlikte
        .river: 0...MapProjection.reliefThreshold,
    ]
}

final class MapLabels: SKNode {
    private enum Priority: Int, CaseIterable {
        case country, capital, region, city, water, island, local
    }

    private final class Entry {
        let node: SKNode
        let footprint: CGRect
        let minimumZoom: CGFloat
        let anchors: [CGPoint]
        let outline: SKShapeNode?
        let regionID: Int?
        let isMerged: Bool
        let detailName: String?
        let cityID: String?
        let isSubdivision: Bool
        let scenario: MapScenario?
        let priority: Priority
        let order: Int
        let owner: String?
        let kind: LabelKind?
        var anchorIndex: Int?

        var isDetail: Bool { detailName != nil || priority == .water || priority == .island }

        init(node: SKNode, footprint: CGRect, minimumZoom: CGFloat, anchors: [CGPoint], outline: SKShapeNode?,
             regionID: Int?, isMerged: Bool, detailName: String?, isSubdivision: Bool, scenario: MapScenario?,
             priority: Priority, order: Int, cityID: String?, owner: String?, kind: LabelKind?) {
            self.node = node
            self.footprint = footprint
            self.minimumZoom = minimumZoom
            self.anchors = anchors
            self.outline = outline
            self.regionID = regionID
            self.isMerged = isMerged
            self.detailName = detailName
            self.isSubdivision = isSubdivision
            self.scenario = scenario
            self.priority = priority
            self.order = order
            self.cityID = cityID
            self.owner = owner
            self.kind = kind
        }
    }

    private var entries: [Entry] = []
    private var orderedBands: [[Entry]]?
    private var layoutScenario: MapScenario?
    private var nextOrder = 0
    private var placed: [(node: SKNode, bounds: CGRect)] = []
    private var markerFrames: [CGRect] = []
    private var suppressedRegions: Set<Int> = []
    private var citiesByID: [String: Entry] = [:]
    // Adı yazılacak şehirler (nil: hepsi).
    var revealedCities: Set<String>?
    // Kıvrık büyük ülke adı görünürken düz etiketi gizlenen bölgeler ve sahipler.
    var arcRegions: Set<Int> = []
    var arcOwners: Set<String> = []
    // Görünen kıvrık ülke adlarının harfleri: deniz, dağ ve bölge yazıları bunların üstüne binmez.
    var arcBlocks: [CGRect] = []

    func addCountry(_ name: String, anchors: [CGPoint], area: CGFloat, outline: SKShapeNode,
                    scenario: MapScenario, regionID: Int? = nil, isMerged: Bool = false, isRegion: Bool = false,
                    owner: String? = nil) {
        let minimumZoom = min(18, max(1, 104 / sqrt(max(1, area))))
        let isMajor = area > 6_000
        let fontSize: CGFloat = isRegion ? 13 : isMajor ? 17 : area > 500 ? 14 : 12
        let nameSize = name.count >= 18 ? min(fontSize, 13) : fontSize
        let tracking: CGFloat = isMajor && name.count < 18 ? 1.35 : isRegion ? 1.05 : 0.85
        let label = MapArtwork.text(name.uppercased(with: Locale(identifier: "tr_TR")), size: nameSize,
                                    color: MapArtwork.atlasCountryInk,
                                    fontName: isRegion ? MapArtwork.atlasTextFont : MapArtwork.atlasDisplayFont,
                                    tracking: tracking)
        addEntry(label, anchors: anchors, footprint: label.frame, minimumZoom: minimumZoom,
                 outline: outline, scenario: scenario, regionID: regionID, isMerged: isMerged,
                 priority: isRegion ? .region : .country, owner: owner)
    }

    func replacePoliticalLabels(suppressing regions: Set<Int>) {
        suppressedRegions = regions
        orderedBands = nil
        entries.removeAll {
            guard $0.isMerged else { return false }
            $0.node.removeFromParent()
            return true
        }
    }

    func addCities(capitals: [MilitaryMap.Capital]) {
        for (name, longitude, latitude, minimumZoom) in Self.cities {
            let point = MapProjection.point(longitude: longitude, latitude: latitude)
            let capital = capitals.contains { hypot($0.point.x - point.x, $0.point.y - point.y) < 0.2 }
            addCity(name, at: point, minimumZoom: minimumZoom, scenario: .modern, isCapital: capital)
        }
        let existing = Self.cities.map { MapProjection.point(longitude: $0.1, latitude: $0.2) }
        for capital in capitals.sorted(by: { ($0.name, $0.point.x, $0.point.y) < ($1.name, $1.point.x, $1.point.y) })
        where !existing.contains(where: {
            hypot($0.x - capital.point.x, $0.y - capital.point.y) < 0.2
        }) {
            addCity(capital.name, at: capital.point, minimumZoom: 1, scenario: .modern, isCapital: true)
        }
        for (name, longitude, latitude, minimumZoom) in Self.islandLabels {
            addCoastalLabel(name, longitude: longitude, latitude: latitude, minimumZoom: minimumZoom,
                            scenario: .modern, priority: .island, kind: .island)
        }
    }

    // Deniz adları uzaktan da okunur; dağ, çöl ve nehir adları kabartmayla birlikte yaklaşınca çıkar.
    func addGeographyLabels() {
        for (name, longitude, latitude, minimumZoom) in Self.seas {
            let kind: LabelKind = name.contains("Okyanus") ? .ocean
                : ["Körfez", "Adriyatik", "Umman", "Baltık"].contains(where: name.contains) ? .gulf : .sea
            addCoastalLabel(name, longitude: longitude, latitude: latitude, minimumZoom: minimumZoom,
                            scenario: .historical, priority: .water, size: kind == .ocean ? 14 : 12, kind: kind)
        }
        // Boğaz ve kanallar: küçük, eğik yazı; yaklaşınca çıkar.
        for (name, longitude, latitude, minimumZoom) in Self.straits {
            addCoastalLabel(name, longitude: longitude, latitude: latitude, minimumZoom: minimumZoom,
                            scenario: .historical, priority: .water, size: 10, kind: .strait)
        }
        // Görünürlük LabelKind tablosundan: dağ ve nehir kabartmayla, çöl ve orman daha uzaktan.
        let areaNames = ["Çöl", "Sahra", "Rubülhali", "Gobi", "Taklamakan", "Kalahari", "Orman", "Yaylası"]
        let rivers = ["Tuna", "Nil", "Fırat", "Dicle", "Volga", "Mississippi"]
        for (name, longitude, latitude, minimumZoom) in Self.landforms {
            let kind: LabelKind = areaNames.contains(where: name.contains) ? .landArea
                : rivers.contains(name) ? .river : .mountain
            let label = MapArtwork.text(name, size: 11, color: MapArtwork.atlasLandformInk,
                                        fontName: MapArtwork.atlasItalicFont, tracking: 1.6)
            addEntry(label, anchors: [MapProjection.point(longitude: longitude, latitude: latitude)],
                     footprint: label.frame, minimumZoom: minimumZoom, scenario: .historical, priority: .local, kind: kind)
        }
    }

    private static let seas: [(String, Double, Double, CGFloat)] = [
        ("Atlas Okyanusu", -35, 32, 1), ("Hint Okyanusu", 76, -18, 1), ("Büyük Okyanus", -140, 8, 1),
        ("Akdeniz", 18, 34.8, 3), ("Karadeniz", 34.5, 43.3, 4), ("Hazar Denizi", 50.7, 41.8, 4),
        ("Kızıldeniz", 38.2, 21, 4), ("Basra Körfezi", 51.4, 27, 6), ("Umman Denizi", 63, 17, 3),
        ("Adriyatik Denizi", 15.8, 42.6, 6), ("Baltık Denizi", 19, 57, 4), ("Kuzey Denizi", 3, 56.5, 4),
        ("Bengal Körfezi", 88, 15, 3), ("Güney Çin Denizi", 114, 14, 3), ("Japon Denizi", 135, 40, 4),
        ("Meksika Körfezi", -90, 25, 3), ("Karayip Denizi", -74, 15, 3), ("Gine Körfezi", 1, 2, 3)
    ]

    private static let straits: [(String, Double, Double, CGFloat)] = [
        ("Cebelitarık Boğazı", -5.6, 35.62, 9), ("Süveyş Kanalı", 32.95, 30.55, 9),
        ("Hürmüz Boğazı", 56.9, 26.2, 7), ("Babülmendep", 43.9, 12.25, 7), ("Kerç Boğazı", 36.25, 45.05, 11),
    ]

    private static let landforms: [(String, Double, Double, CGFloat)] = [
        ("Toros Dağları", 33.2, 37.0, 12), ("Kuzey Anadolu Dağları", 36.8, 40.75, 12), ("Kafkas Dağları", 44.2, 42.8, 8),
        ("Balkan Dağları", 24.6, 42.75, 12), ("Rodop Dağları", 24.4, 41.65, 16), ("Dinar Alpleri", 17.6, 43.7, 12),
        ("Karpat Dağları", 24.8, 47.2, 8), ("Alpler", 10.2, 46.7, 8), ("Pireneler", 0.5, 42.7, 8),
        ("Apeninler", 13.0, 43.0, 12), ("Zagros Dağları", 49.0, 32.6, 8), ("Elbruz Dağları", 51.8, 36.1, 10),
        ("Atlas Dağları", -4.5, 32.5, 7), ("Ural Dağları", 59.5, 59, 5), ("Altay Dağları", 88, 49, 5),
        ("Himalayalar", 84, 29, 4), ("Tanrı Dağları", 80, 42.3, 6), ("And Dağları", -70.5, -22, 4),
        ("Kayalık Dağlar", -112, 45, 4), ("Apalaş Dağları", -80.5, 37.5, 6), ("Habeş Yaylası", 39, 10, 6),
        ("Büyük Sahra", 10, 23, 3), ("Libya Çölü", 25, 25, 5), ("Rubülhali", 51, 19.5, 5), ("Suriye Çölü", 39.8, 32.8, 10),
        ("Gobi Çölü", 104, 43, 4), ("Taklamakan", 83, 39, 6), ("Kalahari", 22, -23, 5), ("Sibirya Ormanları", 100, 62, 3),
        ("Amazon Ormanları", -64, -4.5, 3), ("Kongo Ormanları", 22, 0.5, 4), ("Anadolu Yaylası", 33.5, 38.9, 12),
        ("Tuna", 26.6, 44.0, 18), ("Nil", 31.6, 26.2, 10), ("Fırat", 40.5, 35.0, 14), ("Dicle", 43.9, 34.6, 14),
        ("Volga", 46.8, 49.5, 8), ("Mississippi", -90.6, 34, 8)
    ]

    func addWaterLabels() {
        for (name, longitude, latitude, minimumZoom) in Self.waterLabels {
            let kind: LabelKind = name.contains("Boğaz") ? .strait : name.contains("Marmara") ? .gulf : .sea
            addCoastalLabel(name, longitude: longitude, latitude: latitude, minimumZoom: minimumZoom,
                            scenario: nil, priority: .water, kind: kind)
        }
    }

    private func addCoastalLabel(_ name: String, longitude: Double, latitude: Double, minimumZoom: CGFloat,
                                 scenario: MapScenario?, priority: Priority, size: CGFloat = 12, kind: LabelKind? = nil) {
        let label = MapArtwork.text(name, size: size, color: MapArtwork.atlasWaterInk,
                                    fontName: MapArtwork.atlasItalicFont, tracking: 0.45)
        addEntry(label, anchors: [MapProjection.point(longitude: longitude, latitude: latitude)],
                 footprint: label.frame, minimumZoom: minimumZoom, scenario: scenario, priority: priority, kind: kind)
    }

    func addCity(_ name: String, at point: CGPoint, minimumZoom: CGFloat, scenario: MapScenario, isCapital: Bool = false, cityID: String? = nil) {
        let marker = SKNode()
        let dot = SKShapeNode(circleOfRadius: isCapital ? 2.7 : 1.9)
        dot.fillColor = MapArtwork.atlasCityMark
        dot.strokeColor = MapArtwork.ink.withAlphaComponent(0.60)
        dot.lineWidth = 0.55
        marker.addChild(dot)
        let label = MapArtwork.text(name, size: isCapital ? 13 : 12, color: MapArtwork.atlasCityInk,
                                    fontName: isCapital ? MapArtwork.atlasDisplayFont : MapArtwork.atlasTextFont)
        label.horizontalAlignmentMode = .left
        label.position.x = 7
        marker.addChild(label)
        addEntry(marker, anchors: [point], footprint: marker.calculateAccumulatedFrame(),
                 minimumZoom: minimumZoom, detailName: name, scenario: scenario,
                 priority: isCapital ? .capital : .city, cityID: cityID)
    }

    func addSubdivision(_ name: String, anchors: [CGPoint], area: CGFloat, outline: SKShapeNode) {
        let label = MapArtwork.text(name, size: 12, color: MapArtwork.atlasCityInk,
                                    fontName: MapArtwork.atlasItalicFont, tracking: 0.35)
        addEntry(label, anchors: anchors, footprint: label.frame,
                 minimumZoom: min(30, max(3.8, 37 / sqrt(max(0.5, area)))),
                 outline: outline, detailName: name, isSubdivision: true, scenario: .modern, priority: .local)
    }

    func removeSubdivisions() {
        orderedBands = nil
        entries.removeAll {
            guard $0.isSubdivision else { return false }
            $0.node.removeFromParent()
            return true
        }
    }

    private func addEntry(_ node: SKNode, anchors: [CGPoint], footprint: CGRect, minimumZoom: CGFloat,
                          outline: SKShapeNode? = nil, detailName: String? = nil, isSubdivision: Bool = false, scenario: MapScenario? = nil,
                          regionID: Int? = nil, isMerged: Bool = false, priority: Priority, cityID: String? = nil,
                          owner: String? = nil, kind: LabelKind? = nil) {
        node.isHidden = true
        addChild(node)
        let entry = Entry(node: node, footprint: footprint, minimumZoom: minimumZoom,
                          anchors: anchors, outline: outline, regionID: regionID, isMerged: isMerged,
                          detailName: detailName, isSubdivision: isSubdivision, scenario: scenario,
                          priority: priority, order: nextOrder, cityID: cityID, owner: owner, kind: kind)
        nextOrder += 1
        entries.append(entry)
        if let cityID { citiesByID[cityID] = entry }
        orderedBands = nil
    }

    func update(viewport: CGRect, scale: CGFloat, zoom: CGFloat, exclusions: [CGRect], scenario: MapScenario, detailOpacity: CGFloat, cityOpacity: CGFloat? = nil, selectedCityID: String? = nil) {
        placed.removeAll(keepingCapacity: true)
        markerFrames.removeAll(keepingCapacity: true)
        guard !isHidden else { return }
        if layoutScenario != scenario {
            layoutScenario = scenario
            orderedBands = nil
            for entry in entries where entry.scenario != nil && entry.scenario != scenario {
                entry.node.isHidden = true
                entry.anchorIndex = nil
            }
        }
        if orderedBands == nil {
            var bands = Array(repeating: [Entry](), count: Priority.allCases.count)
            for entry in entries where entry.scenario == nil || entry.scenario == scenario {
                bands[entry.priority.rawValue].append(entry)
            }
            for index in bands.indices {
                bands[index].sort {
                    if $0.isMerged != $1.isMerged { return $0.isMerged }
                    return ($0.minimumZoom, $0.order) < ($1.minimumZoom, $1.order)
                }
            }
            orderedBands = bands
        }
        let admission = viewport.insetBy(dx: 9 * scale, dy: 9 * scale)
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        var occupied = exclusions
        var newcomers: [Entry] = []
        func place(_ entry: Entry) {
            let previous = entry.anchorIndex
            entry.anchorIndex = nil
            defer {
                let hidden = entry.anchorIndex == nil
                if entry.node.isHidden != hidden { entry.node.isHidden = hidden }
            }
            if let id = entry.regionID, suppressedRegions.contains(id) || arcRegions.contains(id) { return }
            if let owner = entry.owner, arcOwners.contains(owner) { return }
            if let id = entry.cityID, revealedCities?.contains(id) == false { return }
            let detail = entry.kind == nil && entry.isDetail
            let opacity = entry.detailName != nil ? cityOpacity ?? detailOpacity : detailOpacity
            if let kind = entry.kind, let range = LabelKind.scaleRange[kind], let anchor = entry.anchors.first {
                // Görünmekte olan yazı sınırda titremesin diye biraz pay bırakılır.
                let slack: CGFloat = previous == nil ? 1 : 1.06
                let kilometers = MapProjection.kilometersPerUnit(at: anchor) * scale * MapProjection.scaleBarWidth
                guard kilometers >= range.lowerBound / slack, kilometers <= range.upperBound * slack else { return }
            } else {
                guard (!detail || opacity > 0),
                      zoom >= entry.minimumZoom * (previous == nil ? 1 : 0.94) else { return }
            }
            let yieldsToArcs = entry.priority == .water || entry.priority == .local
                || entry.priority == .island || entry.priority == .region
            let scaled = entry.footprint.applying(transform)
            func tryAnchor(_ index: Int, within limit: CGRect) -> Bool {
                let position = entry.anchors[index]
                guard limit.contains(position) else { return false }
                let footprint = scaled.offsetBy(dx: position.x, dy: position.y)
                let padding = footprint.insetBy(dx: -5 * scale, dy: -4 * scale)
                guard limit.contains(padding), !occupied.contains(where: { $0.intersects(padding) }) else { return false }
                if yieldsToArcs, arcBlocks.contains(where: { $0.intersects(padding) }) { return false }
                if let outline = entry.outline?.path, !Self.fits(footprint, inside: outline) { return false }
                entry.anchorIndex = index
                if entry.node.position != position { entry.node.position = position }
                if entry.node.xScale != scale { entry.node.setScale(scale) }
                let alpha = detail ? opacity : 1
                if entry.node.alpha != alpha { entry.node.alpha = alpha }
                occupied.append(padding)
                placed.append((entry.node, padding))
                return true
            }
            if let previous, tryAnchor(previous, within: viewport) { return }
            for index in entry.anchors.indices where index != previous {
                if tryAnchor(index, within: admission) { return }
            }
        }
        // Retain valid anchors before admitting peers. A higher-priority band can
        // still displace a lower one, and new labels have an extra viewport margin.
        let selected = selectedCityID.flatMap { citiesByID[$0] }
        if let selected, selected.scenario == scenario { place(selected) }
        for band in orderedBands ?? [] {
            newcomers.removeAll(keepingCapacity: true)
            for entry in band where entry !== selected {
                if entry.anchorIndex != nil { place(entry) } else { newcomers.append(entry) }
            }
            for entry in newcomers {
                place(entry)
            }
        }
    }

    func avoidMarkerFrames(_ frames: [CGRect]) {
        guard markerFrames != frames else { return }
        markerFrames = frames
        for (node, bounds) in placed {
            let covered = frames.contains { $0.intersects(bounds) }
            if node.isHidden != covered { node.isHidden = covered }
        }
    }

    func detail(at point: CGPoint) -> (name: String, anchor: CGPoint, cityID: String?)? {
        guard !isHidden else { return nil }
        for entry in entries.reversed() where !entry.node.isHidden && entry.node.alpha >= 0.15 {
            guard let name = entry.detailName else { continue }
            let local = convert(point, to: entry.node)
            if entry.footprint.insetBy(dx: -4, dy: -4).contains(local) {
                return (name, entry.node.position, entry.cityID)
            }
        }
        return nil
    }

    #if DEBUG
    func baselineCityLabelPoint(_ id: String) -> CGPoint? {
        entries.first { $0.cityID == id && !$0.node.isHidden && $0.node.alpha >= 0.15 }.map {
            convert(CGPoint(x: $0.footprint.midX, y: $0.footprint.midY), from: $0.node)
        }
    }
    #endif

    private static func fits(_ frame: CGRect, inside outline: CGPath) -> Bool {
        guard outline.boundingBoxOfPath.contains(frame) else { return false }
        for y in [frame.minY, frame.midY, frame.maxY] {
            for x in [frame.minX, frame.midX, frame.maxX] {
                guard outline.contains(CGPoint(x: x, y: y)) else { return false }
            }
        }
        return true
    }

    private static let cities: [(String, Double, Double, CGFloat)] = [
        ("İstanbul", 28.9784, 41.0082, 4), ("Ankara", 32.8597, 39.9334, 4),
        ("Atina", 23.7275, 37.9838, 5), ("Sofya", 23.3219, 42.6977, 5),
        ("Roma", 12.4964, 41.9028, 4), ("Paris", 2.3522, 48.8566, 4),
        ("Londra", -0.1276, 51.5072, 4), ("Berlin", 13.4050, 52.5200, 4),
        ("Viyana", 16.3738, 48.2082, 5), ("Madrid", -3.7038, 40.4168, 4),
        ("Lizbon", -9.1393, 38.7223, 5), ("Varşova", 21.0122, 52.2297, 5),
        ("Kiev", 30.5234, 50.4501, 5), ("Moskova", 37.6173, 55.7558, 4),
        ("Kahire", 31.2357, 30.0444, 4), ("Şam", 36.2765, 33.5138, 5),
        ("Bağdat", 44.3661, 33.3152, 5), ("Tahran", 51.3890, 35.6892, 4),
        ("Bakü", 49.8671, 40.4093, 6), ("Tiflis", 44.8271, 41.7151, 6),
        ("Riyad", 46.6753, 24.7136, 5), ("Addis Ababa", 38.7578, 9.0300, 5),
        ("Nairobi", 36.8219, -1.2921, 5), ("Dakar", -17.4479, 14.7167, 5),
        ("Rabat", -6.8498, 34.0209, 5), ("Cape Town", 18.4241, -33.9249, 5),
        ("Yeni Delhi", 77.2090, 28.6139, 4), ("Pekin", 116.4074, 39.9042, 4),
        ("Tokyo", 139.6917, 35.6895, 4), ("Seul", 126.9780, 37.5665, 5),
        ("Bangkok", 100.5018, 13.7563, 5), ("Cakarta", 106.8456, -6.2088, 5),
        ("Sidney", 151.2093, -33.8688, 5), ("Wellington", 174.7762, -41.2866, 5),
        ("New York", -74.0060, 40.7128, 4), ("Washington", -77.0369, 38.9072, 5),
        ("Los Angeles", -118.2437, 34.0522, 5), ("Ottawa", -75.6972, 45.4215, 5),
        ("Meksiko", -99.1332, 19.4326, 4), ("Bogotá", -74.0721, 4.7110, 5),
        ("Lima", -77.0428, -12.0464, 5), ("Brasília", -47.8825, -15.7942, 5),
        ("Buenos Aires", -58.3816, -34.6037, 4), ("Santiago", -70.6693, -33.4489, 5),
        ("İzmir", 27.1428, 38.4237, 8), ("Bursa", 29.0610, 40.1885, 9),
        ("Edirne", 26.5557, 41.6771, 9), ("Antalya", 30.7133, 36.8969, 8),
        ("Konya", 32.4846, 37.8746, 8), ("Trabzon", 39.7200, 41.0027, 8),
        ("Erzurum", 41.2769, 39.9055, 9), ("Diyarbakır", 40.2306, 37.9144, 8),
        ("Selanik", 22.9444, 40.6401, 8), ("Plovdiv", 24.7453, 42.1354, 9),
        ("Üsküp", 21.4254, 41.9981, 8), ("Belgrad", 20.4489, 44.7866, 7),
        ("Saraybosna", 18.4131, 43.8563, 8), ("Bükreş", 26.1025, 44.4268, 7),
        ("İskenderiye", 29.9187, 31.2001, 8), ("Halep", 37.1612, 36.2021, 8)
    ]

    private static let waterLabels: [(String, Double, Double, CGFloat)] = [
        ("Ege Denizi", 24.93, 37.17, 7), ("Marmara Denizi", 28.09, 40.72, 15),
        ("Çanakkale Boğazı", 26.02, 40.03, 29), ("İstanbul Boğazı", 29.30, 41.52, 29)
    ]

    private static let islandLabels: [(String, Double, Double, CGFloat)] = [
        ("Girit", 24.81, 35.19, 11), ("Midilli", 26.28, 39.22, 17),
        ("Sakız", 26.03, 38.43, 21), ("Sisam", 26.82, 37.74, 22),
        ("Rodos", 28.03, 36.17, 16), ("İstanköy", 27.24, 36.85, 24),
        ("Limni", 25.24, 39.91, 21), ("Gökçeada", 25.86, 40.16, 24),
        ("Bozcaada", 26.04, 39.82, 36), ("Marmara Adası", 27.63, 40.60, 30)
    ]
}
