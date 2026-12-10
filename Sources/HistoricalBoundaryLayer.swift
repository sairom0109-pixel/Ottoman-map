import AppKit
import SpriteKit

/// Paths are prepared from the packaged atlas at load. Camera updates only change
/// stroke width, effective opacity and viewport visibility.
final class HistoricalBoundaryLayer: SKNode {
    private struct CityStroke {
        let province: Int
        let cities: [String]
        let node: SKShapeNode
        let bounds: CGRect
    }

    static let cityWidth: CGFloat = 0.58
    static let provinceWidth: CGFloat = 0.68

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
        addChild(provinceLayer)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func installCities(_ paths: [Int: [MapBorderGeometry.Tile]],
                       neighbors: (Int, CGPoint, CGPoint) -> [String] = { _, _, _ in [] }) {
        for stroke in cityStrokes { stroke.node.removeFromParent() }
        var outlines: [String: CGMutablePath] = [:]
        cityStrokes = paths.keys.sorted().flatMap { province in
            (paths[province] ?? []).flatMap { tile -> [CityStroke] in
                var groups: [[String]: CGMutablePath] = [:]
                MapBorderGeometry.forEachEdge(in: tile.path) { a, b, _ in
                    let cities = neighbors(province, a, b)
                    let path = groups[cities] ?? CGMutablePath()
                    path.move(to: a)
                    path.addLine(to: b)
                    groups[cities] = path
                }
                return groups.keys.sorted { $0.lexicographicallyPrecedes($1) }.compactMap { cities in
                    guard let path = groups[cities] else { return nil }
                    for city in cities {
                        let outline = outlines[city] ?? CGMutablePath()
                        outline.addPath(path)
                        outlines[city] = outline
                    }
                    let node = SKShapeNode(path: path)
                    node.name = "map.cityBoundary"
                    node.lineCap = .butt
                    node.lineJoin = .round
                    node.isAntialiased = true
                    addChild(node)
                    return CityStroke(province: province, cities: cities, node: node, bounds: path.boundingBoxOfPath)
                }
            }
        }
        selectionPaths = outlines.compactMapValues { $0.copy() }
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
            node.isAntialiased = true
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
        provinceLayer.isHidden = provinceOpacity == 0
        if provinceLayer.alpha != provinceOpacity { provinceLayer.alpha = provinceOpacity }
        for (node, bounds) in provinceStrokes where provinceOpacity > 0 {
            let hidden = !buffered.intersects(bounds.insetBy(dx: -scale, dy: -scale))
            if node.isHidden != hidden { node.isHidden = hidden }
            if !node.isHidden, node.lineWidth != scale * Self.provinceWidth {
                node.lineWidth = scale * Self.provinceWidth
            }
        }

        #if DEBUG
        let width = sampleWidth * scale
        #else
        let width = Self.cityWidth * scale
        #endif
        var palette: [Int: NSColor] = [:]
        var controlledPalette: [String: NSColor] = [:]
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
            let hidden = !frontier && cityOpacity == 0
            if node.isHidden != hidden { node.isHidden = hidden }
            guard !node.isHidden else { continue }
            let strokeWidth = frontier ? 0.87 * scale : width
            if node.lineWidth != strokeWidth { node.lineWidth = strokeWidth }
            let z: CGFloat = frontier ? 2 : 0
            if node.zPosition != z { node.zPosition = z }
            let tone: NSColor
            if frontier {
                tone = MapArtwork.atlasFrontier
            } else if let owner = first, owner != provinceOwner, let color = ownerColors[owner] {
                tone = controlledPalette[owner] ?? MapArtwork.cityBoundary(on: color, opacity: cityOpacity)
                controlledPalette[owner] = tone
            } else {
                tone = palette[stroke.province] ?? MapArtwork.cityBoundary(
                    on: baseColors[stroke.province] ?? MapArtwork.atlasNeutralLand, opacity: cityOpacity)
                palette[stroke.province] = tone
            }
            if node.strokeColor != tone { node.strokeColor = tone }
        }
    }
}
