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

// tools/import_ohm.py çıktısı: gerçek 1877 dış sınırları, öncelik sırasıyla.
struct Borders: Decodable {
    let outlines: [Outline]
    struct Outline: Decodable {
        let id: String
        let members: [String]
        let rings: [[[Double]]]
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

// Kendini kesen halkadaki küçük ilmeği atar; sıfır genişlikli kıymıkları siler.
func untangled(_ regions: [String: [[[Double]]]]) -> [String: [[[Double]]]] {
    func crossing(_ ring: [[Double]]) -> (first: Int, second: Int, point: [Double])? {
        let count = ring.count
        let spans = (0..<count).map { index -> (index: Int, low: Double, high: Double) in
            let a = ring[index][0], b = ring[(index + 1) % count][0]
            return (index, min(a, b), max(a, b))
        }.sorted { $0.low < $1.low }
        for (offset, span) in spans.enumerated() {
            for other in spans.dropFirst(offset + 1) {
                if other.low > span.high { break }
                let i = min(span.index, other.index), j = max(span.index, other.index)
                guard j - i > 1, !(i == 0 && j == count - 1) else { continue }
                let p = ring[i], q = ring[i + 1], r = ring[j], t = ring[(j + 1) % count]
                func side(_ a: [Double], _ b: [Double], _ c: [Double]) -> Double {
                    (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
                }
                let d1 = side(p, q, r), d2 = side(p, q, t), d3 = side(r, t, p), d4 = side(r, t, q)
                guard d1 * d2 < 0, d3 * d4 < 0 else { continue }
                let share = d3 / (d3 - d4)
                let x: Double = p[0] + (q[0] - p[0]) * share
                let y: Double = p[1] + (q[1] - p[1]) * share
                let point: [Double] = [(x * 100_000).rounded() / 100_000, (y * 100_000).rounded() / 100_000]
                return (i, j, point)
            }
        }
        return nil
    }
    return regions.mapValues { rings in
        rings.compactMap { original -> [[Double]]? in
            var ring = original
            while ring.count > 3, let cut = crossing(ring) {
                let loop = [cut.point] + Array(ring[(cut.first + 1)...cut.second])
                let rest = Array(ring[...cut.first]) + [cut.point] + Array(ring[(cut.second + 1)...])
                ring = abs(signedArea(loop)) > abs(signedArea(rest)) ? loop : rest
                ring = ring.indices.filter { ring[$0] != ring[($0 + ring.count - 1) % ring.count] }.map { ring[$0] }
            }
            return ring.count >= 3 && abs(signedArea(ring)) > 1e-7 ? ring : nil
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

func grown(_ shape: CGPath, by distance: Double) -> CGPath {
    shape.union(shape.copy(strokingWithWidth: distance * 2, lineCap: .round, lineJoin: .round, miterLimit: 2),
                using: .winding)
}

func contactLength(_ region: CGPath, _ band: CGPath) -> Double {
    var point = CGPoint.zero
    var length = 0.0
    region.lineIntersection(band, using: .winding).applyWithBlock { pointer in
        let element = pointer.pointee
        if element.type == .addLineToPoint {
            length += hypot(point.x - element.points[0].x, point.y - element.points[0].y)
        }
        if element.type == .moveToPoint || element.type == .addLineToPoint {
            point = element.points[0]
        }
    }
    return length
}

func pathArea(_ shape: CGPath) -> Double { abs(coordinates(shape).reduce(0) { $0 + signedArea($1) }) }

let borders = try load(Borders.self, "borders_1877.json")
let envelopes = Dictionary(uniqueKeysWithValues: definition.regions.map {
    ($0.id, path($0.rings, orientAsExteriors: true))
})
let surveyed = Set(borders.outlines.flatMap(\.members))
var covered: [(path: CGPath, bounds: CGRect)] = []
var regions: [String: [[[Double]]]] = [:]

func unclaimed(_ shape: CGPath) -> CGPath {
    var result = shape
    for previous in covered where result.boundingBoxOfPath.intersects(previous.bounds) {
        result = result.subtracting(previous.path, using: .winding)
    }
    return result
}

func claim(_ id: String, _ shape: CGPath) {
    guard !shape.isEmpty else { return }
    covered.append((shape, shape.boundingBoxOfPath))
    regions[id] = coordinates(shape)
}

for outline in borders.outlines {
    // OHM'de Tunus kaydı yok ve Osmanlı kaydı Tunus'u içeriyor: Osmanlı'dan önce,
    // Ras Ajdir–Gadames hattının (yaklaşık) batısında kalan kısmı Tunus'a ayır.
    if outline.id == "osmanli", let envelope = envelopes["tunus"] {
        let west = path([[[6, 30.2], [9.5, 30.2], [10.1, 31.45], [10.3, 31.7], [10.65, 32.05],
                          [11.25, 32.45], [11.56, 33.17], [11.65, 38], [6, 38]]])
        let inside = grown(envelope, by: 1).intersection(path(outline.rings), using: .winding)
            .union(envelope, using: .winding).intersection(west, using: .winding)
        claim("tunus", unclaimed(inside.intersection(land, using: .winding)))
    }
    // 1877'de Kaşgar'da Yakub Beg yönetimi vardı; OHM'deki Çing kaydı Tarım havzasını da kapsıyor.
    if outline.id == "cing", let envelope = envelopes["yettishar"] {
        // Batıda Kaşgar tarafı Rus sınırına kadar uzatılır.
        let west = CGPath(rect: CGRect(x: 72, y: 36.5, width: 5, height: 5.5), transform: nil)
        let kashgar = grown(envelope, by: 1.8).intersection(west, using: .winding)
            .intersection(path(outline.rings), using: .winding)
        claim("yettishar", unclaimed(envelope.union(kashgar, using: .winding).intersection(land, using: .winding)))
    }
    var surveyedShape: CGPath = path(outline.rings)
    // OHM'deki Hidivlik kaydı yalnız asıl Mısır'dır; Sudan ve Kızıldeniz kıyısı şematik zarftan gelir.
    if outline.id == "misir", let envelope = envelopes["misir"] {
        let south = CGPath(rect: CGRect(x: 20, y: -5, width: 35, height: 29.5), transform: nil)
        surveyedShape = surveyedShape.union(envelope.intersection(south, using: .winding), using: .winding)
    }
    var remaining = unclaimed(surveyedShape.intersection(land, using: .winding))
    // Üst üste binen zarflarda dosyada önce gelen bölüm kazanır (ör. İrlanda, Britanya'dan önce).
    let members = definition.regions.map(\.id).filter(outline.members.contains)
    guard outline.members.count > 1 else {
        claim(outline.members[0], remaining)
        continue
    }
    // İç bölümler şematik: önce kendi zarflarını, sonra büyüyerek artan toprağı alırlar.
    var parts: [String: CGPath] = [:]
    for distance in [0, 0.25, 0.6, 1.2, 2.5, 5, 10, 25] {
        for member in members {
            guard let envelope = envelopes[member], !remaining.isEmpty else { continue }
            let reach = distance == 0 ? envelope : grown(envelope, by: distance)
            let gain = remaining.intersection(reach, using: .winding)
            guard !gain.isEmpty else { continue }
            parts[member] = parts[member].map { $0.union(gain, using: .winding) } ?? gain
            remaining = remaining.subtracting(gain, using: .winding)
        }
    }
    for member in members { if let part = parts[member] { claim(member, part) } }
}

// OHM kaydı olmayan bölgeler şematik zarflarını korur; önce gelen kazanır.
for region in definition.regions where region.replaces == nil && !surveyed.contains(region.id) && regions[region.id] == nil {
    claim(region.id, unclaimed(path(region.rings, orientAsExteriors: true)).intersection(land, using: .winding))
}

// Reference areas may replace only the listed atlas regions. Other claims
// retain precedence, including their islands and enclaves.
for region in definition.regions where !surveyed.contains(region.id) && regions[region.id] == nil {
    guard let replacements = region.replaces else { continue }
    let replaceable = Set(replacements).subtracting(surveyed)
    var claimed = path(region.rings, orientAsExteriors: true).intersection(land, using: .winding)
    for key in regions.keys.sorted() where !replaceable.contains(key) {
        guard let rings = regions[key] else { continue }
        let existing = path(rings)
        if claimed.boundingBoxOfPath.intersects(existing.boundingBoxOfPath) {
            claimed = claimed.subtracting(existing, using: .winding)
        }
    }
    guard !claimed.isEmpty else { continue }
    for key in replaceable {
        guard let rings = regions[key] else { continue }
        regions[key] = coordinates(path(rings).subtracting(claimed, using: .winding))
    }
    regions[region.id] = coordinates(claimed)
}

// OHM kıyısı kara maskesiyle birebir örtüşmez. Kapsam içinde kalan ince şeritleri
// en uzun temas ettiği komşuya, sahipsiz adaları zarfı onu içeren bölgeye ver.
// Avrupa–Orta Doğu dışında eşik küçük: oyunda olmayan küçük ülkeler komşuya katılmasın.
let scopes: [(rect: CGRect, limit: Double)] = [
    (CGRect(x: -25, y: 12, width: 100, height: 68), 1.5),
    (CGRect(x: 75, y: 0, width: 75, height: 55), 0.4),
    (CGRect(x: -179, y: -57, width: 149, height: 141), 0.4)
]
var shapes = regions.mapValues { path($0) as CGPath }
var patches: [String: [CGPath]] = [:]
let allClaims = path(regions.keys.sorted().flatMap { regions[$0] ?? [] }).normalized(using: .winding)
for (rect, limit) in scopes {
    let leftovers = land.intersection(CGPath(rect: rect, transform: nil), using: .winding)
        .subtracting(allClaims, using: .winding)
    for piece in leftovers.componentsSeparated(using: .winding) where pathArea(piece) < limit {
        let band = piece.copy(strokingWithWidth: 0.02, lineCap: .round, lineJoin: .round, miterLimit: 2)
        let bounds = band.boundingBoxOfPath
        var best: (id: String, contact: Double)?
        for id in shapes.keys.sorted() where shapes[id]!.boundingBoxOfPath.intersects(bounds) {
            let contact = contactLength(shapes[id]!, band)
            if contact > (best?.contact ?? 0) { best = (id, contact) }
        }
        let island = best == nil ? definition.regions.first { region in
            let center = CGPoint(x: piece.boundingBoxOfPath.midX, y: piece.boundingBoxOfPath.midY)
            return envelopes[region.id]!.contains(center, using: .winding)
        }?.id : nil
        if let owner = best?.id ?? island { patches[owner, default: []].append(piece) }
    }
}
for (id, pieces) in patches {
    let addition = CGMutablePath()
    pieces.forEach { addition.addPath($0) }
    let base = shapes[id] ?? CGMutablePath()
    shapes[id] = base.union(addition, using: .winding)
    regions[id] = coordinates(shapes[id]!)
}

regions = untangled(regions)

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
// Gerçek (OHM) sınır noktaları yuvarlatılmaz; yalnız şematik köşeler yumuşatılır.
regions = roundedBoundaries(regions, on: land, protecting: Set((landRings + borders.outlines.flatMap(\.rings))
    .flatMap { $0.map(Vertex.init) }))
regions = untangled(regions)

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
try encoder.encode(Geometry(terrain: terrain, shoreline: landRings, internalLines: internalLines, regions: regions))
    .write(to: URL(fileURLWithPath: "historical_shapes_1877.json"), options: .atomic)
print("\(terrain.count) coast-only terrain tiles and \(regions.count) political regions.")
