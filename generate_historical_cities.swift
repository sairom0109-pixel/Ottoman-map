import CoreGraphics
import Foundation

typealias Rings = [[[Double]]]

struct Center: Codable {
    let id: String
    let name: String
    let member: String
    let province: String
    let coordinate: [Double]
    let zoom: Double
    let source: String
}
struct Catalog: Codable {
    let sources: [String: String]
    let seeds: [Center]
}
struct Atlas: Decodable {
    struct Area: Decodable { let id: String; let power: String; let capital: String }
    struct Group: Decodable { let area: Area; let members: [String] }
    let regions: [Area]
    let groups: [Group]
}
struct Shapes: Decodable { let regions: [String: Rings] }
struct Scenario: Decodable { struct Power: Decodable { let id: String }; let powers: [Power] }
struct City: Codable {
    let id: String
    let name: String
    let province: String
    let center: [Double]
    let selection: [Double]
    let zoom: Double
    let source: String
    let member: String?
    let method: String
    let rings: Rings
}
struct CityAtlas: Codable {
    let sources: [String: String]
    let cities: [City]
    let internalLinesByProvince: [String: Rings]
}

func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
    try JSONDecoder().decode(type, from: Data(contentsOf: URL(fileURLWithPath: name)))
}

func point(_ c: [Double]) -> CGPoint { CGPoint(x: c[0], y: c[1]) }
func pair(_ p: CGPoint) -> [Double] { [p.x, p.y] }

func path(_ rings: Rings, closed: Bool = true) -> CGPath {
    let path = CGMutablePath()
    for ring in rings where ring.count >= 2 {
        path.addLines(between: ring.map(point))
        if closed { path.closeSubpath() }
    }
    return path
}

func lines(_ path: CGPath) -> Rings {
    var result: Rings = []
    var current: [[Double]] = []
    func finish() {
        if current.count > 1 { result.append(current) }
        current.removeAll(keepingCapacity: true)
    }
    path.applyWithBlock { pointer in
        let element = pointer.pointee
        switch element.type {
        case .moveToPoint:
            finish()
            current.append(pair(element.points[0]))
        case .addLineToPoint:
            let next = pair(element.points[0])
            if current.last != next { current.append(next) }
        case .closeSubpath:
            if current.first == current.last { current.removeLast() }
            finish()
        default: preconditionFailure("Expected polygon edges")
        }
    }
    finish()
    return result
}

func area(_ rings: Rings, squareKilometers: Bool = false) -> Double {
    var sum = 0.0
    for ring in rings where ring.count >= 3 {
        let origin = ring[0]
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            if squareKilometers {
                // Exact spherical integral along a straight lon/lat edge.
                let phi = a[1] * .pi / 180, psi = b[1] * .pi / 180
                let mid = (phi + psi) / 2, half = (psi - phi) / 2
                let meanSin = sin(mid) * (abs(half) < 1e-12 ? 1 : sin(half) / half)
                let baseline = sin(origin[1] * .pi / 180)
                sum -= (b[0] - a[0]) * .pi / 180 * (meanSin - baseline) * 6371.0088 * 6371.0088
            } else {
                let forward = (a[0] - origin[0]) * (b[1] - origin[1])
                let backward = (b[0] - origin[0]) * (a[1] - origin[1])
                sum += (forward - backward) / 2
            }
        }
    }
    return abs(sum)
}

struct Edge {
    let a: CGPoint
    let b: CGPoint
    func distance(to p: CGPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let squared = dx * dx + dy * dy
        guard squared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / squared))
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }
}
func edges(_ ring: [[Double]]) -> [Edge] {
    ring.indices.map { Edge(a: point(ring[$0]), b: point(ring[($0 + 1) % ring.count])) }
}

func interior(near p: CGPoint, in mask: CGPath, maximumRadius: Double?) -> CGPoint? {
    if mask.contains(p, using: .winding) { return p }
    let radii = [0.002, 0.006, 0.015, 0.03, 0.07, 0.14, 0.25, 0.45, 0.8, 1.5, 3, 6]
    for radius in radii where radius <= (maximumRadius ?? .infinity) {
        for i in 0..<48 {
            let angle = Double(i) * .pi / 24
            let q = CGPoint(x: p.x + cos(angle) * radius, y: p.y + sin(angle) * radius)
            if mask.contains(q, using: .winding) { return q }
        }
    }
    guard maximumRadius == nil else { return nil }
    // For a distant or exceptionally thin atlas component, sample just inside an actual ring edge.
    let all = lines(mask).flatMap(edges).sorted { $0.distance(to: p) < $1.distance(to: p) }
    for edge in all {
        let dx = edge.b.x - edge.a.x, dy = edge.b.y - edge.a.y
        let length = hypot(dx, dy)
        guard length > 0 else { continue }
        let mid = CGPoint(x: (edge.a.x + edge.b.x) / 2, y: (edge.a.y + edge.b.y) / 2)
        for offset in [0.00001, -0.00001, 0.000001, -0.000001] {
            let q = CGPoint(x: mid.x - dy / length * offset, y: mid.y + dx / length * offset)
            if mask.contains(q, using: .winding) { return q }
        }
    }
    return nil
}

func cell(near a: CGPoint, against neighbors: [CGPoint], longitudeWeight: Double) -> CGPath {
    var polygon = [CGPoint(x: -180.01, y: -90.01), CGPoint(x: 180.01, y: -90.01),
                   CGPoint(x: 180.01, y: 90.01), CGPoint(x: -180.01, y: 90.01)]
    for b in neighbors where b != a {
        let mx = (a.x + b.x) / 2, my = (a.y + b.y) / 2
        let nx = (b.x - a.x) * longitudeWeight, ny = b.y - a.y
        func side(_ p: CGPoint) -> Double { (p.x - mx) * nx + (p.y - my) * ny }
        var clipped: [CGPoint] = []
        for i in polygon.indices {
            let p = polygon[i], q = polygon[(i + 1) % polygon.count]
            let x = side(p), y = side(q)
            if x <= 0 { clipped.append(p) }
            if (x <= 0) != (y <= 0) {
                let t = x / (x - y)
                clipped.append(CGPoint(x: p.x + t * (q.x - p.x), y: p.y + t * (q.y - p.y)))
            }
        }
        polygon = clipped
    }
    return path([polygon.map(pair)])
}

func accessibleSelection(_ anchor: CGPoint, in shape: CGPath, rings: Rings) -> CGPoint {
    let boundary = rings.flatMap(edges)
    let degreesPerPoint = 115 / (116 * 111.32 * max(0.001, cos(anchor.y * .pi / 180)))
    func clearance(_ p: CGPoint) -> Double { boundary.map { $0.distance(to: p) }.min() ?? 0 }
    var best = anchor
    var margin = clearance(anchor)
    guard margin < 8 * degreesPerPoint else { return best }
    for offset in [4.0, 8, 12] {
        for tap in 0..<16 {
            let angle = Double(tap) * .pi / 8
            let p = CGPoint(x: anchor.x + offset * cos(angle) * degreesPerPoint,
                            y: anchor.y + offset * sin(angle) * degreesPerPoint)
            guard shape.contains(p, using: .winding) else { continue }
            let distance = clearance(p)
            if distance > margin { best = p; margin = distance }
        }
        if margin >= 8 * degreesPerPoint { break }
    }
    return best
}

func partition(_ mask: CGPath, seeds: [Center], member: String?) -> [City] {
    guard !mask.isEmpty, !seeds.isEmpty else { return [] }
    var anchors: [(Center, CGPoint)] = []
    for seed in seeds {
        if let p = interior(near: point(seed.coordinate), in: mask, maximumRadius: 0.45),
           !anchors.contains(where: { hypot($0.1.x - p.x, $0.1.y - p.y) < 0.00001 }) {
            anchors.append((seed, p))
        }
    }
    if anchors.isEmpty, let first = seeds.first, let p = interior(near: point(first.coordinate), in: mask, maximumRadius: nil) {
        anchors.append((first, p))
    }
    let wrapped = mask.boundingBoxOfPath.width > 180
    func copies(_ p: CGPoint) -> [CGPoint] {
        wrapped ? [-360.0, 0, 360].map { CGPoint(x: p.x + $0, y: p.y) } : [p]
    }
    let rivals = anchors.flatMap { copies($0.1) }
    let latitude = anchors.reduce(0.0) { $0 + $1.1.y } / Double(max(1, anchors.count))
    let weight = pow(cos(latitude * .pi / 180), 2)
    var remaining = mask
    var output: [City] = []
    for (index, item) in anchors.enumerated() {
        let (seed, anchor) = item
        let shape: CGPath
        if index == anchors.count - 1 {
            shape = remaining
        } else {
            let cells = copies(anchor).flatMap { lines(cell(near: $0, against: rivals, longitudeWeight: weight)) }
            shape = remaining.intersection(path(cells), using: .winding)
        }
        let rings = lines(shape).filter { $0.count >= 3 && area([$0]) > 1e-12 }
        guard let selection = interior(near: anchor, in: shape, maximumRadius: nil) else { continue }
        output.append(City(id: seed.id, name: seed.name, province: seed.province, center: seed.coordinate,
                           selection: pair(accessibleSelection(selection, in: shape, rings: rings)), zoom: seed.zoom, source: seed.source, member: member,
                           method: anchors.count == 1 ? (member == nil ? "wholeProvince" : "atlasMember") :
                              (member == nil ? "cityVoronoi" : "atlasMemberVoronoi"), rings: rings))
        if index < anchors.count - 1 { remaining = remaining.subtracting(shape, using: .winding) }
    }
    return output
}

// Split a candidate seam wherever it meets a coastline, hole or province edge.
func inlandSegments(_ seam: Edge, in parent: CGPath, boundaries: [Edge]) -> [Edge] {
    let dx = seam.b.x - seam.a.x, dy = seam.b.y - seam.a.y
    let box = CGRect(x: min(seam.a.x, seam.b.x), y: min(seam.a.y, seam.b.y),
                     width: abs(dx), height: abs(dy)).insetBy(dx: -1e-8, dy: -1e-8)
    var parameters = [0.0, 1.0]
    for edge in boundaries {
        if max(edge.a.x, edge.b.x) < box.minX || min(edge.a.x, edge.b.x) > box.maxX ||
           max(edge.a.y, edge.b.y) < box.minY || min(edge.a.y, edge.b.y) > box.maxY { continue }
        let ex = edge.b.x - edge.a.x, ey = edge.b.y - edge.a.y
        let determinant = dx * ey - dy * ex
        guard abs(determinant) > 1e-15 else { continue }
        let offsetX = edge.a.x - seam.a.x, offsetY = edge.a.y - seam.a.y
        let t = (offsetX * ey - offsetY * ex) / determinant
        let u = (offsetX * dy - offsetY * dx) / determinant
        if t > 0, t < 1, u >= -1e-9, u <= 1 + 1e-9 { parameters.append(t) }
    }
    func at(_ t: Double) -> CGPoint { CGPoint(x: seam.a.x + t * dx, y: seam.a.y + t * dy) }
    let sorted = parameters.sorted()
    return zip(sorted, sorted.dropFirst()).compactMap { start, end in
        guard (end - start) * hypot(dx, dy) > 0.000001,
              parent.contains(at((start + end) / 2), using: .winding) else { return nil }
        return Edge(a: at(start), b: at(end))
    }
}

// Keep the same overlap priority as MapScene.country(at:), which searches the
// displayed atlas in reverse. Only repair area above numerical edge noise.
func selectableParents(_ atlas: Atlas, _ shapes: Shapes) -> [String: Rings] {
    let grouped = Set(atlas.groups.flatMap(\.members))
    let lookupOrder = (atlas.groups.map(\.area) + atlas.regions.filter { !grouped.contains($0.id) }).reversed()
    var higher: [(String, CGPath)] = []
    var output = shapes.regions
    for item in lookupOrder {
        guard let rings = output[item.id] else { continue }
        var current = path(rings)
        for (owner, prior) in higher where current.boundingBoxOfPath.intersects(prior.boundingBoxOfPath) {
            let overlap = area(lines(current.intersection(prior, using: .winding)))
            if overlap > 0.00001 {
                print("Inherited atlas overlap \(item.id)/\(owner): \(overlap) deg²; priority \(owner)")
                current = current.subtracting(prior, using: .winding)
                output[item.id] = lines(current).filter { $0.count >= 3 && area([$0]) > 1e-12 }
            }
        }
        higher.append((item.id, current))
    }
    return output
}

func create(_ atlas: Atlas, _ shapes: Shapes, _ catalog: Catalog, _ members: [String: Rings]) -> CityAtlas {
    let groups = Dictionary(uniqueKeysWithValues: atlas.groups.map { ($0.area.id, $0.members) })
    let seedsByProvince = Dictionary(grouping: catalog.seeds, by: \.province)
    let parents = selectableParents(atlas, shapes)
    var cities: [City] = []
    for province in parents.keys.sorted() {
        let parent = path(parents[province] ?? [])
        let seeds = seedsByProvince[province] ?? []
        var parts: [City] = []
        if let memberIDs = groups[province] {
            var remaining = parent
            for member in memberIDs {
                let mask = remaining.intersection(path(members[member] ?? []), using: .winding)
                let result = partition(mask, seeds: seeds.filter { $0.member == member }, member: member)
                if !result.isEmpty {
                    parts += result
                    remaining = remaining.subtracting(mask, using: .winding)
                }
            }
            // Atlas rounding and repaired gaps produce narrow leftovers. Attach them by
            // the same distance rule, keeping the authoritative published parent outline.
            if !remaining.isEmpty && !parts.isEmpty {
                let consistent = parts.compactMap { city in seeds.first { $0.id == city.id } }
                let rivals = consistent.map { point($0.coordinate) }
                var residual = remaining
                for (i, city) in parts.enumerated() {
                    let portion = i == parts.count - 1 ? residual :
                        residual.intersection(cell(near: point(city.center), against: rivals, longitudeWeight: 0.6), using: .winding)
                    if !portion.isEmpty {
                        let combined = path(city.rings).union(portion, using: .winding)
                        let merged = lines(combined).filter { $0.count >= 3 && area([$0]) > 1e-12 }
                        parts[i] = City(id: city.id, name: city.name, province: city.province, center: city.center,
                            selection: city.selection, zoom: city.zoom, source: city.source, member: city.member,
                            method: city.method, rings: merged)
                        residual = residual.subtracting(portion, using: .winding)
                    }
                }
            }
        }
        if parts.isEmpty { parts = partition(parent, seeds: seeds, member: nil) }
        cities += parts
    }
    let borders = boundaryInventory(cities, parents: parents, atlas: atlas, previous: [:]).lines
    return CityAtlas(sources: catalog.sources, cities: cities, internalLinesByProvince: borders)
}

// This tolerance is in source degrees (~2 cm at the equator). It covers
// floating-point repairs, not distinct pieces of shoreline.
private let seamTolerance = 0.0000002

private struct EdgeIndex {
    struct Cell: Hashable { let x: Int; let y: Int }
    let edges: [Edge]
    private var buckets: [Cell: [Int]] = [:]

    init(_ edges: [Edge]) {
        self.edges = edges
        for (id, edge) in edges.enumerated() {
            for cell in Self.cells(edge) { buckets[cell, default: []].append(id) }
        }
    }

    func candidates(_ edge: Edge) -> [Int] {
        Set(Self.cells(edge).flatMap { buckets[$0] ?? [] }).sorted()
    }

    private static func cells(_ edge: Edge) -> [Cell] {
        let loX = Int(floor(min(edge.a.x, edge.b.x) - seamTolerance))
        let hiX = Int(floor(max(edge.a.x, edge.b.x) + seamTolerance))
        let loY = Int(floor(min(edge.a.y, edge.b.y) - seamTolerance))
        let hiY = Int(floor(max(edge.a.y, edge.b.y) + seamTolerance))
        return (loX...hiX).flatMap { x in (loY...hiY).map { Cell(x: x, y: $0) } }
    }
}

private struct SeamAxis {
    let start: CGPoint
    let length: Double
    let x: Double
    let y: Double

    init?(_ edge: Edge) {
        start = edge.a
        let dx = edge.b.x - edge.a.x, dy = edge.b.y - edge.a.y
        length = hypot(dx, dy)
        guard length > seamTolerance else { return nil }
        x = dx / length
        y = dy / length
    }

    func overlap(_ edge: Edge, alignment: Double = seamTolerance) -> ClosedRange<Double>? {
        let ax = edge.a.x - start.x, ay = edge.a.y - start.y
        let bx = edge.b.x - start.x, by = edge.b.y - start.y
        guard abs(ax * y - ay * x) <= alignment, abs(bx * y - by * x) <= alignment else { return nil }
        let a = ax * x + ay * y, b = bx * x + by * y
        let lo = max(0, min(a, b)), hi = min(length, max(a, b))
        return hi - lo > seamTolerance ? lo...hi : nil
    }

    func point(_ position: Double, offset: Double = 0) -> CGPoint {
        CGPoint(x: start.x + x * position - y * offset, y: start.y + y * position + x * offset)
    }
}

private func unionSpans(_ intervals: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
    var result: [ClosedRange<Double>] = []
    for interval in intervals.sorted(by: { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }) {
        if let last = result.last, interval.lowerBound <= last.upperBound + seamTolerance {
            result[result.count - 1] = last.lowerBound...max(last.upperBound, interval.upperBound)
        } else {
            result.append(interval)
        }
    }
    return result
}

private func uncovered(_ span: ClosedRange<Double>, by intervals: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
    var cursor = span.lowerBound
    var gaps: [ClosedRange<Double>] = []
    for interval in unionSpans(intervals) {
        let lo = max(span.lowerBound, interval.lowerBound), hi = min(span.upperBound, interval.upperBound)
        guard hi > lo else { continue }
        if lo - cursor > seamTolerance { gaps.append(cursor...lo) }
        cursor = max(cursor, hi)
    }
    if span.upperBound - cursor > seamTolerance { gaps.append(cursor...span.upperBound) }
    return gaps
}

func boundaryInventory(_ cities: [City], parents: [String: Rings], atlas: Atlas,
                       previous: [String: Rings]) -> (lines: [String: Rings], audit: [String], missing: [String]) {
    let provinces = Dictionary(grouping: cities, by: \.province)
    let powers = Dictionary(uniqueKeysWithValues: (atlas.regions + atlas.groups.map(\.area)).map { ($0.id, $0.power) })
    var borderProvinces: [String] = []
    let parentIndex = EdgeIndex(parents.keys.sorted().flatMap { province in
        let list = (parents[province] ?? []).flatMap(edges)
        borderProvinces += Array(repeating: province, count: list.count)
        return list
    })
    let parentMasks = parents.keys.sorted().map { id in
        let mask = path(parents[id] ?? [])
        return (id, mask, mask.boundingBoxOfPath)
    }
    let worldPaths = cities.sorted { $0.id < $1.id }.map { city in
        let outline = path(city.rings.map { ring in ring.map { [$0[0] * 4, $0[1] * 4] } })
        return (city.id, outline, outline.boundingBoxOfPath.insetBy(dx: -0.000001, dy: -0.000001))
    }
    func worldHit(_ p: CGPoint) -> String? {
        let center = CGPoint(x: p.x * 4, y: p.y * 4)
        let probes = [center, CGPoint(x: center.x - 0.000001, y: center.y),
                      CGPoint(x: center.x + 0.000001, y: center.y),
                      CGPoint(x: center.x, y: center.y - 0.000001),
                      CGPoint(x: center.x, y: center.y + 0.000001)]
        let candidates = worldPaths.filter { $0.2.contains(center) }
        let hits = candidates.filter { $0.1.contains(center, using: .winding) }
        if hits.count > 1 { return hits.first?.0 }
        let adjacent = candidates.filter { candidate in probes.contains { candidate.1.contains($0, using: .winding) } }
        return adjacent.count > 1 ? adjacent.first?.0 : hits.first?.0
    }
    var result: [String: Rings] = [:]
    var audit = ["city,province,owner,source_edges,city_degrees,province_degrees,country_degrees,shore_or_hole_degrees,unpaired_degrees,side_check_province_degrees,side_check_country_degrees,side_check_shore_or_hole_degrees"]
    var missing = ["province,city_a,city_b,lon,lat,uncovered_degrees"]
    for province in provinces.keys.sorted() {
        let parts = (provinces[province] ?? []).sorted { $0.id < $1.id }
        let shapes = parts.map { path($0.rings) }
        let groupedEdges = parts.map { $0.rings.flatMap(edges) }
        let index = EdgeIndex(groupedEdges.flatMap { $0 })
        let labels = groupedEdges.enumerated().flatMap { Array(repeating: $0.offset, count: $0.element.count) }
        let parentRings = parents[province] ?? []
        let landMask = path(parentRings)
        let landEdges = parentRings.flatMap(edges)
        let cityBounds = shapes.map(\.boundingBoxOfPath)
        func orderedCities(_ axis: SeamAxis, at middle: Double, offsets: [Double]) -> [Int]? {
            for offset in offsets {
                let l = axis.point(middle, offset: offset), r = axis.point(middle, offset: -offset)
                if let a = shapes.indices.first(where: { cityBounds[$0].contains(l) && shapes[$0].contains(l) }),
                   let b = shapes.indices.first(where: { cityBounds[$0].contains(r) && shapes[$0].contains(r) }), a != b {
                    return [a, b].sorted()
                }
            }
            return nil
        }
        let legacy = (previous[province] ?? []).flatMap { line in
            zip(line, line.dropFirst()).map { Edge(a: point($0), b: point($1)) }
        }
        let old = EdgeIndex(legacy)
        var stats = parts.map { _ in Array(repeating: 0.0, count: 8) }
        var emitted: [Edge] = []
        func emit(_ axis: SeamAxis, interval: ClosedRange<Double>) {
            for fragment in uncovered(interval, by: emitted.compactMap { axis.overlap($0, alignment: 0.000002) }) {
                let segment = Edge(a: axis.point(fragment.lowerBound), b: axis.point(fragment.upperBound))
                for inland in inlandSegments(segment, in: landMask, boundaries: landEdges) {
                    emitted.append(inland)
                }
            }
        }
        for (i, edge) in index.edges.enumerated() {
            guard let axis = SeamAxis(edge) else { continue }
            let city = labels[i]
            var shared: [ClosedRange<Double>] = []
            for j in index.candidates(edge) where labels[j] != city {
                guard let span = axis.overlap(index.edges[j]) else { continue }
                let neighbor = labels[j]
                let middle = (span.lowerBound + span.upperBound) / 2
                // Check both sides using progressively tighter probes. Long,
                // fixed offsets can jump a tiny third city or a nearby shore.
                let opposite = [0.000025, 0.000002, 0.0000004].contains { offset in
                    let l = axis.point(middle, offset: offset), r = axis.point(middle, offset: -offset)
                    return (shapes[city].contains(l) && shapes[neighbor].contains(r))
                        || (shapes[city].contains(r) && shapes[neighbor].contains(l))
                }
                guard opposite else { continue }
                shared.append(span)
                guard i < j else { continue }
                emit(axis, interval: span)
            }
            stats[city][0] += unionSpans(shared).reduce(0) { $0 + $1.upperBound - $1.lowerBound }
            var categorized = shared
            var priorities = Array(repeating: [ClosedRange<Double>](), count: 3)
            for j in parentIndex.candidates(edge) {
                guard let span = axis.overlap(parentIndex.edges[j]) else { continue }
                let other = borderProvinces[j]
                let rank = other == province ? 2 : powers[other] == powers[province] ? 1 : 0
                priorities[rank].append(span)
            }
            for rank in priorities.indices {
                for interval in unionSpans(priorities[rank]) {
                    for rest in uncovered(interval, by: categorized) {
                        stats[city][rank == 0 ? 2 : rank == 1 ? 1 : 3] += rest.upperBound - rest.lowerBound
                        categorized.append(rest)
                    }
                }
            }
            for residual in uncovered(0...axis.length, by: categorized) {
                let offsets = [0.0000004, 0.000002, 0.000025]
                func at(_ t: Double) -> [Int]? {
                    orderedCities(axis, at: residual.lowerBound + (residual.upperBound - residual.lowerBound) * t, offsets: offsets)
                }
                if let pairIDs = at(0.5), pairIDs.contains(city), at(0.15) == pairIDs, at(0.85) == pairIDs {
                    emit(axis, interval: residual)
                    stats[city][0] += residual.upperBound - residual.lowerBound
                } else {
                    // Confirm the displayed outer boundary without snapping it.
                    // The larger probe is for inventory only and cannot remove
                    // or create any stroke (including narrow straits).
                    func exterior(at t: Double) -> Int? {
                        let position = residual.lowerBound + (residual.upperBound - residual.lowerBound) * t
                        for offset in [0.0000004, 0.000002, 0.000025, 0.00025] {
                            let left = axis.point(position, offset: offset)
                            let right = axis.point(position, offset: -offset)
                            let l = landMask.contains(left), r = landMask.contains(right)
                            guard l != r else { continue }
                            let outside = l ? right : left
                            let neighbor = parentMasks.first { $0.0 != province && $0.2.contains(outside) && $0.1.contains(outside) }?.0
                            if let neighbor { return powers[neighbor] == powers[province] ? 5 : 6 }
                            return 7
                        }
                        return nil
                    }
                    let classification = exterior(at: 0.5)
                    let rank = classification.flatMap { middle in
                        exterior(at: 0.15) == middle && exterior(at: 0.85) == middle ? middle : nil
                    } ?? 4
                    stats[city][rank] += residual.upperBound - residual.lowerBound
                }
            }
        }
        // Imported member masks can split a seam across slightly different
        // vertices. Retain surveyed strokes supported by distinct city IDs
        // across the line, trimmed against the exact political land.
        for edge in legacy {
            for inland in inlandSegments(edge, in: landMask, boundaries: landEdges) {
                guard let axis = SeamAxis(inland) else { continue }
                for span in uncovered(0...axis.length, by: emitted.compactMap { axis.overlap($0, alignment: 0.000002) }) {
                    guard [0.15, 0.5, 0.85].allSatisfy({ t in
                        orderedCities(axis, at: span.lowerBound + (span.upperBound - span.lowerBound) * t,
                                      offsets: [0.0000004, 0.000002, 0.000025, 0.00025]) != nil
                    }) else { continue }
                    emitted.append(Edge(a: axis.point(span.lowerBound), b: axis.point(span.upperBound)))
                }
            }
        }
        let provinceCityIDs = Set(parts.map(\.id))
        func drawablePair(_ axis: SeamAxis, at middle: Double) -> [String]? {
            for offset in [0.00025, 0.000025, 0.0000025, 0.000001] {
                if let a = worldHit(axis.point(middle, offset: offset)),
                   let b = worldHit(axis.point(middle, offset: -offset)),
                   a != b, provinceCityIDs.contains(a), provinceCityIDs.contains(b) {
                    return [a, b].sorted()
                }
            }
            return nil
        }
        func drawable(_ edge: Edge, splits: Int = 0) -> [Edge] {
            guard let axis = SeamAxis(edge) else { return [] }
            func sidePair(_ t: Double) -> [String]? {
                drawablePair(axis, at: t * axis.length)
            }
            let a = sidePair(0.15), b = sidePair(0.5), c = sidePair(0.85)
            if let b, a == b, c == b { return [edge] }
            guard splits < 10, axis.length > 0.000004, a != nil || b != nil || c != nil else { return [] }
            let middle = axis.point(axis.length / 2)
            return drawable(Edge(a: edge.a, b: middle), splits: splits + 1)
                + drawable(Edge(a: middle, b: edge.b), splits: splits + 1)
        }
        let visible = emitted.flatMap { drawable($0) }
        for edge in visible {
            guard let axis = SeamAxis(edge),
                  let pairIDs = drawablePair(axis, at: axis.length / 2) else { continue }
            let candidates = old.candidates(edge)
            for gap in uncovered(0...axis.length, by: candidates.compactMap({ axis.overlap(old.edges[$0]) })) {
                let p = axis.point((gap.lowerBound + gap.upperBound) / 2)
                guard !candidates.contains(where: { old.edges[$0].distance(to: p) <= 0.000002 }) else { continue }
                missing.append("\(province),\(pairIDs[0]),\(pairIDs[1]),\(p.x),\(p.y),\(gap.upperBound - gap.lowerBound)")
            }
        }
        if !visible.isEmpty { result[province] = visible.map { [pair($0.a), pair($0.b)] } }
        for i in parts.indices {
            let numbers = stats[i].map { String(format: "%.10f", locale: Locale(identifier: "en_US_POSIX"), $0) }
            audit.append(([parts[i].id, province, powers[province] ?? "", String(groupedEdges[i].count)] + numbers).joined(separator: ","))
        }
    }
    return (result, audit, missing)
}

func crossesItself(_ ring: [[Double]]) -> Bool {
    let segments = edges(ring).map { edge in
        (edge, min(edge.a.x, edge.b.x), max(edge.a.x, edge.b.x))
    }.sorted { $0.1 < $1.1 }
    func side(_ e: Edge, _ p: CGPoint) -> Double {
        let dx = e.b.x - e.a.x, dy = e.b.y - e.a.y
        return (dx * (p.y - e.a.y) - dy * (p.x - e.a.x)) / max(1e-12, hypot(dx, dy))
    }
    for i in segments.indices {
        let (a, _, maxX) = segments[i]
        for j in (i + 1)..<segments.count {
            let (b, minX, _) = segments[j]
            if maxX < minX { break }
            if max(a.a.y, a.b.y) < min(b.a.y, b.b.y) || max(b.a.y, b.b.y) < min(a.a.y, a.b.y) { continue }
            let p = side(a, b.a), q = side(a, b.b)
            let r = side(b, a.a), s = side(b, a.b)
            if ((p > 0.000001 && q < -0.000001) || (q > 0.000001 && p < -0.000001)) &&
               ((r > 0.000001 && s < -0.000001) || (s > 0.000001 && r < -0.000001)) { return true }
        }
    }
    return false
}

func validate(_ output: CityAtlas, _ atlas: Atlas, _ shapes: Shapes, _ catalog: Catalog, metricsFile: String) throws -> Bool {
    let tolerance = 0.000010 // square degrees per province/city pair
    let reference = selectableParents(atlas, shapes)
    var issues: [String] = []
    let owners = Dictionary(uniqueKeysWithValues: (atlas.regions + atlas.groups.map(\.area)).map { ($0.id, $0.power) })
    let groups = Dictionary(grouping: output.cities, by: \.province)
    let scenario = try read("scenario_1877.json", as: Scenario.self)
    let usedPowers = Set(groups.keys.compactMap { owners[$0] })
    if usedPowers != Set(scenario.powers.map(\.id)) { issues.append("scenario powers mismatch") }
    var ids = Set<String>()
    var metrics = ["kimlik,şehir,vilayet,ülke,km2,tıklama_pt2,merkez_açıklığı_pt,en_boy,parça,merkez_düzeltme_km,yöntem"]
    var shifted = 0, shoreSnaps = 0, outsideOriginal = 0, thin = 0, holes = 0
    for city in output.cities {
        if !ids.insert(city.id).inserted { issues.append("duplicate \(city.id)") }
        guard owners[city.province] != nil, shapes.regions[city.province] != nil, output.sources[city.source] != nil else {
            issues.append("unknown province/source \(city.id)")
            continue
        }
        let valid = !city.rings.isEmpty && city.rings.allSatisfy { ring in
            ring.count >= 3 && ring.allSatisfy {
                $0.count == 2 && (-180.00001...180.00001).contains($0[0]) && (-90.00001...90.00001).contains($0[1])
            } && area([ring]) > 1e-15 && !crossesItself(ring)
        }
        guard valid, city.selection.count == 2, city.center.count == 2 else {
            issues.append("invalid ring or coordinate \(city.id)")
            continue
        }
        let polygon = path(city.rings)
        let c = point(city.selection)
        if !polygon.contains(c, using: .winding) { issues.append("selection not on land \(city.id)") }
        // The atlas uses four projected units per degree and a 116 pt scale bar.
        let scale = 115 / (116 * 111.32 * max(0.001, cos(c.y * .pi / 180)))
        let boundary = city.rings.flatMap(edges)
        let clearance = (boundary.map { $0.distance(to: c) }.min() ?? 0) / scale
        var areaInPoints = 0
        for y in stride(from: -31.0, through: 31.0, by: 2) {
            for x in stride(from: -31.0, through: 31.0, by: 2) {
                if polygon.contains(CGPoint(x: c.x + x * scale, y: c.y + y * scale), using: .winding) {
                    areaInPoints += 4
                }
            }
        }
        let largest = city.rings.max { area([$0]) < area([$1]) } ?? []
        let bounds = path([largest]).boundingBoxOfPath
        let ratio = max(bounds.width, bounds.height) / max(0.000001, min(bounds.width, bounds.height))
        let center = point(city.center)
        if !polygon.contains(center, using: .winding) { outsideOriginal += 1 }
        let shift = 111.32 * hypot((center.x - c.x) * cos(c.y * .pi / 180), center.y - c.y)
        if shift > 0.001 { shifted += 1; if shift < 15 { shoreSnaps += 1 } }
        if clearance < 8 || areaInPoints < 1024 || ratio > 5 { thin += 1 }
        holes += city.rings.filter { ring in
            ring.indices.reduce(0.0) { sum, i in
                let a = ring[i], b = ring[(i + 1) % ring.count]
                return sum + a[0] * b[1] - a[1] * b[0]
            } < 0
        }.count
        let title = city.name.replacingOccurrences(of: "\"",
                                                     with: "\"\"")
        let values = [city.id, "\"\(title)\"", city.province, owners[city.province] ?? "",
                      String(format: "%.3f", area(city.rings, squareKilometers: true)), String(areaInPoints),
                      String(format: "%.2f", clearance), String(format: "%.2f", ratio),
                      String(city.rings.count), String(format: "%.3f", shift), city.method]
        metrics.append(values.joined(separator: ","))
    }
    var maximumLoss = 0.0, maximumSpill = 0.0, maximumOverlap = 0.0
    for (id, rings) in reference.sorted(by: { $0.key < $1.key }) {
        let parent = path(rings)
        let children = groups[id] ?? []
        if children.isEmpty { issues.append("uncovered province \(id)") }
        let combined = path(children.flatMap(\.rings))
        let loss = area(lines(parent.subtracting(combined, using: .winding)))
        let spill = area(lines(combined.subtracting(parent, using: .winding)))
        maximumLoss = max(maximumLoss, loss)
        maximumSpill = max(maximumSpill, spill)
        if loss > tolerance || spill > tolerance { issues.append("coverage \(id) gap \(loss) spill \(spill)") }
        let paths = children.map { ($0.id, path($0.rings)) }
        for i in paths.indices {
            for j in (i + 1)..<paths.count where paths[i].1.boundingBoxOfPath.intersects(paths[j].1.boundingBoxOfPath) {
                let overlap = area(lines(paths[i].1.intersection(paths[j].1, using: .winding)))
                maximumOverlap = max(maximumOverlap, overlap)
                if overlap > tolerance { issues.append("overlap \(paths[i].0) \(paths[j].0): \(overlap)") }
            }
        }
    }
    // Test the derived render lines as open paths. A closure across an island or
    // an enclave would have positive length outside the authoritative land mask.
    var strayLength = 0.0
    for (province, lines) in output.internalLinesByProvince {
        guard let rings = reference[province] else { issues.append("unknown border owner \(province)"); continue }
        let parent = path(rings)
        let boundaries = rings.flatMap(edges)
        for line in lines {
            guard line.count == 2 else { issues.append("invalid open border \(province)"); continue }
            let seam = Edge(a: point(line[0]), b: point(line[1]))
            let full = hypot(seam.b.x - seam.a.x, seam.b.y - seam.a.y)
            let onLand = inlandSegments(seam, in: parent, boundaries: boundaries).reduce(0.0) {
                $0 + hypot($1.b.x - $1.a.x, $1.b.y - $1.a.y)
            }
            if full - onLand > 0.000002 { strayLength += full - onLand }
        }
    }
    if strayLength > 0.0001 { issues.append("render lines outside political land: \(strayLength) degrees") }
    let parents = reference.sorted(by: { $0.key < $1.key }).map { ($0.key, path($0.value)) }
    var crossProvince = 0.0
    for i in parents.indices {
        for j in (i + 1)..<parents.count where parents[i].1.boundingBoxOfPath.intersects(parents[j].1.boundingBoxOfPath) {
            let overlap = area(lines(parents[i].1.intersection(parents[j].1, using: .winding)))
            crossProvince = max(crossProvince, overlap)
            if overlap > tolerance { issues.append("parent overlap \(parents[i].0) \(parents[j].0): \(overlap)") }
        }
    }
    print("Maximum parent overlap \(crossProvince) square degrees.")
    print("Cities \(output.cities.count), provinces \(groups.count), powers \(Set(groups.keys.compactMap { owners[$0] }).count)")
    print("Center adjustments \(shifted), under 15 km \(shoreSnaps), originals outside cells \(outsideOriginal), click/shape outliers \(thin), winding holes \(holes)")
    print("Maximum gap \(maximumLoss), spill \(maximumSpill), overlap \(maximumOverlap) in square degrees. Border spill length \(strayLength) degrees.")
    print("Unused centers \(catalog.seeds.filter { !ids.contains($0.id) }.map { "\($0.name) [\($0.member)]" }.joined(separator: ", "))")
    for issue in issues { print("ERROR \(issue)") }
    try (metrics.joined(separator: "\n") + "\n").write(toFile: metricsFile, atomically: true, encoding: .utf8)
    return issues.isEmpty
}

let atlas = try read("historical_geography_1877.json", as: Atlas.self)
let shapes = try read("historical_shapes_1877.json", as: Shapes.self)
let catalog = try read("historical_city_centers_1877.json", as: Catalog.self)
let args = CommandLine.arguments
guard args.count == 3 else {
    print("Usage: generate_historical_cities <member-masks.json> <metrics.csv> | --validate <metrics.csv> | --rebuild-lines <metrics.csv>")
    exit(2)
}
let destination = "historical_city_regions_1877.json"
if args[1] == "--rebuild-lines" {
    let existing = try read(destination, as: CityAtlas.self)
    let inventory = boundaryInventory(existing.cities, parents: selectableParents(atlas, shapes),
                                      atlas: atlas, previous: existing.internalLinesByProvince)
    let proposed = CityAtlas(sources: existing.sources, cities: existing.cities, internalLinesByProvince: inventory.lines)
    guard try validate(proposed, atlas, shapes, catalog, metricsFile: args[2]) else { exit(1) }
    let url = URL(fileURLWithPath: destination)
    var data = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] ?? [:]
    data["internalLinesByProvince"] = inventory.lines
    try JSONSerialization.data(withJSONObject: data, options: [.sortedKeys, .withoutEscapingSlashes]).write(to: url, options: .atomic)
    try (inventory.audit.joined(separator: "\n") + "\n").write(toFile: args[2] + ".edges.csv", atomically: true, encoding: .utf8)
    try (inventory.missing.joined(separator: "\n") + "\n").write(toFile: args[2] + ".restored.csv", atomically: true, encoding: .utf8)
    print("Derived \(inventory.lines.values.reduce(0) { $0 + $1.count }) unique shared intervals.")
    exit(0)
} else if args[1] != "--validate" {
    let cities = create(atlas, shapes, catalog, try read(args[1], as: [String: Rings].self))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(cities).write(to: URL(fileURLWithPath: destination), options: .atomic)
}
let packaged = try read(destination, as: CityAtlas.self)
exit(try validate(packaged, atlas, shapes, catalog, metricsFile: args[2]) ? 0 : 1)
