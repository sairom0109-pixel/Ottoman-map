import CoreGraphics
import Foundation

struct Definition: Decodable {
    let regions: [Region]
    let groups: [Group]

    struct Region: Decodable {
        let id: String
        let rings: [[[Double]]]
        let replaces: [String]?
    }

    struct Group: Decodable {
        struct Area: Decodable { let id: String }
        let area: Area
        let members: [String]
    }
}

struct Geometry: Encodable {
    let terrain: [[[[Double]]]]
    let shoreline: [[[Double]]]
    let internalLines: [[[Double]]]
    let regions: [String: [[[Double]]]]
}

struct LandSource: Decodable {
    let polygons: [[[[Double]]]]
}

func load<T: Decodable>(_ type: T.Type, _ file: String) throws -> T {
    let url = URL(fileURLWithPath: file)
    return try JSONDecoder().decode(type, from: Data(contentsOf: url))
}

func signedArea(_ ring: [[Double]]) -> Double {
    guard let origin = ring.first else { return 0 }
    return zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { sum, edge in
        let forward = (edge.0[0] - origin[0]) * (edge.1[1] - origin[1])
        let backward = (edge.1[0] - origin[0]) * (edge.0[1] - origin[1])
        return sum + forward - backward
    } / 2
}

func path(_ rings: [[[Double]]], orientAsExteriors: Bool = false) -> CGMutablePath {
    let result = CGMutablePath()
    for ring in rings where ring.count >= 3 {
        let area = zip(ring, Array(ring.dropFirst()) + [ring[0]]).reduce(0.0) { sum, edge in
            sum + edge.0[0] * edge.1[1] - edge.1[0] * edge.0[1]
        }
        let ordered = orientAsExteriors && area < 0 ? Array(ring.reversed()) : ring
        result.addLines(between: ordered.map { CGPoint(x: $0[0], y: $0[1]) })
        result.closeSubpath()
    }
    return result
}

func coordinates(_ path: CGPath) -> [[[Double]]] {
    var result: [[[Double]]] = []
    var ring: [[Double]] = []
    func finish() {
        if ring.count >= 3 { result.append(ring) }
        ring.removeAll(keepingCapacity: true)
    }
    path.applyWithBlock { element in
        let element = element.pointee
        switch element.type {
        case .moveToPoint, .addLineToPoint:
            if element.type == .moveToPoint { finish() }
            let point = element.points[0]
            let coordinate = [point.x, point.y].map { (Double($0) * 100_000).rounded() / 100_000.0 }
            if ring.last != coordinate { ring.append(coordinate) }
        case .closeSubpath:
            finish()
        default:
            break
        }
    }
    finish()
    return result
}

func rebuildLand() throws {
    let regions = try load([LandSource].self, "map_data_high.json")
    let land = CGMutablePath()
    for region in regions {
        for polygon in region.polygons {
            for (index, ring) in polygon.enumerated() where ring.count >= 3 {
                let origin = ring[0]
                let area = zip(ring, ring.dropFirst()).reduce(0.0) { sum, edge in
                    sum + (edge.0[0] - origin[0]) * (edge.1[1] - origin[1])
                        - (edge.1[0] - origin[0]) * (edge.0[1] - origin[1])
                }
                let oriented = (area > 0) == (index == 0) ? ring : Array(ring.reversed())
                land.addLines(between: oriented.map { CGPoint(x: $0[0], y: $0[1]) })
                land.closeSubpath()
            }
        }
    }
    // Union the fills to discard the political borders, leaving only physical land and water.
    let rings = coordinates(land.normalized(using: .winding))
    try JSONEncoder().encode(rings).write(to: URL(fileURLWithPath: "land_1877.json"), options: .atomic)
}

struct Vertex: Hashable, Comparable {
    let x: Double
    let y: Double

    init(_ coordinate: [Double]) {
        x = coordinate[0]
        y = coordinate[1]
    }

    static func < (left: Self, right: Self) -> Bool {
        left.x == right.x ? left.y < right.y : left.x < right.x
    }
}

func roundedBoundaries(_ regions: [String: [[[Double]]]], on land: CGPath,
                       protecting shores: Set<Vertex>) -> [String: [[[Double]]]] {
    var neighbors: [Vertex: Set<Vertex>] = [:]
    for rings in regions.values {
        for ring in rings {
            let vertices = ring.map(Vertex.init)
            for index in vertices.indices {
                let center = vertices[index]
                guard !shores.contains(center) else { continue }
                let previous = vertices[(index + vertices.count - 1) % vertices.count]
                let next = vertices[(index + 1) % vertices.count]
                neighbors[center, default: []].formUnion([previous, next])
            }
        }
    }

    var rounds: [Vertex: [[Double]]] = [:]
    for (center, connected) in neighbors where connected.count == 2 && abs(center.x) < 179.8 {
        let ends = connected.sorted()
        let left = ends[0]
        let right = ends[1]
        let ax = left.x - center.x
        let ay = left.y - center.y
        let bx = right.x - center.x
        let by = right.y - center.y
        let first = hypot(ax, ay)
        let second = hypot(bx, by)
        guard min(first, second) >= 0.10 else { continue }
        let angleCosine = (ax * bx + ay * by) / (first * second)
        guard angleCosine > -0.985, angleCosine < 0.83 else { continue }
        let cut = min(0.085, min(first, second) * 0.20)
        let p = (x: center.x + ax * cut / first, y: center.y + ay * cut / first)
        let q = (x: center.x + bx * cut / second, y: center.y + by * cut / second)
        let samples = (0...8).map { step in
            let t = Double(step) / 8
            let u = 1 - t
            let x = u * u * p.x + 2 * u * t * center.x + t * t * q.x
            let y = u * u * p.y + 2 * u * t * center.y + t * t * q.y
            return [x, y].map { ($0 * 100_000).rounded() / 100_000 }
        }
        if samples.allSatisfy({ land.contains(CGPoint(x: $0[0], y: $0[1])) }) {
            rounds[center] = samples
        }
    }

    // Shared edges get the exact same rounded points in reverse order on their other side.
    return regions.mapValues { rings in
        rings.map { ring in
            let points = ring.map(Vertex.init)
            return points.indices.flatMap { index -> [[Double]] in
                guard let curve = rounds[points[index]] else { return [ring[index]] }
                let previous = points[(index + points.count - 1) % points.count]
                let next = points[(index + 1) % points.count]
                return previous < next ? curve : Array(curve.reversed())
            }
        }
    }
}

let definition = try load(Definition.self, "historical_geography_1877.json")
if CommandLine.arguments.contains("--rebuild-land") { try rebuildLand() }
// The source land union leaves tiny negative slivers along national seams on the
// Red Sea coast. Keep actual water bodies, including the Caspian, in the mask.
let landRings = try load([[[Double]]].self, "land_1877.json").filter { ring in
    let area = signedArea(ring)
    guard area < 0, abs(area) < 0.001 else { return true }
    let perimeterSquared = pow(zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { length, edge in
        length + hypot(edge.1[0] - edge.0[0], edge.1[1] - edge.0[1])
    }, 2)
    return abs(area) > perimeterSquared * 0.002
}
let land = path(landRings)
var terrain: [[[[Double]]]] = []
for latitude in stride(from: -90, to: 90, by: 30) {
    for longitude in stride(from: -180, to: 180, by: 30) {
        let rect = CGRect(x: Double(longitude) - 0.002, y: Double(latitude) - 0.002, width: 30.004, height: 30.004)
        let tile = land.intersection(CGPath(rect: rect, transform: nil), using: .winding)
        if !tile.isEmpty { terrain.append(coordinates(tile)) }
    }
}

// Earlier regions take precedence where schematic envelopes overlap.
var covered: [(path: CGPath, bounds: CGRect)] = []
var regions: [String: [[[Double]]]] = [:]
for region in definition.regions where region.replaces == nil {
    let envelope = path(region.rings, orientAsExteriors: true)
    let bounds = envelope.boundingBoxOfPath
    var result: CGPath = envelope
    for previous in covered where bounds.intersects(previous.bounds) {
        result = result.subtracting(previous.path, using: .winding)
    }
    covered.append((envelope, bounds))
    let clipped = result.intersection(land, using: .winding)
    if !clipped.isEmpty { regions[region.id] = coordinates(clipped) }
}

// Reference areas may replace only the listed atlas regions. Other claims
// retain precedence, including their islands and enclaves.
for region in definition.regions {
    guard let replacements = region.replaces else { continue }
    let replaceable = Set(replacements)
    var claim = path(region.rings, orientAsExteriors: true).intersection(land, using: .winding)
    for key in regions.keys.sorted() where !replaceable.contains(key) {
        guard let rings = regions[key] else { continue }
        let existing = path(rings)
        if claim.boundingBoxOfPath.intersects(existing.boundingBoxOfPath) {
            claim = claim.subtracting(existing, using: .winding)
        }
    }
    guard !claim.isEmpty else { continue }
    for key in replacements {
        guard let rings = regions[key] else { continue }
        regions[key] = coordinates(path(rings).subtracting(claim, using: .winding))
    }
    regions[region.id] = coordinates(claim)
}

if let flag = CommandLine.arguments.firstIndex(of: "--city-members"),
   CommandLine.arguments.indices.contains(flag + 1) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try encoder.encode(regions).write(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1]), options: .atomic)
    exit(0)
}

var internalLines: [[[Double]]] = []
for group in definition.groups {
    // Keep only shared edges of the former provinces. Outer and coastal edges stay in the political layer.
    var ownersByEdge: [[Vertex]: Set<String>] = [:]
    for member in group.members {
        for ring in regions[member] ?? [] where ring.count > 2 {
            let vertices = ring.map(Vertex.init)
            for (a, b) in zip(vertices, vertices.dropFirst() + vertices.prefix(1)) where a != b {
                ownersByEdge[[a, b].sorted(), default: []].insert(member)
            }
        }
    }
    internalLines += ownersByEdge.filter { $0.value.count > 1 }.keys
        .sorted { $0.lexicographicallyPrecedes($1) }.map { $0.map { [$0.x, $0.y] } }
    let members = group.members.compactMap { regions.removeValue(forKey: $0) }
    let merged = path(members.flatMap { $0 }).normalized(using: .winding)
    if !merged.isEmpty { regions[group.area.id] = coordinates(merged) }
}
// Close small enclosed land gaps where schematic regional envelopes fail to meet.
// Only previously unclaimed land is patched, so enclaves and the shoreline are retained.
let coverage = path(regions.keys.sorted().flatMap { regions[$0] ?? [] }).normalized(using: .winding)
for ring in coordinates(coverage) {
    let area = signedArea(ring)
    guard area < 0, abs(area) <= 4 else { continue }
    let pocket = path([ring], orientAsExteriors: true)
        .intersection(land, using: .winding).subtracting(coverage, using: .winding)
    guard !pocket.isEmpty else { continue }
    let contactBand = pocket.copy(strokingWithWidth: 0.01, lineCap: .round, lineJoin: .round, miterLimit: 2)
    let bounds = contactBand.boundingBoxOfPath
    let candidates = regions.keys.sorted().compactMap { id -> (id: String, contact: Double)? in
        guard let rings = regions[id] else { return nil }
        let region = path(rings)
        guard region.boundingBoxOfPath.intersects(bounds) else { return nil }
        let contact = region.lineIntersection(contactBand, using: .winding)
        var point = CGPoint.zero
        var length = 0.0
        contact.applyWithBlock { pointer in
            let element = pointer.pointee
            if element.type == .addLineToPoint {
                length += hypot(point.x - element.points[0].x, point.y - element.points[0].y)
            }
            if element.type == .moveToPoint || element.type == .addLineToPoint {
                point = element.points[0]
            }
        }
        return length > 0 ? (id, length) : nil
    }
    if let owner = candidates.max(by: { $0.contact < $1.contact }), let rings = regions[owner.id] {
        regions[owner.id] = coordinates(path(rings).union(pocket, using: .winding))
    }
}
regions = roundedBoundaries(regions, on: land, protecting: Set(landRings.flatMap { $0.map(Vertex.init) }))

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
try encoder.encode(Geometry(terrain: terrain, shoreline: landRings, internalLines: internalLines, regions: regions))
    .write(to: URL(fileURLWithPath: "historical_shapes_1877.json"), options: .atomic)
print("\(terrain.count) coast-only terrain tiles and \(regions.count) political regions.")
