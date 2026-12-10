import CoreGraphics
import Foundation
import SpriteKit

/// Renders the opaque political fills and their outline together before compositing them over the sea.
final class MapRasterSurface: SKNode {
    struct Fill {
        let path: CGPath
        let bounds: CGRect
        let color: CGColor

        init(_ path: CGPath, color: CGColor) {
            self.path = path
            self.bounds = path.boundingBoxOfPath
            self.color = color
        }
    }

    struct Plan {
        let fills: [Fill]
        let borders: [MapBorderGeometry.Tile]
        let stroke: CGColor
        let strokeWidth: CGFloat
        var inland: FrontierStyle? = nil
    }

    struct FrontierStyle {
        let tiles: [MapBorderGeometry.Tile]
        let color: CGColor
        let width: CGFloat
    }

    private struct Key: Hashable {
        let level: Int
        let bucket: Int
        let x: Int
        let y: Int

        var sampling: CGFloat { pow(2, CGFloat(bucket) / 2) }

        var bounds: CGRect {
            let edge = CGFloat(MapRasterSurface.pixels) / sampling
            return CGRect(x: CGFloat(x) * edge, y: CGFloat(y) * edge, width: edge, height: edge)
        }
    }

    private struct Entry {
        let node: SKSpriteNode?
        var used: Int
    }

    private static let pixels = 512
    private static let gutter = 2
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let worker = DispatchQueue(label: "OttomanMap.surface", qos: .userInitiated, attributes: .concurrent)
    private var cache: [Key: Entry] = [:]
    private var inFlight: Set<Key> = []
    private var running = 0
    private var generation = 0
    private var usage = 0
    private var wanted: [Key] = []
    private var mounted: Set<Key> = []
    private var currentPlan: Plan?

    #if DEBUG
    struct BaselineCounters {
        var layouts = 0
        var queued = 0
        var mounted = 0
        var resets = 0
    }
    var baselineCounters: BaselineCounters?
    var baselineTileState: (wanted: Int, ready: Int, mounted: Int, running: Int) {
        (wanted.count, wanted.count { cache[$0] != nil }, mounted.count, running)
    }

    func baselineTiles() -> [(CGRect, CGImage)] {
        guard let currentPlan else { return [] }
        return wanted.compactMap { key in
            guard let image = Self.render(currentPlan, bounds: key.bounds, sampling: key.sampling),
                  let cropped = image.cropping(to: CGRect(x: Self.gutter, y: Self.gutter,
                                                           width: Self.pixels, height: Self.pixels)) else { return nil }
            return (key.bounds, cropped)
        }
    }
    func baselineContinuousImage(in viewport: CGRect, scale: CGFloat, size: CGSize) -> CGImage? {
        guard let currentPlan else { return nil }
        let width = Int(size.width * 2), height = Int(size.height * 2)
        guard let rendered = Self.render(currentPlan, bounds: viewport, sampling: 2 / scale,
                                         width: width, height: height) else { return nil }
        return rendered.cropping(to: CGRect(x: Self.gutter, y: Self.gutter, width: width, height: height))
    }
    #endif

    func reset() {
        #if DEBUG
        baselineCounters?.resets += 1
        #endif
        generation += 1
        removeAllChildren()
        mounted.removeAll()
        cache.removeAll()
        inFlight.removeAll()
        wanted.removeAll()
        currentPlan = nil
    }

    func layout(plan: Plan, level: Int, viewport: CGRect, scale: CGFloat) {
        #if DEBUG
        baselineCounters?.layouts += 1
        #endif
        let bucket = Int((2 * log2(2 / scale)).rounded())
        let visible = viewport.intersection(MapProjection.bounds)
        currentPlan = plan
        wanted = []
        if !visible.isNull, visible.width > 0, visible.height > 0 {
            let edge = CGFloat(Self.pixels) / pow(2, CGFloat(bucket) / 2)
            for y in Int(floor(visible.minY / edge))..<Int(ceil(visible.maxY / edge)) {
                for x in Int(floor(visible.minX / edge))..<Int(ceil(visible.maxX / edge)) {
                    wanted.append(Key(level: level, bucket: bucket, x: x, y: y))
                }
            }
            wanted.sort {
                let a = $0.bounds
                let b = $1.bounds
                return hypot(a.midX - visible.midX, a.midY - visible.midY)
                    < hypot(b.midX - visible.midX, b.midY - visible.midY)
            }
        }
        usage += 1
        for key in wanted where cache[key] != nil { cache[key]?.used = usage }
        publish()
        schedule()
    }

    private func schedule() {
        guard let plan = currentPlan else { return }
        while running < 2, let key = wanted.first(where: { cache[$0] == nil && !inFlight.contains($0) }) {
            let jobGeneration = generation
            inFlight.insert(key)
            running += 1
            #if DEBUG
            baselineCounters?.queued += 1
            #endif
            worker.async { [weak self] in
                let image = Self.render(plan, bounds: key.bounds, sampling: key.sampling)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    running -= 1
                    if generation == jobGeneration {
                        inFlight.remove(key)
                        cache[key] = Entry(node: image.map { Self.sprite($0, bounds: key.bounds) }, used: usage)
                        publish()
                    }
                    schedule()
                }
            }
        }
    }

    private func publish() {
        let target = Set(wanted)
        // Keep the last clean tiles during a zoom transition. Switch resolutions as one set.
        let changingResolution = mounted.first.map { old in
            wanted.first.map { $0.bucket != old.bucket || $0.level != old.level } ?? false
        } ?? false
        if !changingResolution || wanted.allSatisfy({ cache[$0] != nil }) {
            for key in mounted.subtracting(target) { cache[key]?.node?.removeFromParent() }
            mounted.formIntersection(target)
            for key in wanted where !mounted.contains(key) {
                guard let node = cache[key]?.node else { continue }
                addChild(node)
                mounted.insert(key)
                #if DEBUG
                baselineCounters?.mounted += 1
                #endif
            }
        }
        let overflow = cache.count - 64
        if overflow > 0 {
            let unused = cache.keys.filter { !target.contains($0) && !mounted.contains($0) }
                .sorted { (cache[$0]?.used ?? 0) < (cache[$1]?.used ?? 0) }
            for key in unused.prefix(overflow) { cache.removeValue(forKey: key) }
        }
    }

    static func render(_ plan: Plan, bounds: CGRect, sampling: CGFloat,
                       width: Int = pixels, height: Int = pixels) -> CGImage? {
        let inset = CGFloat(gutter) / sampling
        let padded = bounds.insetBy(dx: -inset, dy: -inset)
        let fills = plan.fills.filter { $0.bounds.intersects(padded) }
        func visible(_ tiles: [MapBorderGeometry.Tile]) -> [MapBorderGeometry.Tile] {
            tiles.filter { $0.bounds.insetBy(dx: -inset, dy: -inset).intersects(padded) }
        }
        let borders = visible(plan.borders)
        let frontiers = visible(plan.inland?.tiles ?? [])
        guard !fills.isEmpty || !borders.isEmpty || !frontiers.isEmpty,
              let context = CGContext(data: nil, width: width + 2 * gutter, height: height + 2 * gutter,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: sampling, y: sampling)
        context.translateBy(x: -padded.minX, y: -padded.minY)

        // All adjoining land uses the same pixel grid and opaque coverage. Antialias only the
        // single political stroke pass so separate translucent fill edges cannot make dark seams.
        context.setShouldAntialias(false)
        for fill in fills {
            context.setFillColor(fill.color)
            context.addPath(fill.path)
            context.fillPath()
        }
        context.setShouldAntialias(true)
        context.setLineJoin(.round)
        if let style = plan.inland, !frontiers.isEmpty {
            context.setStrokeColor(style.color)
            context.setLineWidth(style.width * 2 / sampling)
            context.setLineCap(.round)
            for tile in frontiers { context.addPath(tile.path) }
            context.strokePath()
        }
        context.setStrokeColor(plan.stroke)
        context.setLineWidth(plan.strokeWidth * 2 / sampling)
        context.setLineCap(.butt)
        for tile in borders { context.addPath(tile.path) }
        context.strokePath()
        return context.makeImage()
    }

    private static func sprite(_ image: CGImage, bounds: CGRect) -> SKSpriteNode {
        let texture = SKTexture(cgImage: image)
        let dimension = CGFloat(pixels + 2 * gutter)
        let inset = CGFloat(gutter) / dimension
        let content = SKTexture(rect: CGRect(x: inset, y: inset, width: CGFloat(pixels) / dimension,
                                             height: CGFloat(pixels) / dimension), in: texture)
        content.filteringMode = .linear
        let node = SKSpriteNode(texture: content, size: bounds.size)
        node.position = CGPoint(x: bounds.midX, y: bounds.midY)
        return node
    }
}
