import CoreGraphics
import Foundation

/// Deniz haritası: kara poligonları 0,25°'lik bir ızgaraya çizilir, kalan hücreler denizdir.
/// Buradan hangi şehrin kıyıda olduğu, hangi denize açıldığı ve iki liman arasındaki deniz yolu çıkar.
/// İstanbul ve Çanakkale boğazları, Kerç, Cebelitarık ve Süveyş Kanalı (1869) elle açılır:
/// ızgara bu dar geçitleri kara sanabilir.
final class SeaChart: @unchecked Sendable {
    struct Voyage {
        /// Harita noktaları: kalkış şehri → deniz yolu → varış şehri.
        let points: [CGPoint]
        let kilometers: Double
    }

    static let cellsPerDegree = 4
    static let width = 360 * cellsPerDegree
    static let height = 180 * cellsPerDegree
    /// Bu kadar hücreden küçük su (göl, kapalı lagün) gemiye açık sayılmaz.
    static let minimumSeaCells = 200
    /// Şehir merkezinin kıyı çizgisine en çok bu kadar uzak olduğu şehirler kıyı şehridir.
    static let coastKilometers = 16.0
    /// Denize nehir ağzı veya körfezle bağlanan tarihî limanlar (merkezleri kıyıdan biraz içeride).
    static let riverPorts: Set<String> = ["city-0089", "city-0059", "city-0169", "reference-city-aden", "city-0133",
                                          "city-0134", "city-0172", "city-0128", "city-0094", "city-1422", "city-0009"]

    /// Her hücrenin deniz numarası; 0 kara veya küçük göl.
    private let body: [Int32]
    /// Kıyı şehri → limanın açıldığı deniz hücresi.
    let portCells: [String: Int]
    private let lock = NSLock()
    private var voyages: [String: Voyage?] = [:]

    static let shared: SeaChart? = {
        guard let url = Bundle.module.url(forResource: "historical_shapes_1877", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let geometry = try? JSONDecoder().decode(HistoricalAtlas.Geometry.self, from: data) else { return nil }
        return SeaChart(shoreline: geometry.shoreline, cities: HistoricalCityAtlas.bundled?.cities ?? [])
    }()

    static let straits: [[(Double, Double)]] = [
        [(28.95, 40.98), (29.02, 41.06), (29.06, 41.14), (29.12, 41.22), (29.16, 41.32)],   // İstanbul Boğazı
        [(26.10, 40.00), (26.38, 40.18), (26.62, 40.38), (26.85, 40.46), (27.05, 40.52)],   // Çanakkale Boğazı
        [(36.62, 45.05), (36.58, 45.25), (36.55, 45.45), (36.60, 45.60)],                    // Kerç
        [(-6.40, 35.92), (-5.80, 35.96), (-5.30, 36.02), (-4.90, 36.10)],                    // Cebelitarık
        [(32.32, 31.35), (32.30, 30.90), (32.30, 30.55), (32.45, 30.25), (32.56, 29.95), (32.55, 29.75)], // Süveyş
        [(32.56, 29.90), (32.75, 29.45), (33.15, 28.80), (33.60, 28.10), (34.10, 27.50)],    // Süveyş Körfezi
        [(42.20, 14.30), (42.60, 13.80), (43.00, 13.20), (43.40, 12.60), (43.80, 12.30), (44.30, 12.00)], // Bab-ül Mendep
        [(55.40, 26.30), (56.10, 26.65), (56.50, 26.40), (56.80, 25.90), (57.30, 25.40)],     // Hürmüz
        [(26.60, 40.40), (27.20, 40.55), (27.80, 40.72), (28.40, 40.88), (29.00, 40.98)]      // Marmara
    ]

    init(shoreline: [[[Double]]], cities: [HistoricalCityAtlas.City]) {
        let width = Self.width, height = Self.height, scale = Double(Self.cellsPerDegree)
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            context.setShouldAntialias(false)
            context.setFillColor(gray: 1, alpha: 1)
            // Kıyı halkaları: kıtalar ve adalar; içteki göller (Hazar dâhil) çift-tek kuralıyla delik kalır.
            let path = CGMutablePath()
            for ring in shoreline where ring.count > 2 {
                path.addLines(between: ring.map { CGPoint(x: ($0[0] + 180) * scale, y: ($0[1] + 90) * scale) })
                path.closeSubpath()
            }
            context.addPath(path)
            context.fillPath(using: .evenOdd)
            context.setStrokeColor(gray: 0, alpha: 1)
            context.setLineWidth(2)
            for strait in Self.straits {
                context.addLines(between: strait.map { CGPoint(x: ($0.0 + 180) * scale, y: ($0.1 + 90) * scale) })
                context.strokePath()
            }
        }
        // Bitmap belleğinde ilk satır en üst (kuzey) satırdır; ızgarada satır 0 en güney olsun.
        var water = [Bool](repeating: false, count: width * height)
        for row in 0..<height {
            let source = (height - 1 - row) * width
            for column in 0..<width { water[row * width + column] = pixels[source + column] < 128 }
        }
        // 8 komşulu taşma ile denizleri numarala; küçük sular gemiye kapalı.
        var labels = [Int32](repeating: 0, count: width * height)
        var next: Int32 = 1
        var stack: [Int] = []
        for start in 0..<(width * height) where water[start] && labels[start] == 0 {
            var members: [Int] = []
            labels[start] = next
            stack.append(start)
            while let cell = stack.popLast() {
                members.append(cell)
                let x = cell % width, y = cell / width
                for dy in -1...1 {
                    let ny = y + dy
                    guard ny >= 0, ny < height else { continue }
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let nx = (x + dx + width) % width
                        let neighbor = ny * width + nx
                        if water[neighbor] && labels[neighbor] == 0 {
                            labels[neighbor] = next
                            stack.append(neighbor)
                        }
                    }
                }
            }
            if members.count < Self.minimumSeaCells {
                for cell in members { labels[cell] = -1 }
            } else {
                next += 1
            }
        }
        for index in labels.indices where labels[index] < 0 { labels[index] = 0 }
        body = labels

        // Kıyı şehri: şehrin kendisi (merkez noktası) kıyı çizgisine `coastKilometers` km'den yakın olmalı.
        // Şehir bölgesinin bir ucunun denize değmesi yetmez. Tarihî nehir/körfez limanları ayrıca sayılır.
        var shore: [Int: [(Double, Double)]] = [:]
        func bucket(_ lon: Double, _ lat: Double) -> Int { Int(floor(lat + 90)) * 400 + Int(floor(lon + 180)) }
        for ring in shoreline where ring.count > 2 {
            for point in ring { shore[bucket(point[0], point[1]), default: []].append((point[0], point[1])) }
        }
        var ports: [String: Int] = [:]
        for city in cities {
            let lon = city.selection[0], lat = city.selection[1]
            var nearest = Double.infinity
            for dy in -1...1 {
                for dx in -1...1 {
                    for point in shore[bucket(lon + Double(dx), lat + Double(dy))] ?? [] {
                        nearest = min(nearest, Self.kilometers((lon, lat), point))
                    }
                }
            }
            guard nearest <= Self.coastKilometers || Self.riverPorts.contains(city.id) else { continue }
            // Limanın açıldığı deniz hücresi: şehre en yakın gemiye açık su (en çok ~1°).
            let cx = Int(((lon + 180) * scale).rounded(.down)), cy = Int(((lat + 90) * scale).rounded(.down))
            var best: (cell: Int, distance: Double)?
            for dy in -4...4 {
                for dx in -4...4 {
                    let nx = (cx + dx + width) % width, ny = cy + dy
                    guard ny >= 0, ny < height else { continue }
                    let cell = ny * width + nx
                    guard labels[cell] > 0 else { continue }
                    let distance = Self.kilometers((lon, lat), Self.center(cell))
                    if best == nil || distance < best!.distance { best = (cell, distance) }
                }
            }
            if let best { ports[city.id] = best.cell }
        }
        portCells = ports
    }

    func isCoastal(_ city: String) -> Bool { portCells[city] != nil }

    /// Teşhis: denizler renkli, kara siyah (kuzey yukarıda), `region` derece cinsinden.
    func debugPixels(lon: ClosedRange<Double>, lat: ClosedRange<Double>) -> (width: Int, height: Int, rgb: [UInt8]) {
        let scale = Double(Self.cellsPerDegree)
        let x0 = Int((lon.lowerBound + 180) * scale), x1 = Int((lon.upperBound + 180) * scale)
        let y0 = Int((lat.lowerBound + 90) * scale), y1 = Int((lat.upperBound + 90) * scale)
        var rgb: [UInt8] = []
        for y in stride(from: y1 - 1, through: y0, by: -1) {
            for x in x0..<x1 {
                let id = body[y * Self.width + x]
                if id == 0 { rgb += [20, 20, 20] } else {
                    let h = UInt32(bitPattern: id) &* 2654435761
                    rgb += [UInt8(80 + h % 170), UInt8(80 + (h >> 8) % 170), UInt8(80 + (h >> 16) % 170)]
                }
            }
        }
        return (x1 - x0, y1 - y0, rgb)
    }

    /// İki kıyı şehri aynı denize mi açılıyor?
    func sameSea(_ first: String, _ second: String) -> Bool {
        guard let a = portCells[first], let b = portCells[second] else { return false }
        return body[a] == body[b]
    }

    func voyage(from origin: String, to target: String) -> Voyage? {
        let key = "\(origin)>\(target)"
        lock.lock()
        if let cached = voyages[key] { lock.unlock(); return cached }
        lock.unlock()
        let found = computeVoyage(from: origin, to: target)
        lock.lock()
        voyages[key] = found
        lock.unlock()
        return found
    }

    private static func center(_ cell: Int) -> (lon: Double, lat: Double) {
        let scale = Double(cellsPerDegree)
        return ((Double(cell % width) + 0.5) / scale - 180, (Double(cell / width) + 0.5) / scale - 90)
    }

    private static func kilometers(_ a: (lon: Double, lat: Double), _ b: (lon: Double, lat: Double)) -> Double {
        let latitude = (a.lat + b.lat) / 2 * .pi / 180
        return hypot((a.lon - b.lon) * 111.32 * cos(latitude), (a.lat - b.lat) * 110.57)
    }

    private func computeVoyage(from origin: String, to target: String) -> Voyage? {
        guard origin != target, let start = portCells[origin], let goal = portCells[target], body[start] == body[goal],
              let from = HistoricalCityAtlas.citiesByID[origin], let to = HistoricalCityAtlas.citiesByID[target] else { return nil }
        let width = Self.width, height = Self.height
        let goalCenter = Self.center(goal)
        var cost = [Double](repeating: .infinity, count: width * height)
        var previous = [Int32](repeating: -1, count: width * height)
        var heap = MinHeap()
        cost[start] = 0
        heap.push(Self.kilometers(Self.center(start), goalCenter), start)
        while let (_, cell) = heap.pop() {
            if cell == goal { break }
            let here = Self.center(cell), x = cell % width, y = cell / width
            for dy in -1...1 {
                let ny = y + dy
                guard ny >= 0, ny < height else { continue }
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let neighbor = ny * width + (x + dx + width) % width
                    guard body[neighbor] > 0 else { continue }
                    let there = Self.center(neighbor)
                    // Kıyıya yapışmamak için karaya komşu hücreler biraz pahalı.
                    let step = Self.kilometers(here, there) * (touchesLand(neighbor) ? 1.25 : 1)
                    let total = cost[cell] + step
                    if total < cost[neighbor] {
                        cost[neighbor] = total
                        previous[neighbor] = Int32(cell)
                        heap.push(total + Self.kilometers(there, goalCenter), neighbor)
                    }
                }
            }
        }
        guard cost[goal].isFinite else { return nil }
        var cells = [goal]
        while let last = cells.last, last != start, previous[last] >= 0 { cells.append(Int(previous[last])) }
        cells.reverse()
        // Görüş hattı sadeleştirme: düz çizgi denizden gittiği sürece ara noktaları atla.
        var kept = [cells[0]]
        var index = 0
        while index < cells.count - 1 {
            var reach = index + 1
            for candidate in stride(from: cells.count - 1, to: index + 1, by: -1) where clearLine(cells[index], cells[candidate]) {
                reach = candidate
                break
            }
            kept.append(cells[reach])
            index = reach
        }
        let sea = kept.map { cell -> CGPoint in
            let center = Self.center(cell)
            return MapProjection.point(longitude: center.lon, latitude: center.lat)
        }
        let points = [from.selectionPoint] + sea + [to.selectionPoint]
        var kilometers = 0.0
        for (a, b) in zip(points, points.dropFirst()) {
            kilometers += Self.kilometers((Double(a.x) / 4, Double(a.y) / 4), (Double(b.x) / 4, Double(b.y) / 4))
        }
        return Voyage(points: points, kilometers: kilometers)
    }

    private func touchesLand(_ cell: Int) -> Bool {
        let x = cell % Self.width, y = cell / Self.width
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let ny = y + dy
            guard ny >= 0, ny < Self.height else { continue }
            if body[ny * Self.width + (x + dx + Self.width) % Self.width] == 0 { return true }
        }
        return false
    }

    private func clearLine(_ a: Int, _ b: Int) -> Bool {
        let ax = Double(a % Self.width), ay = Double(a / Self.width)
        let bx = Double(b % Self.width), by = Double(b / Self.width)
        guard abs(ax - bx) < Double(Self.width) / 2 else { return false }
        let steps = max(1, Int(ceil(max(abs(bx - ax), abs(by - ay)) * 2)))
        for step in 0...steps {
            let t = Double(step) / Double(steps)
            let cell = Int((ay + (by - ay) * t).rounded()) * Self.width + Int((ax + (bx - ax) * t).rounded())
            guard body.indices.contains(cell), body[cell] > 0 else { return false }
        }
        return true
    }
}

/// A* için küçük ikili yığın.
private struct MinHeap {
    private var items: [(Double, Int)] = []

    mutating func push(_ priority: Double, _ value: Int) {
        items.append((priority, value))
        var child = items.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard items[child].0 < items[parent].0 else { break }
            items.swapAt(child, parent)
            child = parent
        }
    }

    mutating func pop() -> (Double, Int)? {
        guard !items.isEmpty else { return nil }
        items.swapAt(0, items.count - 1)
        let top = items.removeLast()
        var parent = 0
        while true {
            let left = parent * 2 + 1, right = left + 1
            var smallest = parent
            if left < items.count && items[left].0 < items[smallest].0 { smallest = left }
            if right < items.count && items[right].0 < items[smallest].0 { smallest = right }
            guard smallest != parent else { break }
            items.swapAt(parent, smallest)
            parent = smallest
        }
        return top
    }
}
