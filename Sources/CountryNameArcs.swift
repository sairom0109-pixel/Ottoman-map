import AppKit
import CoreText
import SpriteKit

/// AoH3 tarzı ülke adları: yazı ülkenin gövdesi boyunca hafifçe kıvrılır ve haritayla birlikte
/// büyüyüp küçülür. Uzaktan bakınca okunur, çok yakında (ülke ekranı doldurunca) silikleşir.
enum CountryNameArc {
    struct Fit {
        /// Yazının oturduğu eğri (harita birimi, soldan sağa), yazı uzunluğu kadar.
        let curve: [CGPoint]
        /// Büyük harf yüksekliğinin dayandığı yazı boyutu (harita birimi).
        let fontSize: CGFloat
    }

    struct Metrics {
        let advances: [CGFloat] // 1 birim yazı boyutunda her harfin genişliği
        let capHeight: CGFloat
        let tracking: CGFloat
        var width: CGFloat { advances.reduce(0, +) + tracking * CGFloat(max(0, advances.count - 1)) }
    }

    static func metrics(_ text: String, fontName: String, tracking: CGFloat) -> Metrics {
        let font = CTFontCreateWithName(fontName as CFString, 100, nil)
        let advances = text.map { character -> CGFloat in
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: String(character), attributes: [.font: font]))
            return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / 100
        }
        return Metrics(advances: advances, capHeight: CTFontGetCapHeight(font) / 100, tracking: tracking)
    }

    /// Ülkenin en uzun ve en kalın gövdesini bulur, oraya hafif kavisli bir yazı eğrisi oturtur.
    static func fit(_ metrics: Metrics, ring: [CGPoint]) -> Fit? {
        guard ring.count >= 3, metrics.width > 0 else { return nil }
        let path = CGMutablePath()
        path.addLines(between: ring)
        path.closeSubpath()
        let bounds = path.boundingBoxOfPath
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let cell = max(bounds.width, bounds.height) / 140
        let columns = Int(ceil(bounds.width / cell)) + 4, rows = Int(ceil(bounds.height / cell)) + 4
        var mask = [UInt8](repeating: 0, count: columns * rows)
        guard let context = CGContext(data: &mask, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        context.scaleBy(x: 1 / cell, y: 1 / cell)
        context.translateBy(x: -(bounds.minX - 2 * cell), y: -(bounds.minY - 2 * cell))
        context.addPath(path)
        context.setFillColor(gray: 1, alpha: 1)
        context.fillPath()
        // CGContext satırları aşağıdan yukarı yazar: satır 0 en alttaki y.
        func origin(_ i: Int, _ j: Int) -> CGPoint {
            CGPoint(x: bounds.minX + (CGFloat(i) - 1.5) * cell, y: bounds.minY + (CGFloat(rows - 1 - j) - 1.5) * cell)
        }

        // Kenara uzaklık (3-4 chamfer), hücre biriminde.
        let large = Int32.max / 4
        var distance = mask.map { $0 > 127 ? large : 0 }
        for j in 0..<rows {
            for i in 0..<columns where distance[j * columns + i] > 0 {
                var best = distance[j * columns + i]
                if i > 0 { best = min(best, distance[j * columns + i - 1] + 3) }
                if j > 0 {
                    best = min(best, distance[(j - 1) * columns + i] + 3)
                    if i > 0 { best = min(best, distance[(j - 1) * columns + i - 1] + 4) }
                    if i < columns - 1 { best = min(best, distance[(j - 1) * columns + i + 1] + 4) }
                }
                distance[j * columns + i] = best
            }
        }
        for j in stride(from: rows - 1, through: 0, by: -1) {
            for i in stride(from: columns - 1, through: 0, by: -1) where distance[j * columns + i] > 0 {
                var best = distance[j * columns + i]
                if i < columns - 1 { best = min(best, distance[j * columns + i + 1] + 3) }
                if j < rows - 1 {
                    best = min(best, distance[(j + 1) * columns + i] + 3)
                    if i < columns - 1 { best = min(best, distance[(j + 1) * columns + i + 1] + 4) }
                    if i > 0 { best = min(best, distance[(j + 1) * columns + i - 1] + 4) }
                }
                distance[j * columns + i] = best
            }
        }
        func inside(_ point: CGPoint) -> CGFloat {
            let i = Int(((point.x - bounds.minX) / cell + 1.5).rounded())
            let j = rows - 1 - Int(((point.y - bounds.minY) / cell + 1.5).rounded())
            guard i >= 0, j >= 0, i < columns, j < rows else { return 0 }
            return CGFloat(distance[j * columns + i]) / 3 * cell
        }

        func tilt(_ degrees: CGFloat) -> CGFloat { 1 - 0.12 * abs(degrees) / 40 }
        struct Candidate { let angle: CGFloat; let points: [(u: CGFloat, v: CGFloat, d: CGFloat)]; let font: CGFloat }
        var candidates: [Candidate] = []
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        for degrees in stride(from: -40, through: 40, by: 5) {
            let angle = CGFloat(degrees) * .pi / 180
            let c = cos(angle), s = sin(angle)
            // Eksen boyunca her dilimde en derin hücre: ülkenin omurgası.
            var ridge: [Int: (v: CGFloat, d: CGFloat)] = [:]
            for j in 0..<rows {
                for i in 0..<columns where distance[j * columns + i] > 0 {
                    let p = origin(i, j)
                    let x = p.x - center.x, y = p.y - center.y
                    let u = Int(((x * c + y * s) / cell).rounded(.down))
                    let d = CGFloat(distance[j * columns + i]) / 3 * cell
                    if d > ridge[u]?.d ?? 0 { ridge[u] = (-x * s + y * c, d) }
                }
            }
            guard let low = ridge.keys.min(), let high = ridge.keys.max() else { continue }
            var best: Candidate?
            for start in low...high {
                guard ridge[start] != nil else { continue }
                var thinnest = CGFloat.greatestFiniteMagnitude
                var previous = ridge[start]!.v
                for end in start...high {
                    // Omurga sıçrarsa (iki ayrı kol) aralık burada biter.
                    guard let step = ridge[end], abs(step.v - previous) < 4 * cell else { break }
                    previous = step.v
                    thinnest = min(thinnest, step.d)
                    let length = CGFloat(end - start + 1) * cell
                    let byLength: CGFloat = length * 0.9 / metrics.width
                    let byThickness: CGFloat = thinnest / (metrics.capHeight * 0.68)
                    let font: CGFloat = min(byLength, byThickness)
                    // Yatay yazı tercih edilir.
                    let score: CGFloat = font * tilt(CGFloat(degrees))
                    let bestScore: CGFloat = best.map { $0.font * tilt(CGFloat(degrees)) } ?? 0
                    if score > bestScore {
                        var points: [(u: CGFloat, v: CGFloat, d: CGFloat)] = []
                        for u in start...end {
                            guard let r = ridge[u] else { continue }
                            points.append((u: (CGFloat(u) + 0.5) * cell, v: r.v, d: r.d))
                        }
                        best = Candidate(angle: angle, points: points, font: font)
                    }
                }
            }
            if let best { candidates.append(best) }
        }
        // En iyi adaydan başlayarak, yazı bandı ülkenin içinde kalan ilk eğri seçilir.
        let ordered = candidates.sorted { $0.font * tilt($0.angle * 180 / .pi) > $1.font * tilt($1.angle * 180 / .pi) }
        for candidate in ordered where candidate.points.count >= 3 {
            if let fit = attempt(candidate) { return fit }
        }
        return nil

        func attempt(_ candidate: Candidate) -> Fit? {

        // Omurgaya ağırlıklı ikinci derece eğri: v = a + b·u + c·u².
        let u0 = candidate.points.map(\.u).reduce(0, +) / CGFloat(candidate.points.count)
        var sums = [CGFloat](repeating: 0, count: 7)
        for point in candidate.points {
            let u = point.u - u0, w = point.d * point.d
            sums[0] += w; sums[1] += w * u; sums[2] += w * u * u; sums[3] += w * u * u * u; sums[4] += w * u * u * u * u
            sums[5] += w * point.v; sums[6] += w * u * point.v
        }
        var s2v: CGFloat = 0
        for point in candidate.points { let u = point.u - u0; s2v += point.d * point.d * u * u * point.v }
        let solved = solve3([[sums[0], sums[1], sums[2]], [sums[1], sums[2], sums[3]], [sums[2], sums[3], sums[4]]],
                            [sums[5], sums[6], s2v])
        let half = (candidate.points.last!.u - candidate.points.first!.u) / 2
        var a = solved?[0] ?? candidate.points.map(\.v).reduce(0, +) / CGFloat(candidate.points.count)
        var b = solved?[1] ?? 0
        var curvature = solved?[2] ?? 0
        // Eğim ve kavis sınırlı: yazı yumuşak bir yay olarak kalır.
        b = max(-0.35, min(0.35, b))
        let maxSag = 0.14 * half
        if half > 0 { curvature = max(-maxSag / (half * half), min(maxSag / (half * half), curvature)) }
        if !a.isFinite { a = 0 }

        let c = cos(candidate.angle), s = sin(candidate.angle)
        func world(_ u: CGFloat) -> CGPoint {
            let du = u - u0
            let v = a + b * du + curvature * du * du
            return CGPoint(x: center.x + u * c - v * s, y: center.y + u * s + v * c)
        }
        func straight(_ u: CGFloat) -> CGPoint {
            let du = u - u0
            let v = a + b * du
            return CGPoint(x: center.x + u * c - v * s, y: center.y + u * s + v * c)
        }
        let middle = (candidate.points.first!.u + candidate.points.last!.u) / 2
        // Omurganın en kalın yeri de denenir (L biçimli ülkelerde orta nokta kıyıya düşebilir).
        let thickest = candidate.points.max { $0.d < $1.d }?.u ?? middle
        var font = candidate.font
        for _ in 0..<12 {
            let length = font * metrics.width
            let band = font * metrics.capHeight * 0.62
            for shape in [world, straight] as [(CGFloat) -> CGPoint] {
                for focus in [middle, (middle + thickest) / 2, thickest] {
                    let samples = 48
                    let curve = (0...samples).map { shape(focus - length / 2 + length * CGFloat($0) / CGFloat(samples)) }
                    // Yazı bandının tamamı ülkenin içinde kalmalı.
                    if curve.allSatisfy({ inside($0) >= band }) { return Fit(curve: curve, fontSize: font) }
                }
            }
            font *= 0.9
        }
        return nil
        }
    }

    private static func solve3(_ m: [[CGFloat]], _ r: [CGFloat]) -> [CGFloat]? {
        func det(_ a: [[CGFloat]]) -> CGFloat {
            a[0][0] * (a[1][1] * a[2][2] - a[1][2] * a[2][1])
                - a[0][1] * (a[1][0] * a[2][2] - a[1][2] * a[2][0])
                + a[0][2] * (a[1][0] * a[2][1] - a[1][1] * a[2][0])
        }
        let d = det(m)
        guard abs(d) > 1e-12 else { return nil }
        return (0..<3).map { column in
            var replaced = m
            for row in 0..<3 { replaced[row][column] = r[row] }
            return det(replaced) / d
        }
    }

    /// Eğri boyunca harf harf çizilmiş saydam doku ve kapladığı harita dikdörtgeni.
    /// Harf görüntüleri: her harf bir kez, sabit çözünürlükte çizilir ve bütün ülke adlarında paylaşılır.
    /// (Eskiden her ad, ülkenin bütün yayını kapsayan büyük bir resme çiziliyordu: 115 ad ~1,4 GB bellek.)
    private static var glyphs: [String: SKTexture] = [:]
    private static let glyphLock = NSLock()
    /// Harf yüksekliği birimi (piksel): ekranda ~100 pt'ye kadar keskin kalır.
    static let glyphResolution: CGFloat = 192

    private static func glyph(_ character: Character, fontName: String, ink: NSColor, capHeight: CGFloat,
                              advance: CGFloat) -> (SKTexture, CGSize)? {
        let r = glyphResolution
        let pad = (0.4 * r).rounded(.up)
        let width = Int(ceil(advance * r + 2 * pad)), height = Int(ceil(2 * r))
        let key = "\(fontName)|\(character)|\(width)"
        glyphLock.lock()
        defer { glyphLock.unlock() }
        if let texture = glyphs[key] { return (texture, CGSize(width: width, height: height)) }
        guard width > 0, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setShouldAntialias(true)
        context.setShouldSmoothFonts(false)
        // Harfin ortası görüntünün ortasında; eskisi gibi yumuşak koyu gölge.
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        context.setShadow(offset: CGSize(width: 0, height: -r * 0.05), blur: r * 0.22,
                          color: NSColor(white: 0, alpha: 0.55).cgColor)
        let ctFont = CTFontCreateWithName(fontName as CFString, r, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: String(character), attributes: [.font: ctFont, .foregroundColor: ink]))
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: -advance * r / 2, y: -capHeight * r / 2)
        CTLineDraw(line, context)
        guard let image = context.makeImage() else { return nil }
        let texture = SKTexture(cgImage: image)
        texture.filteringMode = .linear
        glyphs[key] = texture
        return (texture, CGSize(width: width, height: height))
    }

    /// Adı eğri boyunca harf harf yerleştirir; harfler paylaşılan küçük görüntülerdir.
    static func build(_ text: String, metrics: Metrics, fit: Fit, fontName: String, ink: NSColor) -> (SKNode, CGRect)? {
        let curve = fit.curve
        guard curve.count > 1 else { return nil }
        var lengths: [CGFloat] = [0]
        for index in 1..<curve.count {
            lengths.append(lengths[index - 1] + hypot(curve[index].x - curve[index - 1].x, curve[index].y - curve[index - 1].y))
        }
        let total = lengths.last ?? 0
        guard total > 0 else { return nil }
        func place(_ distance: CGFloat) -> (CGPoint, CGFloat) {
            let target = max(0, min(total, distance))
            var index = 1
            while index < curve.count - 1 && lengths[index] < target { index += 1 }
            let a = curve[index - 1], b = curve[index]
            let span = max(1e-9, lengths[index] - lengths[index - 1])
            let t = (target - lengths[index - 1]) / span
            return (CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), atan2(b.y - a.y, b.x - a.x))
        }
        let font = fit.fontSize
        var minX = CGFloat.greatestFiniteMagnitude, minY = minX, maxX = -minX, maxY = -minX
        for point in curve {
            minX = min(minX, point.x); maxX = max(maxX, point.x); minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        let frame = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -font * 0.9, dy: -font * 0.9)
        let node = SKNode()
        let scale = font / glyphResolution
        var cursor = (total - font * metrics.width) / 2
        for (character, advance) in zip(text, metrics.advances) {
            let glyphWidth = advance * font
            defer { cursor += glyphWidth + metrics.tracking * font }
            guard !character.isWhitespace else { continue }
            let (point, angle) = place(cursor + glyphWidth / 2)
            guard let (texture, size) = glyph(character, fontName: fontName, ink: ink, capHeight: metrics.capHeight,
                                              advance: advance) else { continue }
            let sprite = SKSpriteNode(texture: texture, size: CGSize(width: size.width * scale, height: size.height * scale))
            sprite.position = point
            sprite.zRotation = angle
            node.addChild(sprite)
        }
        return (node, frame)
    }
}

/// Bütün ülke adlarını taşıyan katman. Görünürlük yazının ekrandaki boyuna göre ayarlanır.
final class CountryNameLayer: SKNode {
    struct Label {
        let name: String
        let owner: String
        let ring: [CGPoint]
        /// Bu ad görünürken yazısı gizlenecek eski (düz) etiketlerin bölge kimlikleri.
        let covers: Set<Int>
    }

    private struct Item {
        let node: SKNode
        let fontSize: CGFloat
        let frame: CGRect
        let owner: String
        let covers: Set<Int>
        /// Harflerin kapladığı küçük kareler (yazı çakışma denetimi için).
        let blocks: [CGRect]
    }

    static let fontName = MapArtwork.atlasDisplayFont
    static let ink = NSColor(srgbRed: 0.98, green: 0.94, blue: 0.84, alpha: 0.9)
    private var items: [Item] = []
    private var signatures: [String: Int] = [:]

    override init() {
        super.init()
        name = "map.countryNames"
    }

    required init?(coder: NSCoder) { nil }

    /// Önceki çizimler saklanır: aynı ad aynı sınır içinde kaldıysa yazı yeniden çizilmez (fetihte takılmayı önler).
    private var rendered: [String: Item] = [:]

    private static func key(_ label: Label) -> String {
        var hasher = Hasher()
        for point in label.ring { hasher.combine(point.x); hasher.combine(point.y) }
        hasher.combine(label.covers)
        return "\(label.name)|\(label.owner)|\(label.ring.count)|\(hasher.finalize())"
    }

    /// Adı ülke şekline sığdırmak ad başına 10–50 ms sürer; fetihte değişen adlar arka planda sığdırılır.
    /// O sırada eski adlar yerinde kalır. İlk açılış (henüz hiç ad yokken) hemen yapılır.
    private var generation = 0
    private static let fitQueue = DispatchQueue(label: "map.countryNames", qos: .userInitiated)
    private typealias Fitted = (metrics: CountryNameArc.Metrics, fit: CountryNameArc.Fit?)

    private static func text(_ label: Label) -> (String, CGFloat) {
        let text = label.name.uppercased(with: Locale(identifier: "tr_TR"))
        // Uzun adlarda harf aralığı daralır, böylece yazı küçülmeden sığar.
        let tracking: CGFloat = text.count >= 22 ? 0.05 : text.count >= 17 ? 0.09 : 0.16
        return (text, tracking)
    }

    private static func fitted(_ label: Label) -> Fitted {
        let (text, tracking) = text(label)
        let metrics = CountryNameArc.metrics(text, fontName: fontName, tracking: tracking)
        return (metrics, CountryNameArc.fit(metrics, ring: label.ring))
    }

    func replace(_ labels: [Label]) {
        generation += 1
        var missing: [String: Label] = [:]
        for label in labels where rendered[Self.key(label)] == nil { missing[Self.key(label)] = label }
        guard !missing.isEmpty, !rendered.isEmpty else {
            install(labels, fits: [:])
            return
        }
        let current = generation
        Self.fitQueue.async { [weak self] in
            let fits = missing.mapValues(Self.fitted)
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == current else { return }
                install(labels, fits: fits)
            }
        }
    }

    private func install(_ labels: [Label], fits: [String: Fitted]) {
        var kept: [String: Item] = [:]
        items = labels.compactMap { label in
            let key = Self.key(label)
            if let item = rendered[key] ?? kept[key] {
                kept[key] = item
                return item
            }
            let (text, _) = Self.text(label)
            let (metrics, fitted) = fits[key] ?? Self.fitted(label)
            guard let fit = fitted,
                  let (node, frame) = CountryNameArc.build(text, metrics: metrics, fit: fit,
                                                           fontName: Self.fontName, ink: Self.ink) else { return nil }
            node.isHidden = true
            node.name = "map.countryName"
            addChild(node)
            let side = fit.fontSize * 1.3
            let step = max(1, fit.curve.count / max(1, Int(metrics.width * 1.2)))
            let blocks = stride(from: 0, to: fit.curve.count, by: step).map {
                CGRect(x: fit.curve[$0].x - side / 2, y: fit.curve[$0].y - side / 2, width: side, height: side)
            }
            let item = Item(node: node, fontSize: fit.fontSize, frame: frame, owner: label.owner, covers: label.covers,
                            blocks: blocks)
            kept[key] = item
            return item
        }
        // Artık kullanılmayan yazılar kaldırılır; aynı yazı iki kez listelendiyse düğüm bir kez kalır.
        let live = Set(items.map { ObjectIdentifier($0.node) })
        for node in children where !live.contains(ObjectIdentifier(node)) { node.removeFromParent() }
        rendered = kept
        installed?()
    }

    /// Yeni adlar yerleşince çağrılır (sahne görünür adları yeniden hesaplasın).
    var installed: (() -> Void)?

    /// Ekran ölçeğine göre adları açar; görünür adların yerini tuttuğu düz etiketleri döndürür.
    @discardableResult
    func update(viewport: CGRect, scale: CGFloat) -> (regions: Set<Int>, owners: Set<String>, blocks: [CGRect]) {
        var regions: Set<Int> = []
        var owners: Set<String> = []
        var blocks: [CGRect] = []
        for item in items {
            let points = item.fontSize / max(scale, 1e-6)
            func step(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
                let t = min(1, max(0, (value - low) / (high - low)))
                return t * t * (3 - 2 * t)
            }
            // 7 pt altında okunmaz, 150 pt üstünde ülke ekranı doldurur: ikisinde de silinir.
            let alpha = isHidden ? 0 : step(points, 7, 10) * (1 - step(points, 100, 150))
            let visible = alpha > 0 && viewport.intersects(item.frame)
            if item.node.isHidden == visible { item.node.isHidden = !visible }
            guard visible else { continue }
            if item.node.alpha != alpha { item.node.alpha = alpha }
            if alpha > 0.3 {
                regions.formUnion(item.covers)
                owners.insert(item.owner)
                blocks += item.blocks
            }
        }
        return (regions, owners, blocks)
    }
}
