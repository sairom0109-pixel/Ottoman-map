import CoreGraphics
import Foundation
import ImageIO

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
    let lineCitiesByProvince: [String: [[String]]]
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

// MARK: - Terrain, rivers and 1877 district lines (tools/fetch_geodata.py, tools/prepare_geodata.py)

struct Elevation {
    private var tiles: [Int: [Float]] = [:]
    let folder: String
    init(folder: String) { self.folder = folder }

    mutating func meters(_ lon: Double, _ lat: Double) -> Float {
        let size = 32 * 256
        var longitude = lon
        while longitude >= 180 { longitude -= 360 }
        while longitude < -180 { longitude += 360 }
        let phi = max(-84, min(84, lat)) * .pi / 180
        let x = min(size - 1, max(0, Int((longitude + 180) / 360 * Double(size))))
        let y = min(size - 1, max(0, Int((1 - asinh(tan(phi)) / .pi) / 2 * Double(size))))
        let key = (x / 256) * 100 + y / 256
        if tiles[key] == nil { tiles[key] = load("\(folder)/\(x / 256)_\(y / 256).png") }
        let tile = tiles[key]!
        return tile.isEmpty ? 0 : tile[(y % 256) * 256 + x % 256]
    }

    private func load(_ path: String) -> [Float] {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return [] }
        let step = image.bitsPerPixel / 8, row = image.bytesPerRow
        precondition(image.width == 256 && image.height == 256 && step >= 3, "Unexpected elevation tile \(path)")
        var result = [Float](repeating: 0, count: 65_536)
        for y in 0..<256 {
            for x in 0..<256 {
                let o = y * row + x * step
                // Sea floor is irrelevant for land borders.
                result[y * 256 + x] = max(0, Float(bytes[o]) * 256 + Float(bytes[o + 1]) + Float(bytes[o + 2]) / 256 - 32768)
            }
        }
        return result
    }
}

struct Line { let kind: UInt8; let points: [CGPoint]; let bounds: CGRect }

func loadLines(_ file: String) throws -> [Line] {
    let data = try Data(contentsOf: URL(fileURLWithPath: file))
    var result: [Line] = [], offset = 0
    data.withUnsafeBytes { raw in
        while offset + 5 <= raw.count {
            let kind = raw[offset]
            let count = Int(raw.loadUnaligned(fromByteOffset: offset + 1, as: UInt32.self))
            offset += 5
            var points: [CGPoint] = []
            points.reserveCapacity(count)
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for _ in 0..<count {
                let x = Double(raw.loadUnaligned(fromByteOffset: offset, as: Float.self))
                let y = Double(raw.loadUnaligned(fromByteOffset: offset + 4, as: Float.self))
                offset += 8
                points.append(CGPoint(x: x, y: y))
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
            result.append(Line(kind: kind, points: points, bounds: CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)))
        }
    }
    return result
}

// Smooth value noise keeps borders in featureless desert and steppe from becoming ruler lines.
func noise(_ x: Double, _ y: Double) -> Double {
    func hash(_ a: Int, _ b: Int) -> Double {
        var h = UInt64(bitPattern: Int64(a &* 374_761_393 &+ b &* 668_265_263))
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Double((h ^ (h >> 16)) & 0xffff) / 65535
    }
    func layer(_ x: Double, _ y: Double) -> Double {
        let i = Int(floor(x)), j = Int(floor(y))
        var u = x - floor(x), v = y - floor(y)
        u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v)
        let top = hash(i, j) + (hash(i + 1, j) - hash(i, j)) * u
        let bottom = hash(i, j + 1) + (hash(i + 1, j + 1) - hash(i, j + 1)) * u
        return top + (bottom - top) * v
    }
    return 0.65 * layer(x * 2.3, y * 2.3) + 0.35 * layer(x * 7.1, y * 7.1)
}

struct Heap {
    private var items: [(Float, Int32, Int32)] = []
    var isEmpty: Bool { items.isEmpty }
    mutating func push(_ item: (Float, Int32, Int32)) {
        items.append(item)
        var i = items.count - 1
        while i > 0 {
            let parent = (i - 1) / 2
            if items[parent].0 <= item.0 { break }
            items[i] = items[parent]; i = parent
        }
        items[i] = item
    }
    mutating func pop() -> (Float, Int32, Int32) {
        let top = items[0], last = items.removeLast()
        guard !items.isEmpty else { return top }
        var i = 0
        while true {
            var child = 2 * i + 1
            if child >= items.count { break }
            if child + 1 < items.count, items[child + 1].0 < items[child].0 { child += 1 }
            if items[child].0 >= last.0 { break }
            items[i] = items[child]; i = child
        }
        items[i] = last
        return top
    }
}

// Even-odd land test and segment crossings, bucketed by latitude.
struct LandIndex {
    private let step: Double
    private var bands: [Int: [Edge]] = [:]
    init(_ rings: Rings, step: Double) {
        self.step = step
        for edge in rings.flatMap(edges) {
            for band in Int(floor(min(edge.a.y, edge.b.y) / step))...Int(floor(max(edge.a.y, edge.b.y) / step)) {
                bands[band, default: []].append(edge)
            }
        }
    }
    func contains(_ p: CGPoint) -> Bool {
        var winding = 0
        for e in bands[Int(floor(p.y / step))] ?? [] where (e.a.y > p.y) != (e.b.y > p.y) {
            if p.x < e.a.x + (e.b.x - e.a.x) * (p.y - e.a.y) / (e.b.y - e.a.y) { winding += e.b.y > e.a.y ? 1 : -1 }
        }
        return winding != 0
    }
    func crossings(_ a: CGPoint, _ b: CGPoint) -> [Double] {
        var result: [Double] = []
        let dx = b.x - a.x, dy = b.y - a.y
        for band in Int(floor(min(a.y, b.y) / step))...Int(floor(max(a.y, b.y) / step)) {
            for e in bands[band] ?? [] {
                if max(e.a.x, e.b.x) < min(a.x, b.x) || min(e.a.x, e.b.x) > max(a.x, b.x) { continue }
                let ex = e.b.x - e.a.x, ey = e.b.y - e.a.y
                let determinant = dx * ey - dy * ex
                guard abs(determinant) > 1e-15 else { continue }
                let t = ((e.a.x - a.x) * ey - (e.a.y - a.y) * ex) / determinant
                let u = ((e.a.x - a.x) * dy - (e.a.y - a.y) * dx) / determinant
                if t > 0, t < 1, u >= -1e-9, u <= 1 + 1e-9 { result.append(t) }
            }
        }
        return result.sorted()
    }
}

// MARK: - Region growing

struct Chain { var left: Int; var right: Int; var points: [CGPoint] }

func simplified(_ points: [CGPoint], tolerance: Double) -> [CGPoint] {
    guard points.count > 2 else { return points }
    var keep = [Bool](repeating: false, count: points.count)
    keep[0] = true; keep[points.count - 1] = true
    var spans = [(0, points.count - 1)]
    while let (a, b) = spans.popLast() {
        let edge = Edge(a: points[a], b: points[b])
        var far = a, distance = 0.0
        for i in (a + 1)..<max(a + 1, b) {
            let d = edge.distance(to: points[i])
            if d > distance { far = i; distance = d }
        }
        // A closed loop starts and ends on one point; always keep its far side.
        if distance > tolerance || (points[a] == points[b] && b - a > 3 && far != a) {
            keep[far] = true
            spans.append((a, far)); spans.append((far, b))
        }
    }
    return points.indices.filter { keep[$0] }.map { points[$0] }
}

func rounded(_ points: [CGPoint], passes: Int) -> [CGPoint] {
    var line = points
    for _ in 0..<passes where line.count > 2 {
        var next = [line[0]]
        for i in 0..<(line.count - 1) {
            let a = line[i], b = line[i + 1]
            if i > 0 { next.append(CGPoint(x: a.x * 0.75 + b.x * 0.25, y: a.y * 0.75 + b.y * 0.25)) }
            if i < line.count - 2 { next.append(CGPoint(x: a.x * 0.25 + b.x * 0.75, y: a.y * 0.25 + b.y * 0.75)) }
        }
        next.append(line[line.count - 1])
        line = next
    }
    return line
}

// Drop rounding debris: repeated points and rings without visible area.
func clean(_ rings: Rings) -> Rings {
    rings.compactMap { ring in
        var result: [[Double]] = []
        for p in ring {
            let q = [(p[0] * 1_000_000).rounded() / 1_000_000, (p[1] * 1_000_000).rounded() / 1_000_000]
            if result.last != q { result.append(q) }
        }
        if result.first == result.last { result.removeLast() }
        return result.count >= 3 && area([result]) > 1e-9 ? result : nil
    }
}

struct Partition { var cities: [City]; var lines: Rings; var pairs: [[String]]; var provinces: [String: Rings] }

func partition(province: String, rings parentRings: Rings, seeds: [Center], geography: [Line],
               elevation: inout Elevation) -> Partition {
    let parent = path(parentRings)
    let wide = parent.boundingBoxOfPath.width > 180
    func shift(_ x: Double) -> Double { wide && x < 0 ? x + 360 : x }
    let rings = parentRings.map { ring in ring.map { [shift($0[0]), $0[1]] } }
    let box = path(rings).boundingBoxOfPath
    let latitude = max(box.minY, min(box.maxY, box.midY))
    let squeeze = max(0.4, cos(latitude * .pi / 180))
    let cellY = max(0.018, max(box.width * squeeze, box.height) / 1500)
    let cellX = cellY / squeeze
    let originX = box.minX - 3 * cellX, originY = box.minY - 3 * cellY
    let width = Int(box.width / cellX) + 7, height = Int(box.height / cellY) + 7
    let count = width * height
    func center(_ i: Int, _ j: Int) -> CGPoint { CGPoint(x: originX + (Double(i) + 0.5) * cellX, y: originY + (Double(j) + 0.5) * cellY) }

    // Land raster by scanline.
    var land = [Bool](repeating: false, count: count)
    var crossings = [[(Double, Int)]](repeating: [], count: height)
    for edge in rings.flatMap(edges) where edge.a.y != edge.b.y {
        let low = min(edge.a.y, edge.b.y), high = max(edge.a.y, edge.b.y)
        let first = max(0, Int(ceil((low - originY) / cellY - 0.5)))
        for j in first..<height {
            let y = originY + (Double(j) + 0.5) * cellY
            if y >= high { break }
            if y < low { continue }
            crossings[j].append((edge.a.x + (edge.b.x - edge.a.x) * (y - edge.a.y) / (edge.b.y - edge.a.y),
                                 edge.b.y > edge.a.y ? 1 : -1))
        }
    }
    for j in 0..<height {
        let row = crossings[j].sorted { $0.0 < $1.0 }
        var winding = 0, next = 0
        for i in 0..<width {
            let x = originX + (Double(i) + 0.5) * cellX
            while next < row.count && row[next].0 < x { winding += row[next].1; next += 1 }
            land[j * width + i] = winding != 0
        }
    }

    // Cost of entering a cell: ridges, rivers and surveyed district lines resist a city's reach.
    var cost = [Float](repeating: 1, count: count)
    var heights = [Float](repeating: 0, count: count)
    for j in 0..<height {
        for i in 0..<width where land[j * width + i] {
            let p = center(i, j)
            heights[j * width + i] = elevation.meters(p.x, p.y)
        }
    }
    let reach = max(2, Int(0.12 / cellY))
    for j in 0..<height {
        for i in 0..<width where land[j * width + i] {
            let here = heights[j * width + i]
            var sum: Float = 0, n: Float = 0
            for (di, dj) in [(-reach, 0), (reach, 0), (0, -reach), (0, reach), (-reach, -reach), (reach, reach), (-reach, reach), (reach, -reach)] {
                let a = i + di, b = j + dj
                if a >= 0, a < width, b >= 0, b < height, land[b * width + a] { sum += heights[b * width + a]; n += 1 }
            }
            let ridge = n > 0 ? max(0, here - sum / n) : 0
            let p = center(i, j)
            cost[j * width + i] = 1 + min(8, ridge / 60) + min(2, here / 1500) + Float(noise(p.x * 0.55, p.y * 0.55)) * 1.4
        }
    }
    var barrier = [UInt8](repeating: 0, count: count)
    let extent = CGRect(x: originX, y: originY, width: Double(width) * cellX, height: Double(height) * cellY)
    for line in geography where wide || extent.intersects(line.bounds.insetBy(dx: -0.001, dy: -0.001)) {
        for k in 1..<line.points.count {
            let a = CGPoint(x: shift(line.points[k - 1].x), y: line.points[k - 1].y)
            let b = CGPoint(x: shift(line.points[k].x), y: line.points[k].y)
            if abs(a.x - b.x) > 20 { continue }
            let steps = max(1, Int(max(abs(b.x - a.x) / cellX, abs(b.y - a.y) / cellY) * 3))
            for s in 0...steps {
                let t = Double(s) / Double(steps)
                let i = Int(floor((a.x + (b.x - a.x) * t - originX) / cellX)), j = Int(floor((a.y + (b.y - a.y) * t - originY) / cellY))
                if i >= 0, i < width, j >= 0, j < height { barrier[j * width + i] |= line.kind }
            }
        }
    }
    for c in 0..<count {
        if barrier[c] & 2 != 0 { cost[c] += 11 } else if barrier[c] & 1 != 0 { cost[c] += 7 }
    }

    // Seeds on land cells.
    var anchors: [(Center, Int)] = []
    var taken = Set<Int>()
    func nearestLand(_ p: CGPoint, radius: Int) -> Int? {
        let i = Int(floor((p.x - originX) / cellX)), j = Int(floor((p.y - originY) / cellY))
        for r in 0...radius {
            var best: (Double, Int)?
            for dj in -r...r {
                for di in -r...r where max(abs(di), abs(dj)) == r {
                    let a = i + di, b = j + dj
                    guard a >= 0, a < width, b >= 0, b < height, land[b * width + a], !taken.contains(b * width + a) else { continue }
                    let d = Double(di * di + dj * dj)
                    if best == nil || d < best!.0 { best = (d, b * width + a) }
                }
            }
            if let best { return best.1 }
        }
        return nil
    }
    for seed in seeds {
        let p = CGPoint(x: shift(seed.coordinate[0]), y: seed.coordinate[1])
        if let cell = nearestLand(p, radius: max(3, Int(0.6 / cellY))) { anchors.append((seed, cell)); taken.insert(cell) }
    }
    if anchors.isEmpty, let first = seeds.first,
       let cell = nearestLand(CGPoint(x: shift(first.coordinate[0]), y: first.coordinate[1]), radius: max(width, height)) {
        anchors.append((first, cell))
    }

    // Multi-source Dijkstra.
    var label = [Int32](repeating: -1, count: count)
    var best = [Float](repeating: .infinity, count: count)
    var heap = Heap()
    for (index, anchor) in anchors.enumerated() { best[anchor.1] = 0; heap.push((0, Int32(anchor.1), Int32(index))) }
    let moves: [(Int, Int, Float)] = [(1, 0, 1), (-1, 0, 1), (0, 1, 1), (0, -1, 1), (1, 1, 1.4142), (1, -1, 1.4142), (-1, 1, 1.4142), (-1, -1, 1.4142)]
    while !heap.isEmpty {
        let (distance, raw, owner) = heap.pop()
        let c = Int(raw)
        if label[c] >= 0 { continue }
        label[c] = owner
        let i = c % width, j = c / width
        for (di, dj, length) in moves {
            let a = i + di, b = j + dj
            guard a >= 0, a < width, b >= 0, b < height else { continue }
            let n = b * width + a
            guard land[n], label[n] < 0 else { continue }
            let next = distance + length * cost[n]
            if next < best[n] { best[n] = next; heap.push((next, Int32(n), owner)) }
        }
    }
    // Islands without a city of their own go to the nearest city as a whole.
    var visited = [Bool](repeating: false, count: count)
    for start in 0..<count where land[start] && label[start] < 0 && !visited[start] {
        var island = [start], head = 0
        visited[start] = true
        while head < island.count {
            let c = island[head]; head += 1
            for (di, dj, _) in moves {
                let a = c % width + di, b = c / width + dj
                guard a >= 0, a < width, b >= 0, b < height else { continue }
                let n = b * width + a
                if land[n] && label[n] < 0 && !visited[n] { visited[n] = true; island.append(n) }
            }
        }
        let middle = island[island.count / 2]
        let owner = anchors.indices.min {
            let a = anchors[$0].1, b = anchors[$1].1
            func d(_ c: Int) -> Double { hypot(Double(c % width - middle % width), Double(c / width - middle / width)) }
            return d(a) < d(b)
        }!
        for c in island { label[c] = Int32(owner) }
    }
    // Extend labels over the sea so that smoothing never leaves a gap on the coast.
    var queue = (0..<count).filter { label[$0] >= 0 }, head = 0
    while head < queue.count {
        let c = queue[head]; head += 1
        for (di, dj, _) in moves.prefix(4) {
            let a = c % width + di, b = c / width + dj
            guard a >= 0, a < width, b >= 0, b < height else { continue }
            let n = b * width + a
            if label[n] < 0 { label[n] = label[c]; queue.append(n) }
        }
    }

    // Boundary graph on cell corners. Each directed edge keeps `left` on its left side.
    func at(_ i: Int, _ j: Int) -> Int { i >= 0 && i < width && j >= 0 && j < height ? Int(label[j * width + i]) : -1 }
    let stride = width + 1
    var links: [Int: [Int]] = [:]
    var sides: [Int: (Int, Int)] = [:] // from * 4 + direction -> (left, right)
    func connect(_ u: Int, _ v: Int, left: Int, right: Int) {
        links[u, default: []].append(v); links[v, default: []].append(u)
        sides[u &* 1_000_000_007 &+ v] = (left, right)
        sides[v &* 1_000_000_007 &+ u] = (right, left)
    }
    for j in 0...height {
        for i in 0...width {
            if i < width, at(i, j) != at(i, j - 1) { connect(j * stride + i, j * stride + i + 1, left: at(i, j), right: at(i, j - 1)) }
            if j < height, at(i, j) != at(i - 1, j) { connect(j * stride + i, (j + 1) * stride + i, left: at(i - 1, j), right: at(i, j)) }
        }
    }
    var used = Set<Int>()
    var chains: [Chain] = []
    func edgeKey(_ u: Int, _ v: Int) -> Int { min(u, v) &* 1_000_000_007 &+ max(u, v) }
    func corner(_ v: Int) -> CGPoint { CGPoint(x: originX + Double(v % stride) * cellX, y: originY + Double(v / stride) * cellY) }
    func trace(_ start: Int, _ first: Int) {
        guard !used.contains(edgeKey(start, first)) else { return }
        used.insert(edgeKey(start, first))
        let (left, right) = sides[start &* 1_000_000_007 &+ first]!
        var vertices = [start, first]
        while links[vertices.last!]!.count == 2 && vertices.last! != start {
            let v = vertices.last!
            guard let next = links[v]!.first(where: { !used.contains(edgeKey(v, $0)) }) else { break }
            used.insert(edgeKey(v, next))
            vertices.append(next)
        }
        // Midpoints of the staircase edges follow the true seam without its right angles.
        var points = [corner(vertices[0])]
        for k in 1..<vertices.count {
            let a = corner(vertices[k - 1]), b = corner(vertices[k])
            points.append(CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2))
        }
        points.append(corner(vertices[vertices.count - 1]))
        chains.append(Chain(left: left, right: right,
                            points: rounded(simplified(points, tolerance: cellY * 2.2), passes: 3)))
    }
    for v in links.keys.sorted() where links[v]!.count != 2 { for n in links[v]!.sorted() { trace(v, n) } }
    for v in links.keys.sorted() { for n in links[v]!.sorted() { trace(v, n) } }

    // Assemble each city's outline from its chains.
    func key(_ p: CGPoint) -> Int { Int(((p.x - originX) / cellX * 2).rounded()) &* 1_000_003 &+ Int(((p.y - originY) / cellY * 2).rounded()) }
    var owned = [[[CGPoint]]](repeating: [], count: anchors.count)
    for chain in chains {
        if chain.left >= 0 { owned[chain.left].append(chain.points) }
        if chain.right >= 0 { owned[chain.right].append(chain.points.reversed()) }
    }
    func outline(_ pieces: [[CGPoint]]) -> Rings {
        var starts: [Int: [Int]] = [:]
        for (i, points) in pieces.enumerated() { starts[key(points[0]), default: []].append(i) }
        var done = [Bool](repeating: false, count: pieces.count)
        var result: Rings = []
        for i in pieces.indices where !done[i] {
            var ring: [CGPoint] = []
            var current: Int? = i
            while let c = current {
                done[c] = true
                ring += pieces[c].dropLast()
                current = starts[key(pieces[c].last!)]?.first { !done[$0] }
            }
            if ring.count >= 3 { result.append(ring.map(pair)) }
        }
        if wide { result += result.map { ring in ring.map { [$0[0] - 360, $0[1]] } } }
        return result
    }

    // Joined provinces are cut first, along the same chains that later separate their cities.
    let names = Array(Set(anchors.map(\.0.province))).sorted()
    var land_: [String: CGPath] = [:]
    var rest = parent
    for (position, name) in names.enumerated() {
        if position == names.count - 1 { land_[name] = rest; break }
        func inside(_ label: Int) -> Bool { label >= 0 && anchors[label].0.province == name }
        let pieces: [[CGPoint]] = chains.compactMap { chain in
            inside(chain.left) == inside(chain.right) ? nil : inside(chain.left) ? chain.points : chain.points.reversed()
        }
        land_[name] = rest.intersection(path(outline(pieces)), using: .winding)
        rest = rest.subtracting(land_[name]!, using: .winding)
    }

    var remaining = land_
    var cities: [City] = []
    var kept: [Int: String] = [:]
    // Smallest first: the running remainder stays simple and the largest city absorbs rounding.
    var cells = [Int](repeating: 0, count: anchors.count)
    for c in 0..<count where land[c] { cells[Int(label[c])] += 1 }
    let order = anchors.indices.sorted { (cells[$0], $0) < (cells[$1], $1) }
    var waiting = Dictionary(grouping: anchors, by: \.0.province).mapValues(\.count)
    for index in order {
        let (seed, cell) = anchors[index]
        waiting[seed.province]! -= 1
        let last = waiting[seed.province] == 0
        let available = remaining[seed.province]!
        let shape = last ? available : available.intersection(path(outline(owned[index])), using: .winding)
        let cityRings = clean(lines(shape))
        let p = center(cell % width, cell / width)
        let anchor = CGPoint(x: p.x > 180 ? p.x - 360 : p.x, y: p.y)
        let real = point(seed.coordinate)
        let wanted = shape.contains(real, using: .winding) ? real : anchor
        guard !cityRings.isEmpty, let selection = interior(near: wanted, in: path(cityRings), maximumRadius: nil) else { continue }
        cities.append(City(id: seed.id, name: seed.name, province: seed.province, center: seed.coordinate,
                           selection: pair(accessibleSelection(selection, in: path(cityRings), rings: cityRings)),
                           zoom: seed.zoom, source: seed.source, member: seed.member,
                           method: anchors.count == 1 ? "wholeProvince" : "terrainGrowth", rings: cityRings))
        kept[index] = seed.id
        if !last { remaining[seed.province] = available.subtracting(shape, using: .winding) }
    }

    // Inner boundaries: the same chains, cut where they leave the province land.
    let index = LandIndex(rings, step: max(cellY * 8, 0.1))
    var result = Partition(cities: cities.sorted { $0.id < $1.id }, lines: [], pairs: [],
                           provinces: names.count > 1 ? land_.mapValues { clean(lines($0)) } : [:])
    for chain in chains {
        guard let a = kept[chain.left], let b = kept[chain.right] else { continue }
        var current: [CGPoint] = []
        func finish() {
            // Crumbs left on islets and ragged coasts are noise, not borders.
            let length = zip(current, current.dropFirst()).reduce(0.0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
            if current.count > 1 && length > 0.09 {
                result.lines.append(current.map { [$0.x > 180 ? $0.x - 360 : $0.x, $0.y] })
                result.pairs.append([a, b].sorted())
            }
            current = []
        }
        for k in 1..<chain.points.count {
            let p = chain.points[k - 1], q = chain.points[k]
            let cuts = [0] + index.crossings(p, q) + [1]
            func along(_ t: Double) -> CGPoint { CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t) }
            for c in 1..<cuts.count where cuts[c] - cuts[c - 1] > 1e-9 {
                if index.contains(along((cuts[c - 1] + cuts[c]) / 2)) {
                    if current.isEmpty { current = [along(cuts[c - 1])] }
                    current.append(along(cuts[c]))
                } else {
                    finish()
                }
            }
        }
        finish()
    }
    return result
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

// Inside these empires the old province lines were schematic. Their cities grow across one
// joined landmass, and each province becomes the union of its own cities.
let joinedProvinces = [["anadolu", "bagdat", "hicaz", "osmanli-rumeli", "suriye-levant"]]

func create(_ atlas: Atlas, _ shapes: Shapes, _ catalog: Catalog, geography: [Line],
            elevation: inout Elevation) -> (atlas: CityAtlas, reshaped: [String: Rings]) {
    let seedsByProvince = Dictionary(grouping: catalog.seeds, by: \.province)
    let parents = selectableParents(atlas, shapes)
    var cities: [City] = []
    var borders: [String: Rings] = [:]
    var pairs: [String: [[String]]] = [:]
    var reshaped: [String: Rings] = [:]
    let joined = Set(joinedProvinces.flatMap { $0 })
    for group in joinedProvinces + parents.keys.sorted().filter({ !joined.contains($0) }).map({ [$0] }) {
        let land = group.dropFirst().reduce(path(parents[group[0]] ?? [])) {
            $0.union(path(parents[$1] ?? []), using: .winding)
        }
        let rings = group.count == 1 ? parents[group[0]] ?? [] : clean(lines(land))
        let part = partition(province: group.joined(separator: "+"), rings: rings,
                             seeds: group.flatMap { seedsByProvince[$0] ?? [] }, geography: geography, elevation: &elevation)
        cities += part.cities
        let province = Dictionary(uniqueKeysWithValues: part.cities.map { ($0.id, $0.province) })
        for (line, pair) in zip(part.lines, part.pairs) where province[pair[0]] == province[pair[1]] {
            let key = province[pair[0]]!
            borders[key, default: []].append(line)
            pairs[key, default: []].append(pair)
        }
        reshaped.merge(part.provinces) { _, new in new }
        print("\(group.joined(separator: "+")): \(part.cities.count) city regions")
        fflush(stdout)
    }
    return (CityAtlas(sources: catalog.sources, cities: cities, internalLinesByProvince: borders,
                      lineCitiesByProvince: pairs), reshaped)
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
        let index = LandIndex(rings, step: 0.2)
        for line in lines {
            guard line.count >= 2 else { issues.append("invalid open border \(province)"); continue }
            for k in 1..<line.count where abs(line[k][0] - line[k - 1][0]) < 180 {
                let a = point(line[k - 1]), b = point(line[k])
                let cuts = [0] + index.crossings(a, b) + [1]
                for c in 1..<cuts.count {
                    let t = (cuts[c - 1] + cuts[c]) / 2
                    let length = (cuts[c] - cuts[c - 1]) * hypot(b.x - a.x, b.y - a.y)
                    if length > 0.000002, !index.contains(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)) {
                        strayLength += length
                    }
                }
            }
        }
    }
    if strayLength > 0.01 { issues.append("render lines outside political land: \(strayLength) degrees") }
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
var shapes = try read("historical_shapes_1877.json", as: Shapes.self)
let catalog = try read("historical_city_centers_1877.json", as: Catalog.self)
let args = CommandLine.arguments
guard args.count == 3, args[1] == "--build" || args[1] == "--validate" else {
    print("Usage: generate_historical_cities --build <metrics.csv> | --validate <metrics.csv>")
    exit(2)
}
let destination = "historical_city_regions_1877.json"
if args[1] == "--build" {
    var elevation = Elevation(folder: "tools/geo_cache/tiles")
    let built = create(atlas, shapes, catalog, geography: try loadLines("tools/geo_cache/lines.bin"), elevation: &elevation)
    if !built.reshaped.isEmpty {
        let url = URL(fileURLWithPath: "historical_shapes_1877.json")
        var file = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        var regions = file["regions"] as! [String: Any]
        for (key, rings) in built.reshaped { regions[key] = rings }
        file["regions"] = regions
        try JSONSerialization.data(withJSONObject: file, options: [.sortedKeys, .withoutEscapingSlashes])
            .write(to: url, options: .atomic)
        shapes = try read("historical_shapes_1877.json", as: Shapes.self)
    }
    // Six decimals are about ten centimetres and keep the package small.
    let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(built.atlas))
    func trimmed(_ value: Any) -> Any {
        if let list = value as? [Any] { return list.map(trimmed) }
        if let map = value as? [String: Any] { return map.mapValues(trimmed) }
        if let number = value as? NSNumber, CFNumberIsFloatType(number) {
            return NSDecimalNumber(string: String(format: "%.6f", number.doubleValue))
        }
        return value
    }
    try JSONSerialization.data(withJSONObject: trimmed(object), options: [.sortedKeys, .withoutEscapingSlashes])
        .write(to: URL(fileURLWithPath: destination), options: .atomic)
}
let packaged = try read(destination, as: CityAtlas.self)
exit(try validate(packaged, atlas, shapes, catalog, metricsFile: args[2]) ? 0 : 1)
