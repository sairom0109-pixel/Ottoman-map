import CoreGraphics
import Foundation

enum MapBorderGeometry {
    struct Tile {
        let path: CGPath
        let bounds: CGRect
    }

    struct Territory {
        let owner: String
        let outline: CGPath
        let showsBorder: Bool
    }

    struct PoliticalMap {
        let coastline: [Tile]
        let frontiers: [Tile]
        var tiles: [Tile] { coastline + frontiers }
        let merged: [String: CGPath]
    }

    /// Birleşik ülke şekillerini saklar: fetihte yalnız toprağı değişen ülkeler yeniden birleştirilir
    /// (bütün dünyayı her fetihte yeniden birleştirmek saniyeler sürüyordu). Arka plan ve ana iş parçacığı birlikte kullanır.
    final class MergeCache: @unchecked Sendable {
        private let lock = NSLock()
        private var merged: [String: (parts: [CGPath], result: CGPath)] = [:]
        private var filled: [String: (base: CGPath, result: CGPath)] = [:]

        func merged(_ owner: String, parts: [CGPath], make: () -> CGPath) -> CGPath {
            lock.lock()
            let saved = merged[owner]
            lock.unlock()
            if let saved, saved.parts.count == parts.count, zip(saved.parts, parts).allSatisfy({ $0 === $1 }) {
                return saved.result
            }
            let result = make()
            lock.lock()
            merged[owner] = (parts, result)
            lock.unlock()
            return result
        }

        private var landRings: (land: CGPath, rings: [(path: CGPath, bounds: CGRect)])?
        private var landCells: [Int64: CGPath] = [:]
        private var coastTiles: (shore: CGPath, tiles: [Tile])?

        /// Kıyı çizgisinin karoları (kıyı değişmez; her fetihte yeniden kesilmez).
        func coast(for shore: CGPath) -> [Tile] {
            lock.lock()
            let saved = coastTiles
            lock.unlock()
            if let saved, saved.shore === shore { return saved.tiles }
            let tiles = MapBorderGeometry.makeTiles([shore])
            lock.lock()
            coastTiles = (shore, tiles)
            lock.unlock()
            return tiles
        }

        /// Karanın verilen dikdörtgen çevresindeki parçası; 4 birimlik hücrelerde (1 birim pay ile) saklanır.
        /// Bir noktadaki sarım sayısına yalnız o noktayı çevreleyen halkalar katkı verir, bu yüzden sonuç
        /// hücrenin içinde bütün karayla birebir aynıdır. Dikdörtgen hücreye sığmazsa bütün kara döner.
        func land(_ land: CGPath, around rect: CGRect) -> CGPath {
            let size: CGFloat = 4, margin: CGFloat = 1
            let column = Int64(floor(rect.midX / size)), row = Int64(floor(rect.midY / size))
            let cell = CGRect(x: CGFloat(column) * size - margin, y: CGFloat(row) * size - margin,
                              width: size + margin * 2, height: size + margin * 2)
            guard cell.contains(rect) else { return land }
            let key = column << 32 ^ (row & 0xffff_ffff)
            lock.lock()
            if let saved = landCells[key], landRings?.land === land {
                lock.unlock()
                return saved
            }
            if landRings?.land !== land {
                landCells.removeAll()
                landRings = (land, MapBorderGeometry.rings(in: land).map { ring in
                    let path = CGMutablePath()
                    path.addLines(between: ring)
                    path.closeSubpath()
                    return (path as CGPath, path.boundingBoxOfPath)
                })
            }
            let rings = landRings?.rings ?? []
            lock.unlock()
            let local = CGMutablePath()
            for ring in rings where ring.bounds.intersects(cell) { local.addPath(ring.path) }
            let clipped = local.intersection(CGPath(rect: cell, transform: nil), using: .winding)
            lock.lock()
            landCells[key] = clipped
            lock.unlock()
            return clipped
        }

        func filled(_ owner: String, base: CGPath, make: () -> CGPath) -> CGPath {
            lock.lock()
            let saved = filled[owner]
            lock.unlock()
            if let saved, saved.base === base { return saved.result }
            let result = make()
            lock.lock()
            filled[owner] = (base, result)
            lock.unlock()
            return result
        }
    }

    static func politicalMap(_ territories: [Territory], shoreline: CGPath? = nil, cache: MergeCache? = nil) -> PoliticalMap {
        let powers = Dictionary(grouping: territories, by: \.owner)
        var outlines: [CGPath] = []
        var merged: [String: CGPath] = [:]
        for owner in powers.keys.sorted() {
            guard let land = powers[owner], let first = land.first else { continue }
            if land.count == 1 {
                if first.showsBorder { outlines.append(first.outline) }
                continue
            }
            func unite() -> CGPath {
                let united = land.dropFirst().reduce(first.outline) { outline, territory in
                    outline.union(territory.outline, using: .winding)
                }
                // The atlas can leave tiny enclosed slivers when differently sampled parts
                // of the same country meet. Remove the sliver before filling or stroking.
                // (Only this owner's land decides which pockets are claimed by others, so the
                // cached result stays exact while this owner's land is unchanged.)
                return shoreline.map {
                    removingInlandPinholes(from: united, land: $0, otherTerritories: territories, owner: owner, cache: cache)
                } ?? united
            }
            let outline = cache?.merged(owner, parts: land.map(\.outline), make: unite) ?? unite()
            merged[owner] = outline
            outlines.append(outline)
        }
        let political = makeTiles(outlines)
        let coast = shoreline.map { shore in cache?.coast(for: shore) ?? makeTiles([shore]) } ?? []
        return PoliticalMap(coastline: coast, frontiers: excludingOverlaps(political, with: coast), merged: merged)
    }

    private static func removingInlandPinholes(from outline: CGPath, land: CGPath,
                                              otherTerritories: [Territory], owner: String, cache: MergeCache?) -> CGPath {
        var cleaned = outline
        for ring in rings(in: outline) {
            guard let origin = ring.first else { continue }
            let area = zip(ring, ring.dropFirst()).reduce(CGFloat.zero) { total, edge in
                let forward = (edge.0.x - origin.x) * (edge.1.y - origin.y)
                let backward = (edge.1.x - origin.x) * (edge.0.y - origin.y)
                return total + forward - backward
            } / 2
            guard area < 0, abs(area) < 0.002 else { continue }

            let pocket = CGMutablePath()
            pocket.addLines(between: Array(ring.reversed()))
            pocket.closeSubpath()
            let bounds = pocket.boundingBoxOfPath
            // Bütün dünya kıyısıyla kırpmak her cep için saniyelerce sürüyordu; cebin çevresindeki kara yeter.
            let nearby = cache?.land(land, around: bounds) ?? land
            guard pocket.subtracting(nearby, using: .winding).isEmpty else { continue }
            let claimed = otherTerritories.contains {
                $0.owner != owner && $0.outline.boundingBoxOfPath.intersects(bounds)
                    && !$0.outline.intersection(pocket, using: .winding).isEmpty
            }
            // A sliver thinner than the atlas coordinate precision is not an enclave.
            let isRoundingSliver = abs(area) < max(bounds.width, bounds.height) * 0.00004
            if !claimed || isRoundingSliver { cleaned = cleaned.union(pocket, using: .winding) }
        }
        return cleaned
    }

    /// Trims matching intervals from the original open strokes. Polygon boolean
    /// operations can implicitly close an open contour and add a diagonal.
    static func excludingOverlaps(_ secondary: [Tile], with primary: [Tile]) -> [Tile] {
        guard !primary.isEmpty else { return secondary }
        return secondary.compactMap { tile in
            let path = uniqueLinework(tile.path, excluding: primary)
            return path.isEmpty ? nil : Tile(path: path, bounds: path.boundingBoxOfPath)
        }
    }

    static func rings(in path: CGPath) -> [[CGPoint]] {
        var rings: [[CGPoint]] = []
        var ring: [CGPoint] = []
        path.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint: ring = [element.points[0]]
            case .addLineToPoint: ring.append(element.points[0])
            case .closeSubpath:
                if ring.count >= 3, let first = ring.first {
                    rings.append(ring + [first])
                }
            default: break
            }
        }
        return rings
    }

    /// The generator clips each real seam to land. Adjacent cells can emit the
    /// same segment in a different subdivision, so union collinear intervals
    /// before handing the linework to SpriteKit.
    static func uniqueCityLinework(_ lines: [[CGPoint]], excluding primary: [Tile] = []) -> CGPath {
        let input = CGMutablePath()
        for line in lines { input.addLines(between: line) }
        // Atlas city coordinates are projected at four units per degree.
        // Use the generator's shared-edge tolerance for translated city data.
        return uniqueLinework(input, excluding: primary, tolerance: 0.0000008, priorityTolerance: 0.0000008)
    }

    /// Kenarları küçük hücrelere dağıtan arama tablosu: bir kenarın yakınındaki kenarlar tüm listeyi taramadan bulunur.
    /// (Önceden her kenar, karodaki bütün kıyı kenarlarıyla tek tek karşılaştırılıyordu.)
    private struct EdgeGrid {
        let cell: CGFloat
        private(set) var edges: [(CGPoint, CGPoint)] = []
        private var buckets: [Int64: [Int32]] = [:]

        init(cell: CGFloat) { self.cell = cell }

        private func range(_ a: CGPoint, _ b: CGPoint, _ pad: CGFloat) -> (ClosedRange<Int64>, ClosedRange<Int64>) {
            let x0 = Int64(floor((min(a.x, b.x) - pad) / cell)), x1 = Int64(floor((max(a.x, b.x) + pad) / cell))
            let y0 = Int64(floor((min(a.y, b.y) - pad) / cell)), y1 = Int64(floor((max(a.y, b.y) + pad) / cell))
            return (x0...max(x0, x1), y0...max(y0, y1))
        }

        mutating func insert(_ a: CGPoint, _ b: CGPoint) {
            let index = Int32(edges.count)
            edges.append((a, b))
            let (xs, ys) = range(a, b, 0)
            for x in xs { for y in ys { buckets[x << 32 ^ (y & 0xffff_ffff), default: []].append(index) } }
        }

        /// Yakındaki kenarların sırası (aynı kenar birden çok kez gelebilir; aralık çıkarmak tekrarlanabilir bir işlemdir).
        func near(_ a: CGPoint, _ b: CGPoint, within pad: CGFloat, _ visit: ((CGPoint, CGPoint)) -> Bool) {
            let (xs, ys) = range(a, b, pad)
            // Çok uzun bir kenar çok hücreye yayılırsa düz taramaya düşer.
            if xs.count * ys.count > 4096 {
                for edge in edges where !visit(edge) { return }
                return
            }
            for x in xs {
                for y in ys {
                    guard let list = buckets[x << 32 ^ (y & 0xffff_ffff)] else { continue }
                    for index in list where !visit(edges[Int(index)]) { return }
                }
            }
        }
    }

    private static func uniqueLinework(_ input: CGPath, excluding primary: [Tile],
                                       tolerance: CGFloat = 0.00004, priorityTolerance: CGFloat = 0.002) -> CGPath {
        let bounds = input.boundingBoxOfPath.insetBy(dx: -priorityTolerance, dy: -priorityTolerance)
        var higher = EdgeGrid(cell: 0.5)
        for tile in primary where tile.bounds.insetBy(dx: -priorityTolerance, dy: -priorityTolerance).intersects(bounds) {
            forEachEdge(in: tile.path) { a, b, _ in higher.insert(a, b) }
        }
        var accepted = EdgeGrid(cell: 0.5)
        let result = CGMutablePath()
        forEachEdge(in: input) { a, b, _ in
            let dx = b.x - a.x, dy = b.y - a.y
            let length = hypot(dx, dy)
            guard length > tolerance else { return }
            let ux = dx / length, uy = dy / length
            var remainder: [ClosedRange<CGFloat>] = [0...length]
            func remove(_ grid: EdgeGrid, within epsilon: CGFloat) {
                grid.near(a, b, within: epsilon) { edge in
                    let (p, q) = edge
                    if max(p.x, q.x) + epsilon < min(a.x, b.x) || min(p.x, q.x) - epsilon > max(a.x, b.x) ||
                       max(p.y, q.y) + epsilon < min(a.y, b.y) || min(p.y, q.y) - epsilon > max(a.y, b.y) { return true }
                    let x = p.x - a.x, y = p.y - a.y
                    let ex = q.x - a.x, ey = q.y - a.y
                    guard abs(x * uy - y * ux) <= epsilon,
                          abs(ex * uy - ey * ux) <= epsilon else { return true }
                    let pAlong = x * ux + y * uy, qAlong = ex * ux + ey * uy
                    let lo = min(pAlong, qAlong), hi = max(pAlong, qAlong)
                    remainder = remainder.flatMap { span -> [ClosedRange<CGFloat>] in
                        guard hi > span.lowerBound + tolerance, lo < span.upperBound - tolerance else { return [span] }
                        var visible: [ClosedRange<CGFloat>] = []
                        if lo - span.lowerBound > tolerance { visible.append(span.lowerBound...lo) }
                        if span.upperBound - hi > tolerance { visible.append(hi...span.upperBound) }
                        return visible
                    }
                    return !remainder.isEmpty
                }
            }
            remove(higher, within: priorityTolerance)
            remove(accepted, within: tolerance)
            for span in remainder {
                func at(_ t: CGFloat) -> CGPoint { CGPoint(x: a.x + t * ux, y: a.y + t * uy) }
                let start = at(span.lowerBound), end = at(span.upperBound)
                accepted.insert(start, end)
                result.move(to: start)
                result.addLine(to: end)
            }
        }
        return result
    }

    static func prioritizedProvinceLines(_ source: [Tile], behind primary: [Tile]) -> [Tile] {
        source.flatMap { tile in
            makeTiles([uniqueLinework(tile.path, excluding: primary)])
        }
    }

    static func lineLength(_ path: CGPath) -> CGFloat {
        var length = CGFloat.zero
        forEachEdge(in: path) { start, end, _ in
            length += hypot(end.x - start.x, end.y - start.y)
        }
        return length
    }

    private struct Edge: Hashable {
        let x1: CGFloat
        let y1: CGFloat
        let x2: CGFloat
        let y2: CGFloat

        init(_ first: CGPoint, _ second: CGPoint) {
            if first.x < second.x || (first.x == second.x && first.y <= second.y) {
                (x1, y1, x2, y2) = (first.x, first.y, second.x, second.y)
            } else {
                (x1, y1, x2, y2) = (second.x, second.y, first.x, first.y)
            }
        }
    }

    private struct TileID: Hashable {
        let column: Int
        let row: Int

        init(_ first: CGPoint, _ second: CGPoint) {
            column = Int(floor((first.x + second.x) / 128))
            row = Int(floor((first.y + second.y) / 128))
        }
    }

    private struct StrokeBatch {
        let path = CGMutablePath()
        var edgeCount = 0
    }

    static func makeTiles(_ outlines: [CGPath], sharedOnly: Bool = false) -> [Tile] {
        var shared: Set<Edge> = []
        if sharedOnly {
            var sources: [Edge: Int] = [:]
            for (index, outline) in outlines.enumerated() {
                forEachEdge(in: outline) { start, end, _ in
                    let edge = Edge(start, end)
                    if let source = sources[edge], source != index {
                        shared.insert(edge)
                    } else {
                        sources[edge] = index
                    }
                }
            }
        }
        // Keep individual SpriteKit stroke meshes bounded, including densely sampled coastlines.
        let edgeLimit = 768
        var seen = Set<Edge>()
        var batches: [TileID: StrokeBatch] = [:]
        var tiles: [Tile] = []
        var previousTile: TileID?

        func finish(_ batch: StrokeBatch) {
            guard let path = batch.path.copy() else { return }
            tiles.append(Tile(path: path, bounds: path.boundingBoxOfPath))
        }

        func addEdge(from start: CGPoint, to end: CGPoint, startsContour: Bool) {
            let edge = Edge(start, end)
            guard (!sharedOnly || shared.contains(edge)), seen.insert(edge).inserted else {
                previousTile = nil
                return
            }
            let tile = TileID(start, end)
            var batch = batches[tile] ?? StrokeBatch()
            if batch.edgeCount >= edgeLimit {
                finish(batch)
                batch = StrokeBatch()
            }
            if startsContour || previousTile != tile || batch.edgeCount == 0 || batch.path.currentPoint != start {
                batch.path.move(to: start)
            }
            batch.path.addLine(to: end)
            batch.edgeCount += 1
            batches[tile] = batch
            previousTile = tile
        }

        for outline in outlines { forEachEdge(in: outline, addEdge) }
        for batch in batches.values { finish(batch) }
        return tiles
    }

    static func forEachEdge(in outline: CGPath, _ visit: (CGPoint, CGPoint, Bool) -> Void) {
        var start = CGPoint.zero
        var previous = CGPoint.zero
        var beginsContour = true
        outline.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint:
                start = element.points[0]
                previous = start
                beginsContour = true
            case .addLineToPoint:
                let next = element.points[0]
                if previous != next {
                    visit(previous, next, beginsContour)
                    beginsContour = false
                }
                previous = next
            case .closeSubpath:
                if previous != start { visit(previous, start, beginsContour) }
                previous = start
                beginsContour = true
            default:
                break
            }
        }
    }
}
