import AppKit
import SpriteKit

/// Paths are prepared from the packaged atlas at load. Camera updates only change
/// stroke width, effective opacity and viewport visibility.
final class HistoricalBoundaryLayer: SKNode {
    struct Seam {
        let cities: [String]
        let path: CGPath
    }

    private struct CityStroke {
        let province: Int
        let cities: [String]
        let node: SKShapeNode
        let bounds: CGRect
    }

    static let cityWidth: CGFloat = 0.34
    static let provinceWidth: CGFloat = 0.62
    static let haloWidth: CGFloat = 1.1
    static let frontierWidth: CGFloat = 0.62

    private let shadeLayer = SKNode()
    private var shades: [(SKShapeNode, CGRect, Int)] = []
    private var halos: [(SKShapeNode, CGRect, Int)] = []
    // Şehir ayrıntısı yalnız bu vilayetlerde çizilir (nil: hepsinde). Cephe hatları her zaman görünür.
    var revealed: Set<Int>?

    private let provinceLayer = SKNode()
    private var selectionPaths: [String: CGPath] = [:]
    private var cityStrokes: [CityStroke] = []
    private var provinceStrokes: [(SKShapeNode, CGRect)] = []
    private var baseColors: [Int: NSColor] = [:]
    private var provinceOwners: [Int: String] = [:]
    private var cityOwners: [String: String] = [:]
    private var ownerColors: [String: NSColor] = [:]
    private var hasCityFrontiers = false
    private(set) var cityOpacity: CGFloat = 0

    #if DEBUG
    var sampleWidth = cityWidth
    #endif

    override init() {
        super.init()
        name = "map.historicalBoundaries"
        zPosition = 0.5
        provinceLayer.zPosition = 1
        shadeLayer.zPosition = -0.3
        addChild(shadeLayer)
        addChild(provinceLayer)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func installCities(_ seams: [Int: [Seam]]) {
        for stroke in cityStrokes { stroke.node.removeFromParent() }
        for (node, _, _) in halos { node.removeFromParent() }
        halos = []
        var outlines: [String: CGMutablePath] = [:]
        cityStrokes = seams.keys.sorted().flatMap { province -> [CityStroke] in
            // Çizginin altındaki yumuşak aydınlık, sınıra kabartma atlas görünümü verir.
            let all = CGMutablePath()
            let strokes = (seams[province] ?? []).map { seam -> CityStroke in
                for city in seam.cities {
                    let outline = outlines[city] ?? CGMutablePath()
                    outline.addPath(seam.path)
                    outlines[city] = outline
                }
                // Görünen çizgi yumuşatılır (köşeler kavis olur); uçlar sabit kaldığı için birleşmeler bozulmaz.
                let soft = Self.smoothed(seam.path)
                all.addPath(soft)
                let node = SKShapeNode(path: soft)
                node.name = "map.cityBoundary"
                node.lineCap = .round
                node.lineJoin = .round
                // Kenar yumuşatma kapalı: SpriteKit yumuşatma payını çizginin kendi biriminde (~1 birim) hesaplar;
                // harita 20-40 kat küçültülünce bu, ince çizgiyi ekranda kalın bulanık bir şerit yapar ve
                // yakınlaştırırken her karede pahalı yeniden hesaplatır.
                node.isAntialiased = false
                addChild(node)
                return CityStroke(province: province, cities: seam.cities, node: node, bounds: seam.path.boundingBoxOfPath)
            }
            let halo = SKShapeNode(path: all)
            halo.name = "map.cityHalo"
            // Beyaz çizginin açık renkli ülkelerde de seçilmesi için çok hafif koyu bir zemin.
            halo.strokeColor = NSColor(white: 0, alpha: 0.07)
            halo.lineCap = .round
            halo.lineJoin = .round
            halo.isAntialiased = false
            halo.zPosition = -0.2
            addChild(halo)
            halos.append((halo, all.boundingBoxOfPath, province))
            return strokes
        }
        selectionPaths = outlines.compactMapValues { $0.copy() }
    }

    /// Chaikin köşe kesme (iki tur): açık çizgilerin uçları yerinde kalır.
    static func smoothed(_ path: CGPath, passes: Int = 2) -> CGPath {
        var lines: [[CGPoint]] = []
        var current: [CGPoint] = []
        var closed: [Bool] = []
        path.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint:
                if current.count > 1 { lines.append(current); closed.append(false) }
                current = [e.points[0]]
            case .addLineToPoint: current.append(e.points[0])
            case .addQuadCurveToPoint: current.append(e.points[1])
            case .addCurveToPoint: current.append(e.points[2])
            case .closeSubpath:
                if current.count > 1 { lines.append(current); closed.append(true) }
                current = []
            @unknown default: break
            }
        }
        if current.count > 1 { lines.append(current); closed.append(false) }
        let result = CGMutablePath()
        for (index, var points) in lines.enumerated() {
            if closed[index], let first = points.first { points.append(first) }
            for _ in 0..<passes where points.count > 2 {
                var next = [points[0]]
                for i in 0..<(points.count - 1) {
                    let a = points[i], b = points[i + 1]
                    next.append(CGPoint(x: a.x * 0.75 + b.x * 0.25, y: a.y * 0.75 + b.y * 0.25))
                    next.append(CGPoint(x: a.x * 0.25 + b.x * 0.75, y: a.y * 0.25 + b.y * 0.75))
                }
                next.append(points[points.count - 1])
                points = next
            }
            result.addLines(between: points)
        }
        return result.copy() ?? path
    }

    func installShades(_ cities: [(path: CGPath, tone: Int, province: Int)]) {
        shadeLayer.removeAllChildren()
        let tones: [NSColor] = [
            NSColor(white: 0, alpha: 0.06), NSColor(white: 0, alpha: 0.028), .clear,
            NSColor(srgbRed: 1, green: 0.92, blue: 0.74, alpha: 0.022),
            NSColor(srgbRed: 1, green: 0.92, blue: 0.74, alpha: 0.045)
        ]
        shades = cities.compactMap { city in
            guard tones[city.tone] != .clear else { return nil }
            let node = SKShapeNode(path: city.path)
            node.fillColor = tones[city.tone]
            node.strokeColor = .clear
            shadeLayer.addChild(node)
            return (node, city.path.boundingBoxOfPath, city.province)
        }
    }

    func selectionPath(for city: String) -> CGPath? { selectionPaths[city] }

    func updateControl(provinces: [Int: String], cities: [String: String], colors: [String: NSColor]) {
        provinceOwners = provinces
        cityOwners = cities
        ownerColors = colors
        hasCityFrontiers = !cities.isEmpty
    }

    func updateProvinces(_ tiles: [MapBorderGeometry.Tile], colors: [Int: NSColor]) {
        baseColors = colors
        provinceLayer.removeAllChildren()
        provinceStrokes = tiles.map { tile in
            let node = SKShapeNode(path: tile.path)
            node.name = "map.provinceBoundary"
            node.strokeColor = MapArtwork.atlasInternalLine
            node.lineJoin = .round
            node.lineCap = .butt
            node.isAntialiased = false
            provinceLayer.addChild(node)
            return (node, tile.bounds)
        }
    }

    func layout(viewport: CGRect, scale: CGFloat, distance: CGFloat) {
        cityOpacity = MapProjection.cityBoundaryOpacity(for: distance)
        let provinceOpacity = MapProjection.detailOpacity(for: distance)
        isHidden = cityOpacity == 0 && provinceOpacity == 0 && !hasCityFrontiers
        guard !isHidden else { return }
        let buffered = viewport.insetBy(dx: -scale, dy: -scale)
        let strokeScale = MapProjection.strokeScale(scale)
        func show(_ nodes: [(SKShapeNode, CGRect)], opacity: CGFloat, width: CGFloat) {
            for (node, bounds) in nodes {
                let hidden = opacity == 0 || !buffered.intersects(bounds.insetBy(dx: -scale, dy: -scale))
                if node.isHidden != hidden { node.isHidden = hidden }
                guard !hidden else { continue }
                if node.alpha != opacity { node.alpha = opacity }
                if width > 0, node.lineWidth != width { node.lineWidth = width }
            }
        }
        func local(_ nodes: [(SKShapeNode, CGRect, Int)], width: CGFloat) {
            for (node, bounds, province) in nodes {
                let visible = revealed?.contains(province) ?? true
                show([(node, bounds)], opacity: visible ? cityOpacity : 0, width: width)
            }
        }
        local(shades, width: 0)
        local(halos, width: Self.haloWidth * strokeScale)
        provinceLayer.isHidden = provinceOpacity == 0
        if provinceLayer.alpha != provinceOpacity { provinceLayer.alpha = provinceOpacity }
        for (node, bounds) in provinceStrokes where provinceOpacity > 0 {
            let hidden = !buffered.intersects(bounds.insetBy(dx: -scale, dy: -scale))
            if node.isHidden != hidden { node.isHidden = hidden }
            if !node.isHidden, node.lineWidth != strokeScale * Self.provinceWidth {
                node.lineWidth = strokeScale * Self.provinceWidth
            }
        }

        #if DEBUG
        let width = sampleWidth * strokeScale
        #else
        let width = Self.cityWidth * strokeScale
        #endif
        for stroke in cityStrokes {
            let node = stroke.node
            guard buffered.intersects(stroke.bounds.insetBy(dx: -scale, dy: -scale)) else {
                if !node.isHidden { node.isHidden = true }
                continue
            }
            let provinceOwner = provinceOwners[stroke.province]
            let first = stroke.cities.first.flatMap { cityOwners[$0] } ?? provinceOwner
            let last = stroke.cities.last.flatMap { cityOwners[$0] } ?? provinceOwner
            let frontier = stroke.cities.count == 2 && first != last
            let hidden = !frontier && (cityOpacity == 0 || revealed?.contains(stroke.province) == false)
            if node.isHidden != hidden { node.isHidden = hidden }
            guard !node.isHidden else { continue }
            let strokeWidth = frontier ? Self.frontierWidth * strokeScale : width
            if node.lineWidth != strokeWidth { node.lineWidth = strokeWidth }
            let z: CGFloat = frontier ? 2 : 0
            if node.zPosition != z { node.zPosition = z }
            // Şehirler arası sınır: ince, yarı saydam beyaz çizgi.
            let tone = frontier ? MapArtwork.atlasFrontier : NSColor(srgbRed: 1, green: 0.985, blue: 0.95, alpha: 0.56 * cityOpacity)
            if node.strokeColor != tone { node.strokeColor = tone }
        }
    }
}
