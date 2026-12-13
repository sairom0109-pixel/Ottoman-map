import CoreGraphics
import Foundation
import ImageIO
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
        var shallows: [MapBorderGeometry.Tile] = []
        var minorCoast: [MapBorderGeometry.Tile] = []
        var scenery: [MapBorderGeometry.Tile] = []
        var rivers: [MapBorderGeometry.Tile] = []
        var relief = false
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
        // Kabartma görünürlüğü 0...4 adımda (ölçek 100 km ve altına inince artar).
        var relief = 0

        var closeness: CGFloat { CGFloat(relief) / 4 }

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
    private static let cacheLimit = 128
    private static let workers = max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 1))
    // Bütün dünyanın düşük çözünürlüklü kopyası: karolar hazırlanırken boşluk görünmez.
    private static let baseSampling: CGFloat = 2.5
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let worker = DispatchQueue(label: "OttomanMap.surface", qos: .userInitiated, attributes: .concurrent)
    private let baseWorker = DispatchQueue(label: "OttomanMap.surface.base", qos: .utility)
    private var base: SKSpriteNode?
    private var baseLevel: Int?
    private var baseGeneration = -1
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
            guard let image = Self.render(currentPlan, bounds: key.bounds, sampling: key.sampling, closeness: key.closeness),
                  let cropped = image.cropping(to: CGRect(x: Self.gutter, y: Self.gutter,
                                                           width: Self.pixels, height: Self.pixels)) else { return nil }
            return (key.bounds, cropped)
        }
    }
    func baselineContinuousImage(in viewport: CGRect, scale: CGFloat, size: CGSize, closeness: CGFloat? = nil) -> CGImage? {
        guard let currentPlan else { return nil }
        let width = Int(size.width * 2), height = Int(size.height * 2)
        guard let rendered = Self.render(currentPlan, bounds: viewport, sampling: 2 / scale,
                                         closeness: closeness ?? wanted.first?.closeness ?? 0,
                                         width: width, height: height) else { return nil }
        return rendered.cropping(to: CGRect(x: Self.gutter, y: Self.gutter, width: width, height: height))
    }
    #endif

    func reset() {
        #if DEBUG
        baselineCounters?.resets += 1
        #endif
        generation += 1
        // Eski dünya kopyası yenisi hazır olana kadar yerinde kalır.
        for child in children where child !== base { child.removeFromParent() }
        mounted.removeAll()
        cache.removeAll()
        inFlight.removeAll()
        wanted.removeAll()
        currentPlan = nil
    }

    func layout(plan: Plan, level: Int, viewport: CGRect, scale: CGFloat, reliefCloseness: CGFloat = 0) {
        #if DEBUG
        baselineCounters?.layouts += 1
        #endif
        let bucket = Int((2 * log2(2 / scale)).rounded())
        let relief = plan.relief ? Int((min(1, max(0, reliefCloseness)) * 4).rounded()) : 0
        let visible = viewport.intersection(MapProjection.bounds)
        currentPlan = plan
        wanted = []
        if !visible.isNull, visible.width > 0, visible.height > 0 {
            let edge = CGFloat(Self.pixels) / pow(2, CGFloat(bucket) / 2)
            for y in Int(floor(visible.minY / edge))..<Int(ceil(visible.maxY / edge)) {
                for x in Int(floor(visible.minX / edge))..<Int(ceil(visible.maxX / edge)) {
                    wanted.append(Key(level: level, bucket: bucket, x: x, y: y, relief: relief))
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
        renderBase(plan: plan, level: level)
    }

    private func renderBase(plan: Plan, level: Int) {
        guard baseGeneration != generation || baseLevel != level else { return }
        baseGeneration = generation
        baseLevel = level
        let jobGeneration = generation
        let world = MapProjection.bounds
        let sampling = Self.baseSampling
        let width = Int(world.width * sampling), height = Int(world.height * sampling)
        baseWorker.async { [weak self] in
            guard let image = Self.render(plan, bounds: world, sampling: sampling, width: width, height: height),
                  let cropped = image.cropping(to: CGRect(x: Self.gutter, y: Self.gutter, width: width, height: height))
            else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == jobGeneration, baseLevel == level else { return }
                let texture = SKTexture(cgImage: cropped)
                texture.filteringMode = .linear
                let node = SKSpriteNode(texture: texture, size: world.size)
                node.position = CGPoint(x: world.midX, y: world.midY)
                node.zPosition = -1
                node.name = "map.surface.base"
                base?.removeFromParent()
                base = node
                addChild(node)
            }
        }
    }

    private func schedule() {
        guard let plan = currentPlan else { return }
        while running < Self.workers, let key = wanted.first(where: { cache[$0] == nil && !inFlight.contains($0) }) {
            let jobGeneration = generation
            inFlight.insert(key)
            running += 1
            #if DEBUG
            baselineCounters?.queued += 1
            #endif
            worker.async { [weak self] in
                let image = Self.render(plan, bounds: key.bounds, sampling: key.sampling, closeness: key.closeness)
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
        let overflow = cache.count - Self.cacheLimit
        if overflow > 0 {
            let unused = cache.keys.filter { !target.contains($0) && !mounted.contains($0) }
                .sorted { (cache[$0]?.used ?? 0) < (cache[$1]?.used ?? 0) }
            for key in unused.prefix(overflow) { cache.removeValue(forKey: key) }
        }
    }

    static func render(_ plan: Plan, bounds: CGRect, sampling: CGFloat, closeness: CGFloat = 0,
                       width: Int = pixels, height: Int = pixels) -> CGImage? {
        let inset = CGFloat(gutter) / sampling
        let padded = bounds.insetBy(dx: -inset, dy: -inset)
        let fills = plan.fills.filter { $0.bounds.intersects(padded) }
        func visible(_ tiles: [MapBorderGeometry.Tile]) -> [MapBorderGeometry.Tile] {
            tiles.filter { $0.bounds.insetBy(dx: -inset, dy: -inset).intersects(padded) }
        }
        // Mountains, forests, rivers and the coastal lining appear only at the 100 km scale and closer.
        let reach = 16 / sampling
        let shallows = closeness <= 0 ? [] : plan.shallows.filter { $0.bounds.insetBy(dx: -reach, dy: -reach).intersects(padded) }
        let relief = plan.relief && closeness > 0 ? ReliefTiles.visible(in: padded) : []
        let borders = visible(plan.borders)
        let frontiers = visible(plan.inland?.tiles ?? [])
        guard !fills.isEmpty || !borders.isEmpty || !frontiers.isEmpty || !shallows.isEmpty,
              let context = CGContext(data: nil, width: width + 2 * gutter, height: height + 2 * gutter,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: sampling, y: sampling)
        context.translateBy(x: -padded.minX, y: -padded.minY)

        // Atlas water lining: soft pale rings along the coast, half hidden under the land.
        context.setLineJoin(.round)
        context.setLineCap(.round)
        for (width, alpha) in [(9.0, 0.05), (5.0, 0.07), (2.2, 0.12)] where !shallows.isEmpty {
            Self.softStroke(shallows, in: context, color: MapArtwork.atlasShallows.cgColor,
                            alpha: alpha * closeness, width: width * 2 / sampling)
        }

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
        // Ülke kenarı: ülkeler arası sınırın iki yanında koyulaşan yumuşak bant (kıyıda yok).
        let edgeLines = frontiers + visible(plan.scenery)
        if !edgeLines.isEmpty {
            context.setLineCap(.round)
            let shade = NSColor(srgbRed: 0.03, green: 0.03, blue: 0.05, alpha: 1).cgColor
            for (width, alpha) in [(12.0, 0.09), (5.0, 0.12)] as [(CGFloat, CGFloat)] {
                Self.softStroke(edgeLines, in: context, color: shade, alpha: alpha, width: width * 2 / sampling)
            }
        }
        if !relief.isEmpty {
            context.saveGState()
            context.setAlpha(closeness)
            context.interpolationQuality = .medium
            for tile in relief { context.draw(tile.image, in: tile.bounds) }
            context.restoreGState()
        }
        if closeness > 0 {
            Self.softStroke(visible(plan.rivers), in: context, color: MapArtwork.atlasRiver.cgColor,
                            alpha: 0.85 * closeness, width: 1.25 * 2 / sampling)
        }
        let scenery = visible(plan.scenery)
        if !scenery.isEmpty {
            Self.softStroke(scenery, in: context, color: MapArtwork.atlasCountryFrontier.withAlphaComponent(1).cgColor,
                            alpha: 0.62 * MapArtwork.atlasCountryFrontier.alphaComponent, width: 1.15 * 2 / sampling)
        }
        if let style = plan.inland, !frontiers.isEmpty {
            Self.softStroke(frontiers, in: context, color: style.color.copy(alpha: 1) ?? style.color,
                            alpha: style.color.alpha, width: style.width * 2 / sampling)
        }
        // Küçük adaların kıyısı uzaktan çizilmez; yakından belirir.
        let islands = sampling >= 6 ? visible(plan.minorCoast) : []
        Self.softStroke(borders + islands, in: context, color: plan.stroke.copy(alpha: 1) ?? plan.stroke,
                        alpha: plan.stroke.alpha, width: plan.strokeWidth * 2 / sampling)
        return context.makeImage()
    }

    /// Kalın, yarı saydam çizgi: her parça ayrı çizilir (tek dev yolun kesişim hesabı çok yavaş),
    /// saydamlık katmanın tamamına bir kez uygulanır ki üst üste binen yerler koyulaşmasın.
    private static func softStroke(_ tiles: [MapBorderGeometry.Tile], in context: CGContext, color: CGColor,
                                   alpha: CGFloat, width: CGFloat) {
        guard alpha > 0, !tiles.isEmpty else { return }
        context.saveGState()
        context.setAlpha(alpha)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let step = min(width * 0.4, 0.6)
        for tile in tiles {
            for piece in Self.pieces(Self.thinned(tile.path, step: step)) {
                context.addPath(piece)
                context.strokePath()
            }
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// Yolu alt yollarına böler: her biri ayrı çizilince kesişim hesabı küçük kalır.
    private static func pieces(_ path: CGPath) -> [CGPath] {
        var result: [CGPath] = []
        var current: CGMutablePath?
        path.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint:
                if let current { result.append(current) }
                let next = CGMutablePath()
                next.move(to: element.points[0])
                current = next
            case .addLineToPoint: current?.addLine(to: element.points[0])
            case .closeSubpath: current?.closeSubpath()
            default: break
            }
        }
        if let current { result.append(current) }
        return result
    }

    /// Ardışık noktalar arasında en az `step` uzaklık bırakan sadeleştirilmiş çizgi (uçlar korunur).
    static func thinned(_ path: CGPath, step: CGFloat) -> CGPath {
        let result = CGMutablePath()
        var last: CGPoint?
        var pending: CGPoint?
        path.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint:
                if let pending { result.addLine(to: pending) }
                pending = nil
                last = element.points[0]
                result.move(to: element.points[0])
            case .addLineToPoint, .addQuadCurveToPoint, .addCurveToPoint:
                let point = element.type == .addLineToPoint ? element.points[0]
                    : element.points[element.type == .addQuadCurveToPoint ? 1 : 2]
                if let anchor = last, hypot(point.x - anchor.x, point.y - anchor.y) >= step {
                    result.addLine(to: point)
                    last = point
                    pending = nil
                } else {
                    pending = point
                }
            case .closeSubpath:
                if let pending { result.addLine(to: pending) }
                pending = nil
                result.closeSubpath()
            @unknown default:
                break
            }
        }
        if let pending { result.addLine(to: pending) }
        return result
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

/// 20° kabartma karoları (generate_relief.swift). Görüntüler ilk gerektiğinde okunur.
enum ReliefTiles {
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 12
        return cache
    }()

    static func visible(in area: CGRect) -> [(image: CGImage, bounds: CGRect)] {
        let edge: CGFloat = 80 // 20° x 4 harita birimi
        var result: [(CGImage, CGRect)] = []
        for column in max(0, Int(floor((area.minX + 720) / edge)))...max(0, min(17, Int(floor((area.maxX + 720) / edge)))) {
            for row in max(0, Int(floor((area.minY + 240) / edge)))...max(0, min(6, Int(floor((area.maxY + 240) / edge)))) {
                let bounds = CGRect(x: -720 + CGFloat(column) * edge, y: -240 + CGFloat(row) * edge, width: edge, height: edge)
                if bounds.intersects(area), let image = image("r_\(column)_\(row)") { result.append((image, bounds)) }
            }
        }
        return result
    }

    private static func image(_ name: String) -> CGImage? {
        if let cached = cache.object(forKey: name as NSString) { return cached }
        guard let url = Bundle.module.url(forResource: name, withExtension: "heic", subdirectory: "Relief")
                ?? Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Relief"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        cache.setObject(image, forKey: name as NSString)
        return image
    }
}
