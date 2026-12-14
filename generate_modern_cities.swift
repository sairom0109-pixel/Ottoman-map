// 2026 şehir bölgeleri: Natural Earth 1:10m il/eyalet sınırlarından üretilir.
// Kullanım (proje kökünde):  swiftc -O generate_modern_cities.swift -o /tmp/genmodern && /tmp/genmodern
// Girdi: tools/geo_cache/ne_10m_admin_1_states_provinces.geojson, map_data.json
// Çıktı: modern_city_regions_2026.json (HistoricalCityAtlas ile aynı biçim)
//
// Kural: Türkiye'nin 81 ili olduğu gibi kalır. Diğer ülkelerde `mergeArea` km²'den küçük birimler en uzun
// ortak sınırı paylaştıkları komşularıyla birleşir ve ülke başına √alan / `capDivisor` kadar şehir kalır.
// Şehir halkaları oyundaki ülke şekline kırpılır; şehirler arası çizgiler iki şehrin ortak kenarlarından çıkar.
import CoreGraphics
import Foundation

let mergeArea = 15_000.0
let capDivisor = 26.0
let fullCountries: Set<String> = ["TUR"]
let maxPerCountry = 60
let uninhabited: Set<String> = ["ATA", "KAS", "HMD", "UMI", "IOT", "SGS", "ATF"]

typealias Ring = [[Double]]

struct Unit {
    let code: String
    var name: String
    var rings: [Ring]
    var area: Double
    let label: [Double]
    var members: [Int]
}

func ringArea(_ ring: Ring) -> Double {
    guard ring.count > 2 else { return 0 }
    let lat = ring.reduce(0) { $0 + $1[1] } / Double(ring.count)
    var twice = 0.0
    for i in ring.indices {
        let a = ring[i], b = ring[(i + 1) % ring.count]
        twice += a[0] * b[1] - b[0] * a[1]
    }
    return abs(twice) / 2 * cos(lat * .pi / 180) * 111.32 * 110.57
}

func path(_ rings: [Ring]) -> CGPath {
    let path = CGMutablePath()
    for ring in rings where ring.count > 2 {
        path.addLines(between: ring.map { CGPoint(x: $0[0], y: $0[1]) })
        path.closeSubpath()
    }
    return path
}

func rings(of path: CGPath) -> [Ring] {
    var result: [Ring] = []
    var current: Ring = []
    path.applyWithBlock { element in
        let e = element.pointee
        switch e.type {
        case .moveToPoint:
            if current.count > 2 { result.append(current) }
            current = [[Double(e.points[0].x), Double(e.points[0].y)]]
        case .addLineToPoint: current.append([Double(e.points[0].x), Double(e.points[0].y)])
        case .addQuadCurveToPoint: current.append([Double(e.points[1].x), Double(e.points[1].y)])
        case .addCurveToPoint: current.append([Double(e.points[2].x), Double(e.points[2].y)])
        case .closeSubpath:
            if current.count > 2 { result.append(current) }
            current = []
        @unknown default: break
        }
    }
    if current.count > 2 { result.append(current) }
    return result
}

func polylines(of path: CGPath) -> [Ring] {
    var result: [Ring] = []
    var current: Ring = []
    path.applyWithBlock { element in
        let e = element.pointee
        switch e.type {
        case .moveToPoint:
            if current.count > 1 { result.append(current) }
            current = [[Double(e.points[0].x), Double(e.points[0].y)]]
        case .addLineToPoint: current.append([Double(e.points[0].x), Double(e.points[0].y)])
        case .addQuadCurveToPoint: current.append([Double(e.points[1].x), Double(e.points[1].y)])
        case .addCurveToPoint: current.append([Double(e.points[2].x), Double(e.points[2].y)])
        case .closeSubpath:
            // Kapatma yalnız gerçekten kısaysa (iç içe şehir halkası); uzun düz kapatma parçası çizgi değildir.
            if current.count > 1, let first = current.first, let last = current.last {
                if hypot(first[0] - last[0], first[1] - last[1]) < 0.05 { current.append(first) }
                result.append(current)
            }
            current = []
        @unknown default: break
        }
    }
    if current.count > 1 { result.append(current) }
    return result
}

/// Douglas–Peucker sadeleştirme (derece cinsinden tolerans).
func simplify(_ points: Ring, tolerance: Double) -> Ring {
    guard points.count > 3 else { return points }
    var keep = [Bool](repeating: false, count: points.count)
    keep[0] = true; keep[points.count - 1] = true
    var stack = [(0, points.count - 1)]
    while let (start, end) = stack.popLast() {
        guard end > start + 1 else { continue }
        let a = points[start], b = points[end]
        let dx = b[0] - a[0], dy = b[1] - a[1]
        let length = max(1e-12, dx * dx + dy * dy)
        var best = -1.0, index = start
        for i in (start + 1)..<end {
            let p = points[i]
            let t = max(0, min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / length))
            let distance = hypot(p[0] - (a[0] + t * dx), p[1] - (a[1] + t * dy))
            if distance > best { best = distance; index = i }
        }
        if best > tolerance {
            keep[index] = true
            stack.append((start, index)); stack.append((index, end))
        }
    }
    return points.indices.filter { keep[$0] }.map { points[$0] }
}

func round5(_ v: Double) -> Double { (v * 100_000).rounded() / 100_000 }

// MARK: Girdiler

let geo = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "tools/geo_cache/ne_10m_admin_1_states_provinces.geojson"))) as! [String: Any]
let features = geo["features"] as! [[String: Any]]
let mapRegions = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "map_data.json"))) as! [[String: Any]]

struct Country { let key: String; let name: String; let outline: CGPath; let bounds: CGRect; let rings: [Ring] }
var countries: [Country] = []
for region in mapRegions {
    let id = region["id"] as! Int
    let name = region["name"] as! String
    var code = region["code"] as? String
    if code == "AUS" && name != "Australia" { code = nil }
    if let code, uninhabited.contains(code) { continue }
    if name.contains("Ice Field") { continue }
    let key = code ?? "region-\(id)"
    let polygons = region["polygons"] as! [[[[Double]]]]
    let rs = polygons.flatMap { $0 }
    let outline = path(rs)
    countries.append(Country(key: key, name: name, outline: outline, bounds: outline.boundingBoxOfPath, rings: rs))
}
print("Ülke:", countries.count)

func country(containing point: CGPoint) -> Int? {
    countries.indices.first { countries[$0].bounds.contains(point) && countries[$0].outline.contains(point, using: .evenOdd) }
}

var unitsByCountry: [Int: [Unit]] = [:]
var keyCounter = 0
for feature in features {
    let props = feature["properties"] as! [String: Any]
    let geometry = feature["geometry"] as! [String: Any]
    let type = geometry["type"] as! String
    let coords = geometry["coordinates"]!
    let polygons: [[Ring]] = type == "MultiPolygon" ? (coords as! [[[[Double]]]]) : [coords as! [[[Double]]]]
    let rs = polygons.flatMap { $0 }
    let area = polygons.reduce(0) { $0 + ringArea($1[0]) - $1.dropFirst().reduce(0) { $0 + ringArea($1) } }
    let largest = polygons.max { ringArea($0[0]) < ringArea($1[0]) }!
    var label = [(props["longitude"] as? Double) ?? 0, (props["latitude"] as? Double) ?? 0]
    if !path(largest).contains(CGPoint(x: label[0], y: label[1]), using: .evenOdd) {
        let ring = largest[0]
        label = [ring.reduce(0) { $0 + $1[0] } / Double(ring.count), ring.reduce(0) { $0 + $1[1] } / Double(ring.count)]
    }
    // Birimi, iç noktasını içeren oyun ülkesine bağla (kodlar farklı olsa da).
    var owner = country(containing: CGPoint(x: label[0], y: label[1]))
    if owner == nil {
        let a3 = props["adm0_a3"] as? String
        owner = countries.firstIndex { $0.key == a3 }
    }
    guard let owner else { continue }
    var name = (props["name_tr"] as? String) ?? ""
    if name.isEmpty { name = (props["name"] as? String) ?? "Bölge" }
    let code = (props["adm1_code"] as? String) ?? "u\(keyCounter)"
    keyCounter += 1
    unitsByCountry[owner, default: []].append(Unit(code: code, name: name, rings: rs, area: max(1, area), label: label, members: []))
}

// MARK: Komşuluk (ortak kenar) ve birleştirme

func snap(_ p: [Double]) -> Int64 { Int64((p[0] * 10_000).rounded()) &* 4_000_000 &+ Int64((p[1] * 10_000).rounded()) }
func edgeKey(_ a: Int64, _ b: Int64) -> (Int64, Int64) { a < b ? (a, b) : (b, a) }
struct EdgeKey: Hashable { let a: Int64; let b: Int64 }

struct City {
    let id: String
    let name: String
    let province: String
    let center: [Double]
    let selection: [Double]
    let zoom: Double
    let source: String
    let method: String
    let rings: [Ring]
}
var cities: [City] = []
var linesByProvince: [String: [Ring]] = [:]
var lineCities: [String: [[String]]] = [:]

for countryIndex in countries.indices.sorted(by: { countries[$0].key < countries[$1].key }) {
    let country = countries[countryIndex]
    var units = unitsByCountry[countryIndex] ?? []
    if units.isEmpty {
        // İl verisi olmayan ülke: tek şehir, ülkenin kendisi.
        let largest = country.rings.max { ringArea($0) < ringArea($1) } ?? []
        guard !largest.isEmpty else { continue }
        let c = [largest.reduce(0) { $0 + $1[0] } / Double(largest.count), largest.reduce(0) { $0 + $1[1] } / Double(largest.count)]
        units = [Unit(code: "\(country.key)-0", name: country.name, rings: country.rings, area: country.rings.reduce(0) { $0 + ringArea($1) },
                      label: c, members: [])]
    }
    // Kenar → birimler
    var edgeOwners: [EdgeKey: [Int]] = [:]
    for (index, unit) in units.enumerated() {
        for ring in unit.rings where ring.count > 1 {
            for i in ring.indices {
                let a = snap(ring[i]), b = snap(ring[(i + 1) % ring.count])
                guard a != b else { continue }
                let k = edgeKey(a, b)
                edgeOwners[EdgeKey(a: k.0, b: k.1), default: []].append(index)
            }
        }
    }
    // Birleştirme: union-find
    var parent = Array(units.indices)
    func find(_ x: Int) -> Int { var x = x; while parent[x] != x { parent[x] = parent[parent[x]]; x = parent[x] }; return x }
    var groupArea = units.map(\.area)
    var shared: [Int: [Int: Int]] = [:]
    for owners in edgeOwners.values where owners.count >= 2 {
        let a = owners[0], b = owners[1]
        guard a != b else { continue }
        shared[a, default: [:]][b, default: 0] += 1
        shared[b, default: [:]][a, default: 0] += 1
    }
    let total = units.reduce(0) { $0 + $1.area }
    let full = fullCountries.contains(country.key)
    let cap = full ? units.count : max(1, min(maxPerCountry, Int((sqrt(total) / capDivisor).rounded())))
    let threshold = full ? 0 : mergeArea
    var groups = units.count
    while groups > 1 {
        let roots = Set(units.indices.map(find))
        guard let smallest = roots.min(by: { groupArea[$0] < groupArea[$1] }) else { break }
        guard groupArea[smallest] < threshold || groups > cap else { break }
        // Komşu gruplar ve ortak kenar uzunluğu
        var neighbors: [Int: Int] = [:]
        for member in units.indices where find(member) == smallest {
            for (other, count) in shared[member] ?? [:] where find(other) != smallest { neighbors[find(other), default: 0] += count }
        }
        let target: Int
        if let best = neighbors.max(by: { ($0.value, -groupArea[$0.key]) < ($1.value, -groupArea[$1.key]) })?.key {
            target = best
        } else {
            // Ada: en yakın grup
            let here = units[smallest].label
            target = roots.filter { $0 != smallest }.min { a, b in
                hypot(units[a].label[0] - here[0], units[a].label[1] - here[1]) < hypot(units[b].label[0] - here[0], units[b].label[1] - here[1])
            }!
        }
        let (big, small) = groupArea[target] >= groupArea[smallest] ? (target, smallest) : (smallest, target)
        parent[small] = big
        groupArea[big] += groupArea[small]
        groups -= 1
    }
    // Şehirleri oluştur
    let roots = Array(Set(units.indices.map(find))).sorted { units[$0].code < units[$1].code }
    var cityOf: [Int: String] = [:]
    var made: [String: Int] = [:]
    for root in roots {
        let members = units.indices.filter { find($0) == root }
        let primary = members.max { units[$0].area < units[$1].area }!
        let id = "m-" + units[primary].code.replacingOccurrences(of: " ", with: "")
        for member in members { cityOf[member] = id }
        let raw = path(members.flatMap { units[$0].rings })
        let clipped = units.count == 1 ? country.outline : raw.intersection(country.outline, using: .evenOdd)
        var cityRings = rings(of: clipped).map { simplify($0, tolerance: 0.02) }.filter { $0.count > 3 && ringArea($0) > 3 }
        if cityRings.isEmpty { cityRings = rings(of: raw).map { simplify($0, tolerance: 0.02) }.filter { $0.count > 3 } }
        guard !cityRings.isEmpty else { continue }
        let cityPath = path(cityRings)
        var label = units[primary].label
        if !cityPath.contains(CGPoint(x: label[0], y: label[1]), using: .evenOdd) {
            let ring = cityRings.max { ringArea($0) < ringArea($1) }!
            var found: [Double]?
            let box = path([ring]).boundingBoxOfPath
            outer: for step in 1...12 {
                for x in 0...step { for y in 0...step {
                    let p = CGPoint(x: box.minX + box.width * Double(x) / Double(step), y: box.minY + box.height * Double(y) / Double(step))
                    if cityPath.contains(p, using: .evenOdd) { found = [p.x, p.y]; break outer }
                } }
            }
            label = found ?? ring[0]
        }
        let area = members.reduce(0) { $0 + units[$1].area }
        let zoom = area > 150_000 ? 4.0 : area > 50_000 ? 5.0 : area > 15_000 ? 6.0 : 7.0
        made[id] = cities.count
        cities.append(City(id: id, name: units[primary].name, province: country.key,
                           center: label.map(round5), selection: label.map(round5), zoom: zoom,
                           source: "ne_admin1", method: members.count > 1 ? "natural-earth-admin1-merged" : "natural-earth-admin1",
                           rings: cityRings.map { $0.map { $0.map(round5) } }))
    }
    // Şehirler arası çizgiler: iki farklı şehrin ortak kenarları zincirlenir.
    var pairEdges: [[String]: [(Int64, Int64, [Double], [Double])]] = [:]
    var coords: [Int64: [Double]] = [:]
    for (index, unit) in units.enumerated() {
        for ring in unit.rings { for p in ring { coords[snap(p)] = p } }
        _ = index
    }
    for (edge, owners) in edgeOwners where owners.count >= 2 {
        guard let a = cityOf[owners[0]], let b = cityOf[owners[1]], a != b, let pa = coords[edge.a], let pb = coords[edge.b] else { continue }
        pairEdges[[a, b].sorted(), default: []].append((edge.a, edge.b, pa, pb))
    }
    for pair in pairEdges.keys.sorted(by: { $0.lexicographicallyPrecedes($1) }) {
        // Zincirle
        var adjacency: [Int64: [Int64]] = [:]
        for (a, b, _, _) in pairEdges[pair]! { adjacency[a, default: []].append(b); adjacency[b, default: []].append(a) }
        var used = Set<EdgeKey>()
        var chains: [Ring] = []
        let starts = adjacency.keys.sorted { (adjacency[$0]!.count == 1 ? 0 : 1, $0) < (adjacency[$1]!.count == 1 ? 0 : 1, $1) }
        for start in starts {
            for next in adjacency[start]! {
                let k = edgeKey(start, next)
                guard !used.contains(EdgeKey(a: k.0, b: k.1)) else { continue }
                var chain = [start, next]
                used.insert(EdgeKey(a: k.0, b: k.1))
                var current = next, previous = start
                while let step = adjacency[current]?.first(where: { candidate in
                    let e = edgeKey(current, candidate)
                    return candidate != previous && !used.contains(EdgeKey(a: e.0, b: e.1))
                }) ?? adjacency[current]?.first(where: { candidate in
                    let e = edgeKey(current, candidate)
                    return !used.contains(EdgeKey(a: e.0, b: e.1))
                }) {
                    let e = edgeKey(current, step)
                    used.insert(EdgeKey(a: e.0, b: e.1))
                    chain.append(step)
                    previous = current; current = step
                }
                chains.append(chain.compactMap { coords[$0] })
            }
        }
        // Ülke şeklinin içinde kalan kısım (kıyıdan denize taşmasın), sadeleştirilmiş.
        var pieces: [Ring] = []
        for chain in chains where chain.count > 1 {
            var run: Ring = []
            for (p, q) in zip(chain, chain.dropFirst()) {
                let mid = CGPoint(x: (p[0] + q[0]) / 2, y: (p[1] + q[1]) / 2)
                if country.outline.contains(mid, using: .evenOdd) {
                    if run.isEmpty { run = [p] }
                    run.append(q)
                } else if run.count > 1 {
                    pieces.append(run); run = []
                } else { run = [] }
            }
            if run.count > 1 { pieces.append(run) }
        }
        for line in pieces {
            let simple = simplify(line, tolerance: 0.014).map { $0.map(round5) }
            guard simple.count > 1 else { continue }
            linesByProvince[country.key, default: []].append(simple)
            lineCities[country.key, default: []].append(pair)
        }
    }
}

print("Şehir:", cities.count)
var counts: [String: Int] = [:]
for city in cities { counts[city.province, default: 0] += 1 }
for key in ["TUR", "GRC", "RUS", "USA", "DEU", "FRA", "GBR", "IRN", "EGY", "SYR"] { print(key, counts[key] ?? 0) }

let output: [String: Any] = [
    "sources": ["ne_admin1": "Natural Earth 1:10m Admin 1 – States, Provinces (kamu malı), oyun için birleştirildi"],
    "cities": cities.map { city -> [String: Any] in
        ["id": city.id, "name": city.name, "province": city.province, "center": city.center, "selection": city.selection,
         "zoom": city.zoom, "source": city.source, "method": city.method, "rings": city.rings]
    },
    "internalLinesByProvince": linesByProvince,
    "lineCitiesByProvince": lineCities
]
let data = try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys])
try data.write(to: URL(fileURLWithPath: "modern_city_regions_2026.json"))
print("Yazıldı:", data.count / 1024, "KB")
