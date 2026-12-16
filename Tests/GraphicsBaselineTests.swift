#if DEBUG
import AppKit
import CoreImage
import CoreText
import CryptoKit
import SpriteKit
import SwiftUI
import Testing
@testable import OttomanMap

@MainActor
struct GraphicsBaselineTests {
    private struct Scene {
        let name: String
        let era: MapScenario
        let longitude: Double
        let latitude: Double
        let owner: String
        let origin: String
        let destination: String

        var center: CGPoint { MapProjection.point(longitude: longitude, latitude: latitude) }
    }

    private enum Workload: String, CaseIterable {
        case still, pan, zoom, marching

        func pose(for scene: Scene, frame: Int) -> (CGPoint, CGFloat) {
            let phase = Double(frame) * 2 * .pi / 120
            switch self {
            case .still, .marching: return (scene.center, 198)
            case .pan:
                return (CGPoint(x: scene.center.x + 24 * sin(phase),
                                y: scene.center.y + 14 * sin(2 * phase)), 198)
            case .zoom:
                return (scene.center, 320 + 205 * sin(phase))
            }
        }
    }

    private let scenes = [
        Scene(name: "1877-rumeli-ege-anadolu", era: .historical, longitude: 26.5, latitude: 40,
              owner: "ottoman", origin: "osmanli-rumeli", destination: "anadolu"),
        Scene(name: "1877-misir-sina", era: .historical, longitude: 33, latitude: 29.5,
              owner: "ottoman", origin: "misir", destination: "suriye-levant"),
        Scene(name: "2026-benelux-rhein", era: .modern, longitude: 6, latitude: 49.3,
              owner: "FRA", origin: "FRA", destination: "DEU"),
    ]
    private let size = CGSize(width: 1100, height: 680)
    private let warmup = 30
    private let samples = 180
    private let cadence = 60.0

    @Test func atlasLabelsKeepTheirPeerAndDetailGate() {
        let labels = MapLabels()
        labels.addCity("Edirne", at: CGPoint(x: 8, y: 70), minimumZoom: 4, scenario: .historical)
        labels.addCity("İstanbul", at: CGPoint(x: 34, y: 70), minimumZoom: 4, scenario: .historical)
        func visible(_ x: CGFloat, _ distance: CGFloat, in era: MapScenario = .historical) -> [String] {
            labels.update(viewport: CGRect(x: x, y: 0, width: 240, height: 160),
                          scale: 1, zoom: 12, exclusions: [], scenario: era,
                          detailOpacity: MapProjection.detailOpacity(for: distance))
            return labels.children.filter { !$0.isHidden }.flatMap(\.children)
                .compactMap { ($0 as? SKLabelNode)?.attributedText?.string }
        }
        #expect(visible(0, 115) == ["İstanbul"])
        #expect(visible(-9, 115) == ["İstanbul"])
        #expect(visible(-7, 115) == ["İstanbul"])
        #expect(visible(-9, 200).isEmpty)
        #expect(visible(-20, 198) == ["Edirne"])
        #expect(visible(-9, 115, in: .modern).isEmpty)
    }

    @Test func sameNamedCityLabelsKeepDistinctHitIdentities() {
        let labels = MapLabels()
        labels.addCity("Örnek", at: CGPoint(x: 20, y: 45), minimumZoom: 4, scenario: .historical, cityID: "a")
        labels.addCity("Örnek", at: CGPoint(x: 155, y: 45), minimumZoom: 4, scenario: .historical, cityID: "b")
        labels.update(viewport: CGRect(x: 0, y: 0, width: 260, height: 140),
                      scale: 1, zoom: 12, exclusions: [], scenario: .historical, detailOpacity: 1)
        #expect(labels.detail(at: CGPoint(x: 20, y: 45))?.cityID == "a")
        #expect(labels.detail(at: CGPoint(x: 155, y: 45))?.cityID == "b")
    }

    @Test func historicalBoundaryGeometryAndFade() {
        let segments: [[CGPoint]] = [
            [.init(x: 0, y: 0), .init(x: 4, y: 0)],
            [.init(x: 7, y: 0), .init(x: 2, y: 0)],
            [.init(x: 4, y: 0), .init(x: 4, y: 3)]
        ]
        let seam = MapBorderGeometry.uniqueCityLinework(segments)
        #expect(MapBorderGeometry.lineLength(seam) == 10)
        let priority = CGMutablePath()
        priority.addLines(between: [.init(x: 2, y: 0), .init(x: 5, y: 0)])
        let clipped = MapBorderGeometry.uniqueCityLinework(segments, excluding: MapBorderGeometry.makeTiles([priority]))
        #expect(MapBorderGeometry.lineLength(clipped) == 7)
        let nearbyShore = CGMutablePath()
        nearbyShore.addLines(between: [.init(x: 0, y: 0.001), .init(x: 7, y: 0.001)])
        let separated = MapBorderGeometry.uniqueCityLinework(segments, excluding: MapBorderGeometry.makeTiles([nearbyShore]))
        #expect(MapBorderGeometry.lineLength(separated) == 10)
        let linked = MapBorderGeometry.uniqueCityLinework([
            [.init(x: 0, y: 0), .init(x: 0.00001, y: 0)],
            [.init(x: 0.00001, y: 0), .init(x: 0.00001, y: 0.00001)]
        ])
        #expect(abs(MapBorderGeometry.lineLength(linked) - 0.00002) < 0.0000008)
        #expect(MapProjection.cityBoundaryOpacity(for: 202) == 0)
        #expect(MapProjection.cityBoundaryOpacity(for: 200) == 0)
        #expect(MapProjection.cityBoundaryOpacity(for: 199) < 0.001)
        #expect(MapProjection.cityBoundaryOpacity(for: 155) == 0.5)
        #expect(MapProjection.cityBoundaryOpacity(for: 110) == 1)
        #expect(MapProjection.cityLabelOpacity(for: 170) == 0)
        #expect(MapProjection.cityLabelOpacity(for: 155) < MapProjection.cityBoundaryOpacity(for: 155))

        let base = NSColor(srgbRed: 0.37, green: 0.32, blue: 0.28, alpha: 1)
        #expect(abs(MapArtwork.cityBoundary(on: base, opacity: 0).redComponent - base.redComponent) < 0.000001)
        #expect(MapArtwork.cityBoundary(on: base, opacity: 0.6).alphaComponent == 1)

        let layer = HistoricalBoundaryLayer()
        layer.installCities([1: [.init(cities: ["a", "b"], path: seam)]])
        let visible = CGRect(x: -10, y: -10, width: 50, height: 50)
        layer.layout(viewport: visible, scale: 0.1, distance: 199)
        let stroke = layer.childNode(withName: "map.cityBoundary") as? SKShapeNode
        #expect(abs((stroke?.lineWidth ?? 0) - MapProjection.strokeScale(0.1) * HistoricalBoundaryLayer.cityWidth) < 0.000001)
        let prepared = stroke?.path
        layer.layout(viewport: visible, scale: 0.05, distance: 120)
        #expect(abs((stroke?.lineWidth ?? 0) - MapProjection.strokeScale(0.05) * HistoricalBoundaryLayer.cityWidth) < 0.000001)
        #expect(stroke?.path == prepared)
        layer.layout(viewport: .init(x: 100, y: 100, width: 10, height: 10), scale: 0.05, distance: 120)
        #expect(stroke?.isHidden == true)
        layer.layout(viewport: visible, scale: 0.1, distance: 201)
        #expect(layer.isHidden)
        layer.updateControl(provinces: [1: "old"], cities: ["a": "new"], colors: ["new": .red])
        layer.layout(viewport: visible, scale: 0.1, distance: 300)
        #expect(stroke?.isHidden == false)
        #expect(stroke?.strokeColor == MapArtwork.atlasFrontier)
        #expect(layer.children.filter { $0.name == "map.cityBoundary" }.count == 1)
        layer.updateControl(provinces: [1: "old"], cities: ["a": "new", "b": "new"], colors: ["new": .red])
        layer.layout(viewport: visible, scale: 0.1, distance: 110)
        let white = stroke?.strokeColor.usingColorSpace(.sRGB)
        // Sıcak beyaz, ince ve yarı saydam şehir çizgisi.
        #expect(abs((white?.redComponent ?? 0) - 1) < 0.001 && abs((white?.greenComponent ?? 0) - 0.985) < 0.001
                && abs((white?.blueComponent ?? 0) - 0.95) < 0.001)
        #expect(abs((white?.alphaComponent ?? 0) - 0.56 * layer.cityOpacity) < 0.001)
        #expect(stroke?.path == prepared)
    }

    @Test func historicalOverviewDoesNotCloseOpenPoliticalBorders() throws {
        let scene = MapScene(size: size)
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()

        let center = MapProjection.point(longitude: 30.8, latitude: 40)
        // The 500 km tick in the captured window spans roughly 66 screen points.
        camera(scene, center: center, targetKM: 880)
        scene.update(0)
        #expect(scene.baselineView.barKM == 500)
        let frontiers = try #require(scene.renderPlan(at: -1).inland?.tiles)

        func hasFrontier(from a: CGPoint, to b: CGPoint) -> Bool {
            let point = MapProjection.point(longitude: (a.x + b.x) / 2, latitude: (a.y + b.y) / 2)
            return frontiers.contains { tile in
                tile.bounds.insetBy(dx: -0.04, dy: -0.04).contains(point)
                    && tile.path.copy(strokingWithWidth: 0.08, lineCap: .butt, lineJoin: .round, miterLimit: 2).contains(point)
            }
        }

        let unwanted: [(String, CGPoint, CGPoint)] = [
            ("Biskay", .init(x: -0.65644, y: 42.85427), .init(x: -4.53327, y: 48.02471)),
            ("Alpler", .init(x: 7.16, y: 47.57), .init(x: 6.19371, y: 43.10736)),
            ("Balkanlar", .init(x: 20.69795, y: 43.3406), .init(x: 22.58, y: 39.18)),
            ("Libya kıyısı", .init(x: 11.38071, y: 32.40077), .init(x: 15.36205, y: 31.96548)),
            ("Libya–Mısır", .init(x: 31.97785, y: 18.81140), .init(x: 19.94170, y: 31.95753)),
            ("Hazar'ın doğusu", .init(x: 61.56709, y: 43.94782), .init(x: 52.73553, y: 45.34941)),
            ("Basra Körfezi", .init(x: 61.383, y: 25.21329), .init(x: 48.65, y: 30))
        ]
        for (name, a, b) in unwanted { #expect(!hasFrontier(from: a, to: b), "\(name)") }
        // Şattülarap (Osmanlı–İran) ve Rusya–Hive hattından birer OpenHistoricalMap parçası.
        #expect(hasFrontier(from: .init(x: 48.40635, y: 30.20249), to: .init(x: 48.27113, y: 30.33523)))
        #expect(hasFrontier(from: .init(x: 57.66174, y: 43.06889), to: .init(x: 58.64776, y: 43.107)))

        if let file = ProcessInfo.processInfo.environment["OTTOMAN_FRONTIER_RECHECK"] {
            let image = try #require(rasterAndOverlays(scene, pixelsPerPoint: 2, continuousBase: true))
            try png(image, to: URL(fileURLWithPath: file))
        }
    }

    @Test func historicalBoundaryContactSheets() async throws {
        guard let folder = ProcessInfo.processInfo.environment["OTTOMAN_CITY_BOUNDARIES"] else { return }
        let output = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let sites = [
            ("rumeli-ege", 26.5, 40.0), ("istanbul-canakkale", 28.0, 40.7),
            ("anadolu-iran", 44.5, 38.3), ("sirbistan", 20.8, 44.1), ("abd-denver", -104.99, 39.74),
            ("midilli", 26.30, 39.19)
        ]
        let scene = MapScene(size: size)
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        var poses = ["sahne,mesafe_km,merkez_boylam,merkez_enlem,olcek,hat_gecisi,katman_gosterildi,gorunen_dugumler"]
        var crossings = ["sahne,kosu,ornek,kilometre,ilk_gecis,cpu_ms"]
        for (name, lon, lat) in sites {
            let requested = MapProjection.point(longitude: lon, latitude: lat)
            camera(scene, center: requested, targetKM: 210)
            scene.update(0)
            let ready = await wait { scene.baselineSurface.baselineTileState.running == 0 }
            try #require(ready)
            // Include the very first crossing before any photographed close-up.
            for cycle in 0..<3 {
                let distances: [CGFloat] = [204, 201, 200.1, 199.9, 198, 195, 198, 199.9, 200.1, 203]
                for (i, distance) in distances.enumerated() {
                    let start = DispatchTime.now().uptimeNanoseconds
                    camera(scene, center: requested, targetKM: distance)
                    scene.update(Double(i))
                    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
                    crossings.append("\(name),\(cycle + 1),\(i),\(distance),\(cycle == 0 && i == 3),\(number(elapsed))")
                    if distance >= 200 { #expect(scene.baselineCityOpacity == 0) }
                }
                let idle = await wait { scene.baselineSurface.baselineTileState.running == 0 }
                try #require(idle)
            }
            let distances: [CGFloat] = name == "istanbul-canakkale" ? [500, 202, 198, 155, 115, 95] : [500, 202, 198, 155, 115]
            for distance in distances {
                camera(scene, center: requested, targetKM: distance)
                scene.update(0)
                let settled = await wait {
                    let tiles = scene.baselineSurface.baselineTileState
                    return tiles.wanted > 0 && tiles.wanted == tiles.ready && tiles.running == 0
                }
                try #require(settled)
                let view = scene.baselineView
                let center = scene.captureSession().center
                let actual = view.scale * MapProjection.kilometersPerUnit(at: center) * MapProjection.scaleBarWidth
                poses.append("\(name),\(number(actual)),\(number(center.x / 4)),\(number(center.y / 4)),\(number(view.scale)),\(number(scene.baselineCityOpacity)),\(!scene.baselineLayers.administrative.isHidden),\(visibleNodes(in: scene))")
                let image = try #require(rasterAndOverlays(scene, continuousBase: true))
                try png(image, to: output.appendingPathComponent("\(name)-\(Int(distance))km.png"))
                if distance == 115 {
                    let retina = try #require(rasterAndOverlays(scene, pixelsPerPoint: 2, continuousBase: true))
                    try png(retina, to: output.appendingPathComponent("\(name)-115km-2x.png"))
                    if name == "rumeli-ege" {
                        try png(try #require(rasterAndOverlays(scene)),
                                to: output.appendingPathComponent("\(name)-115km-tiles.png"))
                    }
                }
            }
        }
        var motion = ["width,movement,frame,cpu_ms,visible_nodes,edirne,city_opacity"]
        let edirne = MapProjection.point(longitude: 26.56, latitude: 41.68)
        for width: CGFloat in [1100, 620] {
            scene.size = CGSize(width: width, height: size.height)
            for mode in ["slow", "fast", "zoom", "threshold", "horizontal", "vertical"] {
                func pose(_ frame: Int) -> (CGPoint, CGFloat) {
                    let phase = Double(frame) * 2 * .pi / 120
                    let center: CGPoint
                    let distance: CGFloat
                    switch mode {
                    case "slow", "fast":
                        let amplitude = mode == "slow" ? 2.0 : 24.0
                        center = CGPoint(x: edirne.x + amplitude * sin(phase), y: edirne.y + amplitude * 0.58 * sin(2 * phase))
                        distance = 115
                    case "horizontal":
                        center = CGPoint(x: edirne.x + 2 * sin(phase), y: edirne.y)
                        distance = 115
                    case "vertical":
                        center = CGPoint(x: edirne.x, y: edirne.y + 2 * sin(phase))
                        distance = 115
                    case "zoom":
                        center = edirne
                        distance = 320 + 205 * sin(phase)
                    default:
                        center = edirne
                        distance = 200 + 2 * sin(8 * phase)
                    }
                    return (center, distance)
                }
                for frame in 0..<210 {
                    let (center, distance) = pose(frame)
                    let start = DispatchTime.now().uptimeNanoseconds
                    camera(scene, center: center, targetKM: distance)
                    scene.update(Double(frame))
                    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
                    if frame >= 30 {
                        let visible = scene.baselineLayers.labels.children.filter { !$0.isHidden }.flatMap(\.children)
                            .contains { ($0 as? SKLabelNode)?.attributedText?.string == "Edirne" }
                        motion.append("\(width),\(mode),\(frame),\(number(elapsed)),\(visibleNodes(in: scene)),\(visible),\(number(scene.baselineCityOpacity))")
                    }
                    await Task.yield()
                }
                for frame in 26...32 {
                    let (center, distance) = pose(frame)
                    camera(scene, center: center, targetKM: distance)
                    scene.update(Double(frame))
                    if frame >= 30 {
                        let image = try #require(rasterAndOverlays(scene, continuousBase: true))
                        try png(image, to: output.appendingPathComponent("edirne-\(Int(width))-\(mode)-\(frame).png"))
                        if width == 1100, ["slow", "horizontal", "vertical"].contains(mode) {
                            let retina = try #require(rasterAndOverlays(scene, pixelsPerPoint: 2, continuousBase: true))
                            try png(retina, to: output.appendingPathComponent("edirne-\(mode)-\(frame)-2x.png"))
                        }
                    }
                }
                camera(scene, center: edirne, targetKM: 115)
                scene.update(0)
            }
        }
        try (motion.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("hareket.csv"), atomically: true, encoding: .utf8)
        try (poses.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("kameralar.csv"), atomically: true, encoding: .utf8)
        try (crossings.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("esik-cpu.csv"), atomically: true, encoding: .utf8)
    }

    @Test func referenceAtlasViews() async throws {
        guard let folder = ProcessInfo.processInfo.environment["OTTOMAN_REFERENCE_ATLAS"] else { return }
        let output = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let scene = MapScene(size: size)
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        for (name, longitude, latitude, distance) in [
            ("referans-alani", 34.0, 34.5, 920.0), ("arabistan", 45.5, 21.0, 390.0),
            ("afrika", 16.0, 12.0, 620.0), ("kashgar", 80.0, 39.0, 310.0),
            ("iran-bati", 45.6, 35.6, 420.0), ("misir", 30.5, 27.0, 420.0),
            ("korfez", 49.3, 28.0, 250.0), ("yunanistan", 22.8, 38.1, 155.0),
            ("cezayir-tunus", 8.3, 35.7, 180.0)
        ] {
            camera(scene, center: MapProjection.point(longitude: longitude, latitude: latitude), targetKM: distance)
            scene.update(0)
            let image = try #require(rasterAndOverlays(scene, continuousBase: true))
            try png(image, to: output.appendingPathComponent(name + ".png"))
        }
    }

    @Test func atlasFinalAcceptance() async throws {
        guard let folder = ProcessInfo.processInfo.environment["OTTOMAN_ATLAS_ACCEPTANCE"] else { return }
        let output = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let scene = MapScene(size: size)
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let engine = try #require(scene.military.engine)
        let start = engine.state
        install(start, theater: engine.theater, into: scene)
        let edirne = try #require(HistoricalCityAtlas.citiesByID["city-0010"])
        let straits = MapProjection.point(longitude: 28, latitude: 40.7)
        let sites = [
            ("rumeli-ege", MapProjection.point(longitude: 26.5, latitude: 40)),
            ("edirne", edirne.selectionPoint), ("bogazlar", straits),
            ("anadolu-iran", MapProjection.point(longitude: 44.5, latitude: 38.3)),
            ("sirbistan", MapProjection.point(longitude: 20.8, latitude: 44.1)),
            ("denver", MapProjection.point(longitude: -104.99, latitude: 39.74)),
            ("kismi-fetih", edirne.selectionPoint)
        ]
        var stats = ["site,pass,frame,distance,cpu_ms,nodes,opacity,label"]
        for (name, point) in sites {
            if name == "kismi-fetih" {
                var state = start
                state.cityOwners = [edirne.id: "russia"]
                install(state, theater: engine.theater, into: scene)
            }
            camera(scene, center: point, targetKM: 420)
            scene.update(0)
            try #require(await wait { scene.baselineSurface.baselineTileState.running == 0 })
            for pass in 0...2 {
                let distances: [CGFloat] = [210, 201, 200.1, 199.9, 199, 161, 159, 111, 109, 101, 99, 109, 111, 199.9, 200.1, 210]
                for (frame, distance) in distances.enumerated() {
                    let begin = DispatchTime.now().uptimeNanoseconds
                    camera(scene, center: point, targetKM: distance)
                    scene.update(Double(frame))
                    let ms = Double(DispatchTime.now().uptimeNanoseconds - begin) / 1_000_000
                    stats.append("\(name),\(pass),\(frame),\(distance),\(ms),\(visibleNodes(in: scene)),\(scene.baselineCityOpacity),\(scene.baselineCityLabelPoint(edirne.id) != nil)")
                }
                try #require(await wait { scene.baselineSurface.baselineTileState.running == 0 })
            }
            for distance: CGFloat in [420, 200.1, 199.9, 161, 159, 155, 136, 134, 111, 109, 101, 100, 99] {
                camera(scene, center: point, targetKM: distance)
                scene.update(0)
                if ["edirne", "kismi-fetih"].contains(name), distance == 100 {
                    scene.baselineSelectCityAt(edirne.selectionPoint)
                    #expect(scene.baselineCityCard?.name == edirne.name)
                    if name == "kismi-fetih" { #expect(scene.baselineCityCard?.owner == engine.ownerName("russia")) }
                }
                let image = try #require(rasterAndOverlays(scene, continuousBase: true))
                try png(image, to: output.appendingPathComponent("\(name)-\(distance).png"))
                if distance == 100 {
                    let retina = try #require(rasterAndOverlays(scene, pixelsPerPoint: 2, continuousBase: true))
                    try png(retina, to: output.appendingPathComponent("\(name)-100-2x.png"))
                    if ["edirne", "bogazlar", "anadolu-iran", "kismi-fetih"].contains(name) {
                        let crop = try #require(retina.cropping(to: CGRect(x: 700, y: 350, width: 800, height: 650)))
                        try png(crop, to: output.appendingPathComponent("\(name)-detail.png"))
                        let normalCrop = try #require(image.cropping(to: CGRect(x: 350, y: 175, width: 400, height: 325)))
                        try png(normalCrop, to: output.appendingPathComponent("\(name)-detail-1x.png"))
                    }
                }
                if distance == 100, name == "edirne" {
                    scene.restoreSession(.init(scenario: .historical, center: point, zoom: 1, selection: nil))
                }
            }
        }
        install(start, theater: engine.theater, into: scene)
        scene.restoreSession(.init(scenario: .historical, center: edirne.selectionPoint, zoom: 1, selection: nil))
        for (name, point) in [("edirne", edirne.selectionPoint), ("bogazlar", straits)] {
            let tracked = name == "edirne" ? edirne.id : "city-0012"
            camera(scene, center: point, targetKM: 420)
            scene.update(0)
            try #require(await wait { scene.baselineSurface.baselineTileState.running == 0 })
            for frame in 0..<180 {
                let distance: CGFloat
                var center = point
                switch frame {
                case 0..<52: distance = 420 - CGFloat(frame) * 320 / 52
                case 52..<100:
                    distance = 100
                    let p = CGFloat(frame - 52) / 48
                    center = CGPoint(x: point.x + p * 3.2, y: point.y + p * 1.55)
                case 100..<118:
                    let progress = CGFloat(frame - 100) / 18
                    distance = 100 + progress * 100
                    center = CGPoint(x: point.x + (1 - progress) * 3.2, y: point.y + (1 - progress) * 1.55)
                case 118..<152: distance = 200 + 2 * sin(CGFloat(frame - 118) * .pi / 5)
                default: distance = 200 + CGFloat(frame - 152) * 220 / 27
                }
                let begin = DispatchTime.now().uptimeNanoseconds
                camera(scene, center: center, targetKM: distance)
                scene.update(Double(frame))
                let ms = Double(DispatchTime.now().uptimeNanoseconds - begin) / 1_000_000
                if frame == 52 && name == "edirne" {
                    scene.baselineSelectCityAt(edirne.selectionPoint)
                    let label = try #require(scene.baselineCityLabelPoint(edirne.id))
                    scene.baselinePrimaryClick(label)
                    #expect(scene.captureSession().selectedCityID == edirne.id)
                    scene.baselinePrimaryClick(edirne.selectionPoint)
                    #expect(scene.captureSession().selectedCityID == edirne.id)
                }
                stats.append("\(name),motion,\(frame),\(distance),\(ms),\(visibleNodes(in: scene)),\(scene.baselineCityOpacity),\(scene.baselineCityLabelPoint(tracked) != nil)")
                if (47...53).contains(frame) || (70...76).contains(frame) || (118...128).contains(frame) {
                    let image = try #require(rasterAndOverlays(scene, continuousBase: true))
                    try png(image, to: output.appendingPathComponent("\(name)-motion-\(frame).png"))
                    if (70...76).contains(frame) {
                        let tiled = try #require(rasterAndOverlays(scene))
                        try png(tiled, to: output.appendingPathComponent("\(name)-tiles-\(frame).png"))
                    }
                }
                await Task.yield()
            }
        }
        try (stats.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("motion.csv"), atomically: true, encoding: .utf8)
    }

    @Test func atlasCityInkExamples() async throws {
        guard let folder = ProcessInfo.processInfo.environment["OTTOMAN_ATLAS_INK"] else { return }
        let output = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let scene = MapScene(size: size)
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let initial = try #require(scene.military.engine)
        let state = initial.state
        install(state, theater: initial.theater, into: scene)
        let atlas = try #require(HistoricalCityAtlas.bundled)
        let rumeli = MapProjection.point(longitude: 26.5, latitude: 40)
        for width: CGFloat in [0.50, 0.58, 0.75] {
            scene.baselineCityWidth(width)
            camera(scene, center: rumeli, targetKM: 100)
            scene.update(0)
            let image = try #require(rasterAndOverlays(scene, pixelsPerPoint: 2, continuousBase: true))
            try png(image, to: output.appendingPathComponent("rumeli-100km-\(Int((width * 100).rounded()))-2x.png"))
        }
        scene.baselineCityWidth(HistoricalBoundaryLayer.cityWidth)
        for (id, name) in [("city-0010", "edirne"), ("city-0019", "atina")] {
            let city = try #require(atlas.cities.first { $0.id == id })
            camera(scene, center: city.selectionPoint, targetKM: 105)
            scene.update(0)
            let neutral = try #require(rasterAndOverlays(scene, continuousBase: true))
            try png(neutral, to: output.appendingPathComponent("\(name)-105km.png"))
            scene.baselineSelectCityAt(city.selectionPoint)
            #expect(scene.baselineCityCard?.name == city.name)
            let selected = try #require(rasterAndOverlays(scene, continuousBase: true))
            try png(selected, to: output.appendingPathComponent("\(name)-105km-secili.png"))
            scene.restoreSession(.init(scenario: .historical, center: city.selectionPoint, zoom: 1, selection: nil))
        }
        var occupied = state
        occupied.cityOwners = ["city-0010": "russia"]
        install(occupied, theater: initial.theater, into: scene)
        let edirne = try #require(atlas.cities.first { $0.id == "city-0010" })
        camera(scene, center: edirne.selectionPoint, targetKM: 105)
        scene.update(0)
        scene.baselineSelectCityAt(edirne.selectionPoint)
        #expect(scene.baselineCityCard?.owner == initial.ownerName("russia"))
        let transferred = try #require(rasterAndOverlays(scene, pixelsPerPoint: 2, continuousBase: true))
        try png(transferred, to: output.appendingPathComponent("edirne-105km-el-degistirmis-2x.png"))
    }

    @Test func atlasDetails() async throws {
        guard let path = ProcessInfo.processInfo.environment["OTTOMAN_ATLAS_DETAILS"], !path.isEmpty else { return }
        let output = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let cameraSites: [(String, Double, Double, CGFloat)] = [
            ("bogazlar", 28.0, 40.7, 95),
            ("anadolu-iran", 44.5, 38.3, 115),
            ("sina", 33.0, 29.5, 115),
        ]
        let samples: [(String, Double, Double)] = [
            ("midilli", 26.30, 39.19), ("sakiz", 26.02, 38.39), ("ege-su", 25.45, 38.90),
            ("istanbul-bati", 28.97, 41.08), ("istanbul-dogu", 29.14, 41.10), ("istanbul-su", 29.058, 41.124),
            ("canakkale-kent", 26.42, 40.14), ("gelibolu", 26.59, 40.34), ("canakkale-su", 26.38, 40.18),
            ("van", 43.38, 38.50), ("hoy", 44.95, 38.55), ("kahire", 31.24, 30.04),
            ("suveys-korfezi", 32.72, 29.62), ("sina-kara", 33.76, 29.00), ("sahipsiz", 23, 22),
        ]
        let scene = MapScene(size: size)
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        let engine = try #require(scene.military.engine)
        install(engine.state, theater: engine.theater, into: scene)
        let loaded = await wait { scene.baselineDetailFilesReady }
        try #require(loaded)
        var geometry = ["scenario,distance,layer,paths,digest"]
        var probes = ["scenario,distance,site,longitude,latitude,province,owner,red,green,blue"]
        for era in [MapScenario.historical, .modern] {
            scene.changeScenario(to: era)
            if scene.military.choosingCountry, let current = scene.military.engine {
                install(current.state, theater: current.theater, into: scene)
            }
            for (name, lon, lat, km) in cameraSites {
                let center = MapProjection.point(longitude: lon, latitude: lat)
                scene.restoreSession(.init(scenario: era, center: center, zoom: 1, selection: nil))
                camera(scene, center: center, targetKM: km)
                scene.update(0)
                let ready = await wait { scene.baselineSurface.baselineTileState.running == 0 }
                try #require(ready)
                try png(try #require(rasterAndOverlays(scene)),
                        to: output.appendingPathComponent("\(era.rawValue)-\(name)-\(Int(km))km-offscreen.png"))
            }
            let center = MapProjection.point(longitude: 35, latitude: 38)
            for km: CGFloat in [500.5, 198, 115] {
                camera(scene, center: center, targetKM: km)
                scene.update(0)
                let pose = scene.captureSession()
                let plan = scene.renderPlan(at: scene.baselineView.level)
                for (layer, paths) in [("fills", plan.fills.map(\.path)), ("borders", plan.borders.map(\.path)),
                                       ("inland", plan.inland?.tiles.map(\.path) ?? [])] {
                    geometry.append("\(era.rawValue),\(km),\(layer),\(paths.count),\(digest(paths))")
                }
                for (name, lon, lat) in samples {
                    let point = MapProjection.point(longitude: lon, latitude: lat)
                    scene.restoreSession(.init(scenario: era, center: pose.center, zoom: pose.zoom, selection: point))
                    let province = scene.military.selectedProvince
                    let owner = province.flatMap { scene.military.engine?.state.owners[$0] } ?? ""
                    let color = plan.fills.last { $0.bounds.contains(point) && $0.path.contains(point, using: .winding) }?.color
                    let channels = color?.components?.prefix(3).map { number($0) }.joined(separator: ",") ?? ",,"
                    probes.append("\(era.rawValue),\(km),\(name),\(lon),\(lat),\(province.map(String.init) ?? ""),\(owner),\(channels)")
                }
            }
        }
        try (geometry.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("geometry.csv"), atomically: true, encoding: .utf8)
        try (probes.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent("probes.csv"), atomically: true, encoding: .utf8)
    }

    private func digest(_ paths: [CGPath]) -> String {
        let hashes = paths.map { path in
            var data = Data()
            path.applyWithBlock { pointer in
                let element = pointer.pointee
                let count: Int
                switch element.type {
                case .moveToPoint, .addLineToPoint: count = 1
                case .addQuadCurveToPoint: count = 2
                case .addCurveToPoint: count = 3
                case .closeSubpath: count = 0
                @unknown default: count = 0
                }
                data.append(UInt8(element.type.rawValue))
                for index in 0..<count {
                    let point = element.points[index]
                    var x = Double(point.x).bitPattern.littleEndian
                    var y = Double(point.y).bitPattern.littleEndian
                    withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
                    withUnsafeBytes(of: &y) { data.append(contentsOf: $0) }
                }
            }
            return SHA256.hash(data: data).description
        }
        return SHA256.hash(data: Data(hashes.sorted().joined().utf8)).description.replacingOccurrences(of: "SHA256 digest: ", with: "")
    }

    @Test func graphicsBaseline() async throws {
        guard let path = ProcessInfo.processInfo.environment["OTTOMAN_GRAPHICS_BASELINE"], !path.isEmpty else { return }
        let output = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var poses = ["scene,target_km,bar_km,longitude,latitude,scale,relative_zoom,lod,window_width,window_height,selection,administrative_alpha,visible_labels,visible_markers,visible_nodes,wanted_tiles,mounted_tiles"]
        var raw = ["scene,workload,frame,cpu_update_ms,labels_shown_or_hidden"]
        var summary = ["scene,workload,samples,p50_cpu_update_ms,p95_cpu_update_ms,max_cpu_update_ms,over_16_667_ms,layout_calls,tiles_queued,tiles_mounted,resets,label_changes,peak_markers,marker_candidates"]
        var march = ["scene,owner,origin,destination,armies,first_leg_days,phase_after_samples,first_marker_visible_count,last_marker_visible_count"]
        var labelChanges = ["scene\tworkload\tframe\tshown\thidden"]

        for spec in scenes {
            let scene = MapScene(size: size)
            scene.baselineUseBundledMapData()
            scene.restoreSession(.init(scenario: spec.era, center: spec.center, zoom: 1, selection: nil))
            scene.prepareMap()
            let engine = try #require(scene.military.engine)
            let loaded = await wait { scene.baselineDetailFilesReady }
            try #require(loaded)
            let theater = engine.theater
            let initial = try fixture(spec, using: engine, marching: false).state
            install(initial, theater: theater, into: scene)

            for distance: CGFloat in [500.5, 202, 198, 115] {
                camera(scene, center: spec.center, targetKM: distance)
                scene.update(0)
                let ready = await wait {
                    let state = scene.baselineSurface.baselineTileState
                    return state.wanted > 0 && state.wanted == state.ready && state.running == 0
                }
                try #require(ready)
                let view = scene.baselineView
                let info = scene.captureSession()
                let layers = scene.baselineLayers
                let tileState = scene.baselineSurface.baselineTileState
                let fields = [spec.name, number(distance), number(view.barKM), number(info.center.x / 4),
                              number(info.center.y / 4), number(view.scale), number(info.zoom), String(view.level),
                              "1100", "680", "none", number(view.adminAlpha), String(labels(in: scene).count),
                              String(layers.markers.children.filter { !$0.isHidden }.count),
                              String(visibleNodes(in: scene)), String(tileState.wanted), String(tileState.mounted)]
                poses.append(fields.joined(separator: ","))
                let image = try #require(rasterAndOverlays(scene))
                try png(image, to: output.appendingPathComponent("\(spec.name)-\(Int(distance))km-offscreen.png"))
            }
            try hud(scene, spec: spec, output: output)

            for workload in Workload.allCases {
                let model = try fixture(spec, using: engine, marching: workload == .marching)
                install(model.state, theater: theater, into: scene)
                let clock = StrategyClock(scenario: spec.era, secondsPerDay: 4)
                scene.clock = clock
                scene.baselineResetTime()
                clock.playing = workload == .marching
                let (center, distance) = workload.pose(for: spec, frame: 0)
                camera(scene, center: center, targetKM: distance)
                scene.update(0)
                let idle = await wait { scene.baselineSurface.baselineTileState.running == 0 }
                try #require(idle)
                for frame in 1...warmup {
                    measureFrame(workload, scene: scene, spec: spec, frame: frame)
                    await pump(1 / cadence)
                }
                scene.baselineSurface.baselineCounters = .init()
                var priorLabels = labels(in: scene)
                var times: [Double] = []
                var totalChanges = 0
                let firstMarkers = scene.baselineLayers.markers.children.filter { !$0.isHidden }.count
                var peakMarkers = firstMarkers
                let seriesStart = DispatchTime.now().uptimeNanoseconds
                for index in 1...samples {
                    let start = DispatchTime.now().uptimeNanoseconds
                    measureFrame(workload, scene: scene, spec: spec, frame: index + warmup)
                    let duration = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
                    let current = labels(in: scene)
                    let shown = current.subtracting(priorLabels).sorted()
                    let hidden = priorLabels.subtracting(current).sorted()
                    let changes = shown.count + hidden.count
                    if changes > 0 {
                        labelChanges.append([spec.name, workload.rawValue, String(index),
                                             shown.joined(separator: " | "), hidden.joined(separator: " | ")].joined(separator: "\t"))
                    }
                    priorLabels = current
                    totalChanges += changes
                    times.append(duration)
                    raw.append("\(spec.name),\(workload.rawValue),\(index),\(number(duration)),\(changes)")
                    peakMarkers = max(peakMarkers, scene.baselineLayers.markers.children.filter { !$0.isHidden }.count)
                    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - seriesStart) / 1_000_000_000
                    await pump(Double(index) / cadence - elapsed)
                }
                clock.playing = false
                let counts = try #require(scene.baselineSurface.baselineCounters)
                scene.baselineSurface.baselineCounters = nil
                let candidates = scene.baselineLayers.markers.children.count
                let values = [spec.name, workload.rawValue, String(samples), number(percentile(times, 0.5)),
                              number(percentile(times, 0.95)), number(times.max() ?? 0),
                              String(times.filter { $0 > 1000 / cadence }.count), String(counts.layouts),
                              String(counts.queued), String(counts.mounted), String(counts.resets),
                              String(totalChanges), String(peakMarkers), String(candidates)]
                summary.append(values.joined(separator: ","))
                if workload == .marching {
                    let orders = model.state.armies.values.filter { $0.owner == spec.owner }.compactMap(\.movement)
                    #expect(orders.count == 2 && clock.dayProgress > 0.8)
                    march.append([spec.name, spec.owner, spec.origin, spec.destination, String(orders.count),
                                  orders.map { String($0.days) }.sorted().joined(separator: "/"), number(clock.dayProgress),
                                  String(firstMarkers), String(scene.baselineLayers.markers.children.filter { !$0.isHidden }.count)]
                        .joined(separator: ","))
                    try png(try #require(rasterAndOverlays(scene)), to: output.appendingPathComponent("\(spec.name)-marching-offscreen.png"))
                }
            }
            if spec.era == .historical, spec.longitude == 26.5,
               let edirne = HistoricalCityAtlas.citiesByID["city-0010"] {
                camera(scene, center: edirne.selectionPoint, targetKM: 115)
                scene.update(0)
                scene.baselineSelectCityAt(edirne.selectionPoint)
                #expect(scene.captureSession().selectedCityID == edirne.id)
                for scale: CGFloat in [1, 2] {
                    let image = try #require(rasterAndOverlays(scene, pixelsPerPoint: scale,
                                                             continuousBase: true, selectedCard: true))
                    try png(image, to: output.appendingPathComponent("edirne-secili-\(Int(scale))x.png"))
                }
            }
        }
        for (name, rows) in [("poses.csv", poses), ("cpu-samples.csv", raw), ("cpu-summary.csv", summary),
                             ("marching.csv", march), ("label-changes.tsv", labelChanges)] {
            try (rows.joined(separator: "\n") + "\n").write(to: output.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        print("Graphics baseline written to \(output.path)")
    }

    private func measureFrame(_ workload: Workload, scene: MapScene, spec: Scene, frame: Int) {
        if workload == .pan || workload == .zoom {
            let (center, distance) = workload.pose(for: spec, frame: frame)
            camera(scene, center: center, targetKM: distance)
        }
        scene.update(Double(frame) / cadence)
    }

    /// Ana menü kapak resmi: oyunun kendi harita çizimi (Balkanlar–Anadolu–Kafkasya, tam kabartma), yazısız;
    /// üstüne hafif sepya, kenar karartması ve gren. Çıktı: OTTOMAN_COVER yolu (JPEG).
    @Test func zzCover() async throws {
        guard let output = ProcessInfo.processInfo.environment["OTTOMAN_COVER"] else { return }
        let scene = MapScene(size: CGSize(width: 3840, height: 2160))
        scene.baselineUseBundledMapData()
        scene.restoreSession(.init(scenario: .historical, center: .zero, zoom: 1, selection: nil))
        scene.prepareMap()
        camera(scene, center: MapProjection.point(longitude: 32.5, latitude: 40.2), targetKM: 107)
        scene.update(0)
        _ = await wait { scene.baselineSurface.baselineTileState.running == 0 }
        scene.update(0.2)
        scene.baselineLayers.labels.isHidden = true
        scene.baselineLayers.administrative.isHidden = true
        scene.childNode(withName: "map.countryNames")?.isHidden = true
        let raw = try #require(rasterAndOverlays(scene, pixelsPerPoint: 1, continuousBase: true))
        var image = CIImage(cgImage: raw)
        let extent = image.extent
        image = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.82, kCIInputContrastKey: 1.04,
                                                                      kCIInputBrightnessKey: 0.035])
        let sepia = image.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 1])
        image = sepia.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: image, kCIInputTimeKey: 0.86])
        image = image.applyingFilter("CIVignetteEffect", parameters: [
            kCIInputCenterKey: CIVector(x: extent.width * 0.62, y: extent.height * 0.52),
            kCIInputRadiusKey: extent.width * 0.62, kCIInputIntensityKey: 0.35, "inputFalloff": 0.45])
        let grain = CIFilter(name: "CIRandomGenerator")!.outputImage!.cropped(to: extent)
            .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                                                          "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                                                          "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                                                          "inputAVector": CIVector(x: 0.022, y: 0, z: 0, w: 0)])
        image = grain.composited(over: image)
        let context = CIContext()
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try context.writeJPEGRepresentation(of: image.cropped(to: extent), to: URL(fileURLWithPath: output), colorSpace: colorSpace,
                                            options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.86])
    }

    private func camera(_ scene: MapScene, center: CGPoint, targetKM: CGFloat) {
        let scale = targetKM / (MapProjection.kilometersPerUnit(at: center) * MapProjection.scaleBarWidth)
        scene.baselineCamera(center: center, scale: scale)
    }

    private var overlayComparison: String? { ProcessInfo.processInfo.environment["OTTOMAN_OVERLAY_COMPARISON"] }

    private func fixture(_ spec: Scene, using engine: MilitaryEngine, marching: Bool) throws -> MilitaryEngine {
        let origin = try #require(engine.theater.provinceIDsByKey[spec.origin])
        let destination = try #require(engine.theater.provinceIDsByKey[spec.destination])
        var state = engine.state
        state.player = spec.owner
        var army = try #require(state.armies.values.first { $0.owner == spec.owner })
        army.province = origin
        state.armies[army.id] = army
        if overlayComparison != nil, spec.era == .historical, state.owners[destination] == spec.owner {
            state.supplyCenters?[spec.owner] = destination
        }
        if overlayComparison == "on", spec.era == .historical,
           let foreign = state.armies.values.filter({ $0.owner != spec.owner }).sorted(by: { $0.id < $1.id }).first {
            state.day = 1
            state.intelligence?[spec.owner]?.armies[foreign.id] = .init(id: foreign.id, owner: foreign.owner,
                province: origin, day: 0, strength: 1000, source: .scouting)
        }
        if marching {
            let detachment = army.regiments.removeLast()
            state.armies[army.id] = army
            let second = state.nextArmy
            state.nextArmy += 1
            state.armies[second] = .init(id: second, owner: spec.owner, province: origin, regiments: [detachment])
            var model = MilitaryEngine(theater: engine.theater, saved: state)
            if let owner = state.owners[destination], owner != spec.owner {
                _ = model.setWar(with: owner, declared: true)
            }
            _ = model.order(army.id, to: destination)
            _ = model.order(second, to: destination)
            try #require(model.state.armies[army.id]?.movement?.destination == destination)
            try #require(model.state.armies[second]?.movement?.destination == destination)
            return model
        }
        return MilitaryEngine(theater: engine.theater, saved: state)
    }

    private func install(_ state: MilitaryState, theater: MilitaryTheater, into scene: MapScene) {
        let controller = MilitaryController(restored: [theater.era: state], confirmedEras: [theater.era])
        scene.baselineUseMilitary(controller, era: theater.era, theater: theater)
        if overlayComparison != nil, theater.era == .historical,
           let army = state.armies.values.filter({ $0.owner == state.player }).min(by: { $0.id < $1.id }) {
            controller.restoreMapArmy(army.id)
            if overlayComparison == "on" { controller.toggleSupply() }
        }
    }

    private func wait(_ ready: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(25)
        while !ready() && Date() < end { await pump(0.01) }
        return ready()
    }

    private func pump(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(max(0.0001, seconds) * 1_000_000_000))
    }

    private func labels(in scene: MapScene) -> Set<String> {
        Set(scene.baselineLayers.labels.children.filter { !$0.isHidden }.compactMap { node in
            let label = node as? SKLabelNode ?? node.children.compactMap { $0 as? SKLabelNode }.first
            return label?.attributedText?.string ?? label?.text
        })
    }

    private func visibleNodes(in node: SKNode) -> Int {
        guard !node.isHidden, node.alpha > 0 else { return 0 }
        return 1 + node.children.reduce(0) { $0 + visibleNodes(in: $1) }
    }

    private func percentile(_ values: [Double], _ p: Double) -> Double {
        let sorted = values.sorted()
        return sorted[max(0, Int(ceil(Double(sorted.count) * p)) - 1)]
    }

    private func number(_ value: CGFloat) -> String { number(Double(value)) }
    private func number(_ value: Double) -> String {
        String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private func png(_ image: CGImage, to url: URL) throws {
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: url, options: .atomic)
    }

    private func rasterAndOverlays(_ scene: MapScene, pixelsPerPoint: CGFloat = 1, continuousBase: Bool = false, selectedCard: Bool = false) -> CGImage? {
        let size = scene.size
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width * pixelsPerPoint), height: Int(size.height * pixelsPerPoint),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: pixelsPerPoint, y: pixelsPerPoint)
        context.setFillColor(MapArtwork.ocean.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        let viewport = scene.navigation.viewport
        let scale = scene.baselineView.scale
        context.saveGState()
        context.scaleBy(x: 1 / scale, y: 1 / scale)
        context.translateBy(x: -viewport.minX, y: -viewport.minY)
        if let sea = scene.childNode(withName: "map.sea") { paint(sea, into: context, alpha: 1) }
        if continuousBase {
            guard let image = scene.baselineSurface.baselineContinuousImage(in: viewport, scale: scale, size: size) else { return nil }
            context.draw(image, in: viewport)
        } else {
            // Each tile already contains antialiased geography. Antialiasing its
            // fractional destination rectangle again blends the seams with sea.
            context.setShouldAntialias(false)
            for (bounds, image) in scene.baselineSurface.baselineTiles() { context.draw(image, in: bounds) }
            context.setShouldAntialias(true)
        }
        paint(scene.baselineCityControl, into: context, alpha: 1)
        let layers = scene.baselineLayers
        let orders = scene.childNode(withName: "//army.supply")?.parent
        let overlays: [SKNode?] = [layers.administrative, scene.baselineCityOverlay, scene.childNode(withName: "map.citySelectionEdge"),
                                   scene.childNode(withName: "map.fog"), orders, scene.childNode(withName: "map.countryNames"),
                                   layers.labels, scene.childNode(withName: "map.citySieges"), layers.markers]
        for layer in overlays.compactMap({ $0 }) where layer.parent != nil {
            paint(layer, into: context, alpha: 1)
        }
        context.restoreGState()
        if selectedCard, let card = scene.camera?.children.compactMap({ $0 as? MapInfoPanel }).first {
            context.translateBy(x: size.width / 2, y: size.height / 2)
            paint(card, into: context, alpha: 1)
        }
        return context.makeImage()
    }

    private func paint(_ node: SKNode, into context: CGContext, alpha: CGFloat) {
        guard !node.isHidden, node.alpha > 0 else { return }
        let opacity = alpha * node.alpha
        context.saveGState()
        context.translateBy(x: node.position.x, y: node.position.y)
        context.rotate(by: node.zRotation)
        context.scaleBy(x: node.xScale, y: node.yScale)
        context.setAlpha(opacity)
        if let shape = node as? SKShapeNode, let path = shape.path {
            if shape.fillColor.alphaComponent > 0 {
                context.addPath(path)
                context.setFillColor((shape.fillTexture == nil ? shape.fillColor : Parchment.light).cgColor)
                context.fillPath()
            }
            if shape.strokeColor.alphaComponent > 0 && shape.lineWidth > 0 {
                context.addPath(path)
                context.setLineWidth(shape.lineWidth)
                context.setLineCap(shape.lineCap)
                context.setLineJoin(shape.lineJoin)
                context.setStrokeColor(shape.strokeColor.cgColor)
                context.strokePath()
            }
        } else if let sprite = node as? SKSpriteNode, let image = sprite.texture?.cgImage() {
            let size = sprite.size
            context.draw(image, in: CGRect(x: -size.width * sprite.anchorPoint.x, y: -size.height * sprite.anchorPoint.y,
                                           width: size.width, height: size.height))
        } else if let label = node as? SKLabelNode {
            let font = label.fontName.flatMap { NSFont(name: $0, size: label.fontSize) }
                ?? NSFont.systemFont(ofSize: label.fontSize)
            let attributed = label.attributedText ?? NSAttributedString(string: label.text ?? "", attributes: [
                .font: font, .foregroundColor: label.fontColor ?? NSColor.white
            ])
            let line = CTLineCreateWithAttributedString(attributed)
            var ascent = CGFloat.zero
            var descent = CGFloat.zero
            let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            let x = label.horizontalAlignmentMode == .left ? 0 : label.horizontalAlignmentMode == .right ? -width : -width / 2
            let y = label.verticalAlignmentMode == .center ? -(ascent - descent) / 2 : 0
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(line, context)
        }
        for child in node.children.sorted(by: { $0.zPosition < $1.zPosition }) {
            paint(child, into: context, alpha: opacity)
        }
        context.restoreGState()
    }

    private func hud(_ scene: MapScene, spec: Scene, output: URL) throws {
        let calendar = Calendar(identifier: .gregorian)
        let date = try #require(calendar.date(from: spec.era == .historical
            ? DateComponents(year: 1877, month: 1, day: 1) : DateComponents(year: 2026, month: 11, day: 29)))
        let clock = StrategyClock(snapshot: GameSnapshot(map: scene.captureSession(), turn: 1, speed: 1, startDate: date))
        let bar = StrategyBar(changeScenario: { _ in }, saveGame: {}, exportGame: {}, showMainMenu: {},
                              selectStartingCountry: { _ in }, confirmStartingCountry: {},
                              focusCampaignLocation: { _ in }, continueAfterCampaign: {}, restartCampaign: {},
                              clock: clock, military: scene.military)
        for width: CGFloat in [456, 1076] {
            let renderer = ImageRenderer(content: bar.frame(width: width, height: 42).environment(\.colorScheme, .dark))
            try png(try #require(renderer.cgImage), to: output.appendingPathComponent("\(spec.name)-hud-\(Int(width))-offscreen.png"))
        }
        if spec.era == .historical && spec.longitude == 26.5 {
            let notice = DispatchNotice(day: 0, title: "Avusturya-Macaristan ile Rumeli ticareti",
                                        body: "Rumeli–Viyana ticaret hattında bugün tahsilat yapılamadı.")
            let letter = FirmanReveal(reduceMotionOverride: true) {
                NoticeFirman(notice: notice, date: clock.date(on: 0), acknowledge: {}, showCampaign: nil,
                             showProvince: {}, close: {})
            }
            try png(try #require(ImageRenderer(content: letter).cgImage),
                    to: output.appendingPathComponent("firman-fixture-offscreen.png"))
        }
    }
}
#endif
