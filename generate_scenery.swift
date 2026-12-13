import CoreGraphics
import Foundation

// Clip the states and colonies of tools/prepare_scenery.py to land the game does not already play.
// Run from the project root; writes scenery_1877.json.

typealias Rings = [[[Double]]]
struct Entry: Codable { let name: String; let group: String; let approximate: Bool; var rings: Rings; var label: [Double]?; var color: String?; var owner: String? = nil }
struct Atlas: Decodable {
    struct Area: Decodable { let id: String; let power: String }
    let regions: [Area]
    let groups: [Group]
    struct Group: Decodable { let area: Area }
}
struct Scenario: Decodable { struct Power: Decodable { let id: String; let atlasColor: String? }; let powers: [Power] }
struct Shapes: Decodable { let regions: [String: Rings] }

func path(_ rings: Rings) -> CGPath {
    let result = CGMutablePath()
    for ring in rings where ring.count >= 3 {
        result.addLines(between: ring.map { CGPoint(x: $0[0], y: $0[1]) })
        result.closeSubpath()
    }
    return result
}

func rings(_ path: CGPath) -> Rings {
    var result: Rings = [], current: [[Double]] = []
    func finish() {
        if current.count >= 3 { result.append(current) }
        current = []
    }
    path.applyWithBlock { pointer in
        let element = pointer.pointee
        if element.type == .moveToPoint { finish() }
        if element.type == .closeSubpath { finish() } else {
            let p = element.points[0]
            current.append([(Double(p.x) * 10_000).rounded() / 10_000, (Double(p.y) * 10_000).rounded() / 10_000])
        }
    }
    finish()
    return result
}

func area(_ ring: [[Double]]) -> Double {
    zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { $0 + $1.0[0] * $1.1[1] - $1.0[1] * $1.1[0] } / 2
}

// A label point well inside the largest piece.
func anchor(_ shape: CGPath, _ ring: [[Double]]) -> [Double] {
    let box = path([ring]).boundingBoxOfPath
    let edges = Array(zip(ring, ring.dropFirst() + ring.prefix(1)))
    var best: (Double, [Double]) = (-1.0, [Double(box.midX), Double(box.midY)])
    for i in 1..<24 {
        for j in 1..<24 {
            let p = CGPoint(x: box.minX + box.width * Double(i) / 24, y: box.minY + box.height * Double(j) / 24)
            guard shape.contains(p) else { continue }
            let clearance = edges.reduce(Double.infinity) { nearest, edge in
                let ax = edge.0[0], ay = edge.0[1], dx = edge.1[0] - ax, dy = edge.1[1] - ay
                let d = dx * dx + dy * dy
                let t = d > 0 ? max(0, min(1, ((p.x - ax) * dx + (p.y - ay) * dy) / d)) : 0
                return min(nearest, hypot(p.x - ax - t * dx, p.y - ay - t * dy))
            }
            if clearance > best.0 { best = (clearance, [Double(p.x), Double(p.y)]) }
        }
    }
    return best.1
}

func read<T: Decodable>(_ file: String, as type: T.Type) throws -> T {
    try JSONDecoder().decode(type, from: Data(contentsOf: URL(fileURLWithPath: file)))
}

let land = path(try read("land_1877.json", as: [[[Double]]].self))
let played = try read("historical_shapes_1877.json", as: Shapes.self).regions.values
var taken = played.map(path)
var output: [Entry] = []
for var entry in try read("tools/geo_cache/scenery_raw.json", as: [Entry].self) {
    var shape = path(entry.rings).intersection(land, using: .winding)
    for other in taken where other.boundingBoxOfPath.intersects(shape.boundingBoxOfPath) {
        shape = shape.subtracting(other, using: .winding)
    }
    // Slivers along already-played borders are survey noise.
    entry.rings = rings(shape).filter { ring in
        let box = path([ring]).boundingBoxOfPath
        let perimeter = zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0.0) { $0 + hypot($1.1[0] - $1.0[0], $1.1[1] - $1.0[1]) }
        return abs(area(ring)) > max(0.02, perimeter * 0.03) || (box.width < 1 && abs(area(ring)) > 0.01)
    }
    guard let largest = entry.rings.max(by: { abs(area($0)) < abs(area($1)) }) else {
        print("Nothing left of \(entry.name)")
        continue
    }
    entry.label = anchor(path(entry.rings), largest)
    taken.append(shape)
    output.append(entry)
}
// Land that no state covers but that sits inside one power's frontier takes that power's colour.
let atlas = try read("historical_geography_1877.json", as: Atlas.self)
var powerOf: [String: String] = [:]
for region in atlas.regions { powerOf[region.id] = region.power }
for group in atlas.groups { powerOf[group.area.id] = group.area.power }
let colors = Dictionary(uniqueKeysWithValues: try read("scenario_1877.json", as: Scenario.self).powers.compactMap { p in p.atlasColor.map { (p.id, $0) } })
let regionPaths = try read("historical_shapes_1877.json", as: Shapes.self).regions.compactMap { key, rings in
    powerOf[key].map { ($0, path(rings), path(rings).boundingBoxOfPath) }
}
var leftover = land
for other in taken { leftover = leftover.subtracting(other, using: .winding) }
for ring in rings(leftover) where area(ring) > 0.5 && area(ring) < 400 {
    var votes: [String: Int] = [:]
    let sign: Double = area(ring) > 0 ? 1 : -1
    for (index, vertex) in ring.enumerated() {
        let next = ring[(index + 1) % ring.count], previous = ring[(index + ring.count - 1) % ring.count]
        let dx = next[0] - previous[0], dy = next[1] - previous[1], length = max(1e-9, hypot(dx, dy))
        // Outward normal of a counter-clockwise ring points to the right of travel.
        let probe = CGPoint(x: vertex[0] + sign * dy / length * 0.15, y: vertex[1] - sign * dx / length * 0.15)
        if let owner = regionPaths.first(where: { $0.2.contains(probe) && $0.1.contains(probe) })?.0 { votes[owner, default: 0] += 1 }
    }
    guard let (power, count) = votes.max(by: { $0.value < $1.value }), Double(count) > 0.6 * Double(ring.count),
          let color = colors[power] else { continue }
    var filler = Entry(name: "", group: "", approximate: false, rings: [ring], label: nil, color: color, owner: power)
    filler.rings = [ring]
    output.append(filler)
    print("Filled \(Int(area(ring))) square degrees as \(power)")
}
try JSONEncoder().encode(output).write(to: URL(fileURLWithPath: "scenery_1877.json"))
print("\(output.count) scenery territories")
