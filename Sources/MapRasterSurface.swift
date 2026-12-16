import CoreGraphics
import Foundation
import ImageIO
import QuartzCore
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
        // 4: yakın görünüm karosu (kıyı halkası ve nehirler çizili), 0: uzak görünüm. Kabartmanın kendisi
        // ayrı katmanda soluklaşır; karolar eşikte yalnız bir kez yeniden çizilir.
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
    // ~1 MB/karo: ekran (~35) + çevresindeki önceden hazırlanan halka (~30) + yakınlaştırma payı.
    private static let cacheLimit = 96
    // Çizim iş parçacıkları çekirdeklerin hepsini doldurmaz: oyunun ana iş parçacığı takılmasın.
    private static let workers = max(1, min(3, ProcessInfo.processInfo.activeProcessorCount / 2 - 2))
    // Bütün dünyanın düşük çözünürlüklü kopyası: karolar hazırlanırken boşluk görünmez.
    private static let baseSampling: CGFloat = 2.5
    /// Yakınlaştırma sırasında karo çizimine başlamadan önce ölçeğin sabit kalması beklenen süre.
    private static let settleDelay: TimeInterval = 0.12
    private var settledBucket: (bucket: Int, since: TimeInterval)?
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let worker = DispatchQueue(label: "OttomanMap.surface", qos: .userInitiated, attributes: .concurrent)
    private let baseWorker = DispatchQueue(label: "OttomanMap.surface.base", qos: .utility)
    private var base: SKSpriteNode?
    /// Kabartma (dağ gölgesi) ayrı katman: soluklaşması yalnız saydamlık değişimidir, harita yeniden çizilmez.
    private let reliefLayer: SKNode = {
        let node = SKNode()
        node.zPosition = 0.5
        node.name = "map.surface.relief"
        node.isHidden = true
        return node
    }()
    private var reliefSprites: [String: SKSpriteNode] = [:]
    private var reliefLoading: Set<String> = []
    private static let reliefQueue = DispatchQueue(label: "OttomanMap.surface.relief", qos: .utility)
    private var baseLevel: Int?
    private var baseGeneration = -1
    private var cache: [Key: Entry] = [:]
    private var inFlight: Set<Key> = []
    private var running = 0
    private var generation = 0
    private var usage = 0
    private var wanted: [Key] = []
    /// Ekranın hemen dışındaki karolar: boşta önceden çizilir, kaydırınca yeni bölge hazır gelir.
    private var ahead: [Key] = []
    private var mounted: Set<Key> = []
    /// Yenilenmeyi bekleyen karoların eski görüntüsü.
    private var stale: [Key: SKSpriteNode] = [:]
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
                                         width: width, height: height, bakeRelief: true) else { return nil }
        return rendered.cropping(to: CGRect(x: Self.gutter, y: Self.gutter, width: width, height: height))
    }
    #endif

    /// Yalnız verilen bölgelere değen karoları yeniler (fetih, barış): öteki karolar olduğu gibi kalır.
    /// Yenilenen karoların eski hali, yenisi hazır olana kadar ekranda durur; harita boşalıp yeniden dolmaz.
    func invalidate(_ regions: [CGRect]) {
        guard !regions.isEmpty else { return }
        generation += 1
        for key in Array(cache.keys) {
            let pad = 30 / key.sampling
            let area = key.bounds.insetBy(dx: -pad, dy: -pad)
            guard regions.contains(where: { $0.intersects(area) }) else { continue }
            if mounted.remove(key) != nil, let node = cache[key]?.node {
                stale[key]?.removeFromParent()
                stale[key] = node
            }
            cache.removeValue(forKey: key)
        }
        inFlight.removeAll()
        currentPlan = nil
    }

    func reset() {
        #if DEBUG
        baselineCounters?.resets += 1
        #endif
        generation += 1
        // Eski dünya kopyası yenisi hazır olana kadar yerinde kalır.
        for child in children where child !== base && child !== reliefLayer { child.removeFromParent() }
        stale.removeAll()
        mounted.removeAll()
        cache.removeAll()
        inFlight.removeAll()
        wanted.removeAll()
        ahead.removeAll()
        currentPlan = nil
    }

    func layout(plan: Plan, level: Int, viewport: CGRect, scale: CGFloat, reliefCloseness: CGFloat = 0) {
        #if DEBUG
        baselineCounters?.layouts += 1
        #endif
        let bucket = Int((2 * log2(2 / scale)).rounded())
        let relief = plan.relief && reliefCloseness > 0 ? 4 : 0
        updateRelief(viewport: viewport, closeness: plan.relief ? min(1, max(0, reliefCloseness)) : 0)
        let visible = viewport.intersection(MapProjection.bounds)
        currentPlan = plan
        wanted = []
        ahead = []
        // Ekran yoğunluğu dünya kopyasınınkine yakınsa (uzak ölçek) karo çizilmez: kopya zaten yeterince keskin.
        let needsTiles = pow(2, CGFloat(bucket) / 2) > Self.baseSampling * 1.25
        // Ölçek değişirken ara ölçekler için karo çizilmez; ölçek kısa bir süre durunca çizim başlar.
        let now = CACurrentMediaTime()
        if settledBucket?.bucket != bucket {
            settledBucket = (bucket, now)
            let expected = bucket
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay + 0.01) { [weak self] in
                guard let self, settledBucket?.bucket == expected else { return }
                schedule()
            }
        }
        if needsTiles, !visible.isNull, visible.width > 0, visible.height > 0 {
            let edge = CGFloat(Self.pixels) / pow(2, CGFloat(bucket) / 2)
            let xs = Int(floor(visible.minX / edge))..<Int(ceil(visible.maxX / edge))
            let ys = Int(floor(visible.minY / edge))..<Int(ceil(visible.maxY / edge))
            for y in ys {
                for x in xs {
                    wanted.append(Key(level: level, bucket: bucket, x: x, y: y, relief: relief))
                }
            }
            let world = MapProjection.bounds
            for y in (ys.lowerBound - 1)...ys.upperBound {
                for x in (xs.lowerBound - 1)...xs.upperBound where !xs.contains(x) || !ys.contains(y) {
                    let key = Key(level: level, bucket: bucket, x: x, y: y, relief: relief)
                    if key.bounds.intersects(world) { ahead.append(key) }
                }
            }
            func nearer(_ first: Key, _ second: Key) -> Bool {
                let a = first.bounds
                let b = second.bounds
                return hypot(a.midX - visible.midX, a.midY - visible.midY)
                    < hypot(b.midX - visible.midX, b.midY - visible.midY)
            }
            wanted.sort(by: nearer)
            ahead.sort(by: nearer)
        }
        usage += 1
        for key in wanted + ahead where cache[key] != nil { cache[key]?.used = usage }
        publish()
        schedule()
        renderBase(plan: plan, level: level)
    }

    private func updateRelief(viewport: CGRect, closeness: CGFloat) {
        if reliefLayer.parent == nil { addChild(reliefLayer) }
        reliefLayer.isHidden = closeness <= 0
        if reliefLayer.alpha != closeness { reliefLayer.alpha = closeness }
        guard closeness > 0 else { return }
        let area = viewport.insetBy(dx: -viewport.width * 0.25, dy: -viewport.height * 0.25)
        let needed = ReliefTiles.tiles(in: area)
        for tile in needed where reliefSprites[tile.name] == nil && !reliefLoading.contains(tile.name) {
            reliefLoading.insert(tile.name)
            // Görüntü arka planda çözülür; hazır olunca katmana eklenir.
            Self.reliefQueue.async { [weak self] in
                let texture = ReliefTiles.image(tile.name).map { image -> SKTexture in
                    let texture = SKTexture(cgImage: image)
                    texture.filteringMode = .linear
                    return texture
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    reliefLoading.remove(tile.name)
                    guard let texture else { return }
                    let sprite = SKSpriteNode(texture: texture, size: tile.bounds.size)
                    sprite.position = CGPoint(x: tile.bounds.midX, y: tile.bounds.midY)
                    reliefSprites[tile.name] = sprite
                    reliefLayer.addChild(sprite)
                }
            }
        }
        // Görüş alanından uzak kabartma karoları bırakılır (her biri ~9 MB).
        let keep = Set(needed.map(\.name))
        if reliefSprites.count > 8 {
            for (name, sprite) in reliefSprites where !keep.contains(name) {
                sprite.removeFromParent()
                reliefSprites.removeValue(forKey: name)
            }
        }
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
            let texture = SKTexture(cgImage: cropped)
            texture.filteringMode = .linear
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == jobGeneration, baseLevel == level else { return }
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
        if let settled = settledBucket, CACurrentMediaTime() - settled.since < Self.settleDelay, !mounted.isEmpty || base != nil {
            return
        }
        while running < Self.workers, let key = wanted.first(where: { cache[$0] == nil && !inFlight.contains($0) })
                ?? ahead.first(where: { cache[$0] == nil && !inFlight.contains($0) }) {
            let jobGeneration = generation
            inFlight.insert(key)
            running += 1
            #if DEBUG
            baselineCounters?.queued += 1
            #endif
            worker.async { [weak self] in
                let image = Self.render(plan, bounds: key.bounds, sampling: key.sampling, closeness: key.closeness)
                // Doku da burada (arka planda) hazırlanır; ana iş parçacığı yalnız düğümü yerleştirir.
                let texture = image.map(Self.texture)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    running -= 1
                    if generation == jobGeneration {
                        inFlight.remove(key)
                        cache[key] = Entry(node: texture.map { Self.sprite($0, bounds: key.bounds) }, used: usage)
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
            wanted.first.map { $0.bucket != old.bucket || $0.level != old.level || $0.relief != old.relief } ?? false
        } ?? false
        if !changingResolution || wanted.allSatisfy({ cache[$0] != nil }) {
            for key in mounted.subtracting(target) { cache[key]?.node?.removeFromParent() }
            mounted.formIntersection(target)
            for key in Array(stale.keys) where !target.contains(key) { stale.removeValue(forKey: key)?.removeFromParent() }
            for key in wanted where !mounted.contains(key) {
                guard let entry = cache[key] else { continue }
                stale.removeValue(forKey: key)?.removeFromParent()
                guard let node = entry.node else { continue }
                addChild(node)
                mounted.insert(key)
                #if DEBUG
                baselineCounters?.mounted += 1
                #endif
            }
        }
        let overflow = cache.count - Self.cacheLimit
        if overflow > 0 {
            let soon = Set(ahead)
            let unused = cache.keys.filter { !target.contains($0) && !mounted.contains($0) && !soon.contains($0) }
                .sorted { (cache[$0]?.used ?? 0) < (cache[$1]?.used ?? 0) }
            for key in unused.prefix(overflow) { cache.removeValue(forKey: key) }
        }
    }

    static func render(_ plan: Plan, bounds: CGRect, sampling: CGFloat, closeness: CGFloat = 0,
                       width: Int = pixels, height: Int = pixels, bakeRelief: Bool = false) -> CGImage? {
        let inset = CGFloat(gutter) / sampling
        let padded = bounds.insetBy(dx: -inset, dy: -inset)
        let fills = plan.fills.filter { $0.bounds.intersects(padded) }
        func visible(_ tiles: [MapBorderGeometry.Tile]) -> [MapBorderGeometry.Tile] {
            tiles.filter { $0.bounds.insetBy(dx: -inset, dy: -inset).intersects(padded) }
        }
        // Mountains, forests, rivers and the coastal lining appear only at the 100 km scale and closer.
        let reach = 16 / sampling
        let shallows = closeness <= 0 ? [] : plan.shallows.filter { $0.bounds.insetBy(dx: -reach, dy: -reach).intersects(padded) }
        let relief = bakeRelief && plan.relief && closeness > 0 ? ReliefTiles.visible(in: padded) : []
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
        // Karonun dışında kalan kenarlar hiç çizilmez: çizgi grupları karodan çok büyüktür ve CoreGraphics
        // görünmeyen parçaların da çizgi geometrisini hesaplıyordu (yakın ölçekte karo süresinin çoğu).
        let visibleArea = context.boundingBoxOfClipPath
        let clip = visibleArea.insetBy(dx: -width, dy: -width)
        let step = min(width * 0.4, 0.6)
        var pieces: [CGPath] = []
        var covered = CGRect.null
        for tile in tiles {
            guard tile.bounds.insetBy(dx: -width, dy: -width).intersects(clip) else { continue }
            for piece in Self.pieces(Self.clipped(Self.thinned(tile.path, step: step), to: clip)) {
                pieces.append(piece)
                covered = covered.union(piece.boundingBoxOfPath)
            }
        }
        guard !pieces.isEmpty else { return }
        // Saydam katman yalnız çizginin kapladığı alan kadar açılır (önceden her geçişte bütün karo birleştiriliyordu).
        let layerArea = covered.insetBy(dx: -width, dy: -width).intersection(visibleArea)
        guard !layerArea.isNull, !layerArea.isEmpty else { return }
        context.saveGState()
        context.setAlpha(alpha)
        context.beginTransparencyLayer(in: layerArea, auxiliaryInfo: nil)
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for piece in pieces {
            context.addPath(piece)
            context.strokePath()
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// Yalnız dikdörtgene değen kenarları tutar (kopan yerlerde yeni alt yol başlar). Kalın çizginin
    /// ekleri dikdörtgenin dışında kaldığı için görünüş değişmez.
    static func clipped(_ path: CGPath, to rect: CGRect) -> CGPath {
        let result = CGMutablePath()
        var current = CGPoint.zero
        var start = CGPoint.zero
        var drawnTo: CGPoint?
        func segment(_ a: CGPoint, _ b: CGPoint) {
            let box = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
            guard box.intersects(rect) else { drawnTo = nil; return }
            if drawnTo != a { result.move(to: a) }
            result.addLine(to: b)
            drawnTo = b
        }
        path.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint:
                current = element.points[0]
                start = current
                drawnTo = nil
            case .addLineToPoint:
                segment(current, element.points[0])
                current = element.points[0]
            case .addQuadCurveToPoint:
                segment(current, element.points[1])
                current = element.points[1]
            case .addCurveToPoint:
                segment(current, element.points[2])
                current = element.points[2]
            case .closeSubpath:
                if current != start { segment(current, start) }
                current = start
                drawnTo = nil
            @unknown default:
                break
            }
        }
        return result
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

    private static func texture(_ image: CGImage) -> SKTexture {
        let texture = SKTexture(cgImage: image)
        let dimension = CGFloat(pixels + 2 * gutter)
        let inset = CGFloat(gutter) / dimension
        let content = SKTexture(rect: CGRect(x: inset, y: inset, width: CGFloat(pixels) / dimension,
                                             height: CGFloat(pixels) / dimension), in: texture)
        content.filteringMode = .linear
        return content
    }

    private static func sprite(_ content: SKTexture, bounds: CGRect) -> SKSpriteNode {
        let node = SKSpriteNode(texture: content, size: bounds.size)
        node.position = CGPoint(x: bounds.midX, y: bounds.midY)
        return node
    }
}

/// 20° kabartma karoları (generate_relief.swift). Görüntüler ilk gerektiğinde okunur.
enum ReliefTiles {
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        // Yalnız önizleme/test görüntüleri buradan okur; oyun kabartmayı katmandaki dokulardan çizer.
        cache.countLimit = 2
        return cache
    }()

    private static let available: Set<String> = {
        guard let folder = Bundle.module.url(forResource: "Relief", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return Set(files.map { ($0 as NSString).deletingPathExtension })
    }()

    /// Alanla kesişen karoların adı ve yeri (görüntü okunmadan).
    static func tiles(in area: CGRect) -> [(name: String, bounds: CGRect)] {
        let edge: CGFloat = 80
        guard area.maxX >= -720, area.maxY >= -240 else { return [] }
        var result: [(String, CGRect)] = []
        for column in max(0, Int(floor((area.minX + 720) / edge)))...max(0, min(17, Int(floor((area.maxX + 720) / edge)))) {
            for row in max(0, Int(floor((area.minY + 240) / edge)))...max(0, min(6, Int(floor((area.maxY + 240) / edge)))) {
                let bounds = CGRect(x: -720 + CGFloat(column) * edge, y: -240 + CGFloat(row) * edge, width: edge, height: edge)
                if bounds.intersects(area), available.contains("r_\(column)_\(row)") {
                    result.append(("r_\(column)_\(row)", bounds))
                }
            }
        }
        return result
    }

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

    static func image(_ name: String) -> CGImage? {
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
