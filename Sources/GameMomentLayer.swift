import AppKit
import Combine
import QuartzCore
import SwiftUI

/// Savaş, fetih ve barış gösterisinin oyunda kullanılan hali: Core Animation katmanları.
/// Bütün hareket önceden hesaplanmış anahtar karelerle ve parçacık yayıcılarla çizim sunucusunda yürür;
/// ana iş parçacığı gösteri boyunca hiç çalışmaz. (SwiftUI sürümü her karede bütün ekranı yeniden çiziyor,
/// gösteri boyunca haritayı ve emirleri kasıyordu.) Görünüş `GameMomentFrame` ile aynı eğrileri kullanır.
final class GameMomentLayerView: NSView {
    private weak var military: MilitaryController?
    private let interfaceScale: () -> CGFloat
    private var watch: AnyCancellable?
    private var shown: UUID?
    private var root: CALayer?

    init(military: MilitaryController, interfaceScale: @escaping () -> CGFloat) {
        self.military = military
        self.interfaceScale = interfaceScale
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        watch = military.$moment.sink { [weak self] moment in
            DispatchQueue.main.async { self?.present(moment) }
        }
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func present(_ moment: GameMoment?) {
        guard moment?.id != shown else { return }
        root?.removeFromSuperlayer()
        root = nil
        shown = moment?.id
        setAccessibilityElement(moment != nil)
        guard let moment, let host = layer, bounds.width > 10, bounds.height > 10 else {
            if let moment { finish(moment) }
            return
        }
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("\(moment.kicker). \(moment.headline). \(moment.detail)")
        if GameSounds.enabled { GameSounds.play(moment.kind) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let built = MomentLayers.build(moment, size: bounds.size, scale: interfaceScale(),
                                       backing: window?.backingScaleFactor ?? 2,
                                       reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        host.addSublayer(built)
        CATransaction.commit()
        root = built
        DispatchQueue.main.asyncAfter(deadline: .now() + moment.duration) { [weak self] in self?.finish(moment) }
    }

    private func finish(_ moment: GameMoment) {
        guard shown == moment.id || root == nil else { return }
        root?.removeFromSuperlayer()
        root = nil
        military?.finishMoment(moment.id)
    }
}

/// Gösterinin zaman eğrileri: SwiftUI önizlemesi ve katman sürümü aynı değerleri kullanır.
enum MomentCurves {
    static func clamp(_ value: Double) -> Double { min(1, max(0, value)) }
    static func easeOut(_ p: Double) -> Double { 1 - pow(1 - p, 3) }
    static func easeIn(_ p: Double) -> Double { p * p * p }
    static func pulse(_ t: Double, at center: Double, width: Double) -> Double {
        guard t >= center else { return 0 }
        return exp(-(t - center) / width)
    }

    static func fadeOut(_ moment: GameMoment, _ t: Double) -> Double { clamp((moment.duration - t) / 0.55) }

    static func bannerScale(_ kind: GameMoment.Kind, _ t: Double, reduceMotion: Bool) -> Double {
        if reduceMotion { return 1 }
        switch kind {
        case .war:
            // Sert iniş: büyükten küçüğe çarpar, hafifçe geri teper.
            let p = clamp(t / 0.16)
            return t < 0.16 ? 1.55 - 0.6 * easeIn(p) : 0.95 + 0.05 * (1 - exp(-(t - 0.16) * 14))
        case .conquest, .triumph:
            // Yaylanarak büyür: 0,6 → 1,08 → 1.
            return 1 + (0.6 - 1) * exp(-t * 7) * cos(t * 13)
        case .peace:
            return 0.96 + 0.04 * easeOut(clamp(t / 0.9))
        }
    }

    static func bannerShake(_ kind: GameMoment.Kind, _ t: Double, reduceMotion: Bool) -> CGSize {
        guard kind == .war, !reduceMotion else { return .zero }
        let hit = exp(-max(0, t - 0.14) * 9) * (t > 0.14 ? 1 : 0) + exp(-max(0, t - 0.44) * 9) * (t > 0.44 ? 1.2 : 0)
        return CGSize(width: sin(t * 83) * 7 * hit, height: cos(t * 71) * 5 * hit)
    }

    static func bannerOpacity(_ kind: GameMoment.Kind, _ t: Double) -> Double {
        switch kind {
        case .war: clamp(t / 0.08)
        case .conquest, .triumph: clamp(t / 0.12)
        case .peace: easeOut(clamp(t / 0.7))
        }
    }

    static func bannerRise(_ kind: GameMoment.Kind, _ t: Double) -> Double {
        kind == .peace ? 18 * (1 - easeOut(clamp(t / 0.9))) : 0
    }

    static func warBeat(_ t: Double) -> Double {
        pulse(t, at: 0.02, width: 0.16) + pulse(t, at: 0.44, width: 0.18) * 1.1 + pulse(t, at: 1.57, width: 0.25) * 0.6
    }

    static func conquestFlash(_ t: Double) -> Double {
        pulse(t, at: 0.05, width: 0.22) * 0.55 + pulse(t, at: 0.66, width: 0.3) * 0.4
    }

    /// Şeridin ekrandaki merkezi (üstten ölçülür), mantıksal (ölçeklenmemiş) boyutta.
    static func center(in size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2, y: min(size.height * 0.36, size.height / 2 - 40))
    }
}

enum MomentLayers {
    typealias C = MomentCurves

    /// `still` verilirse canlandırma kurulmaz; katmanlar o saniyedeki haliyle durur (önizleme testi için).
    @MainActor static func build(_ moment: GameMoment, size: CGSize, scale: CGFloat, backing: CGFloat, reduceMotion: Bool,
                                 still: Double? = nil) -> CALayer {
        let start = CACurrentMediaTime()
        let duration = moment.duration
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        // Mantıksal boyut (arayüz ölçeği öncesi); SwiftUI sürümü de bu boyutta yerleşir.
        let logical = CGSize(width: size.width / scale, height: size.height / scale)
        let top = C.center(in: logical)
        // Katman koordinatları alttan ölçülür.
        let center = CGPoint(x: top.x * scale, y: size.height - top.y * scale)

        func animate(_ layer: CALayer, _ keyPath: String, fps: Double = 30, until end: Double = duration,
                     discrete: Bool = false, _ value: (Double) -> Any) {
            if let still {
                layer.setValue(value(min(still, end)), forKeyPath: keyPath)
                return
            }
            let steps = max(2, Int(end * fps))
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.values = (0...steps).map { value(end * Double($0) / Double(steps)) }
            animation.keyTimes = (0...steps).map { NSNumber(value: Double($0) / Double(steps)) }
            animation.calculationMode = discrete ? .discrete : .linear
            animation.duration = end
            animation.beginTime = start
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            layer.add(animation, forKey: keyPath)
            layer.setValue(value(0), forKeyPath: keyPath)
        }
        func fill(_ color: NSColor) -> CALayer {
            let layer = CALayer()
            layer.frame = root.bounds
            layer.backgroundColor = color.cgColor
            root.addSublayer(layer)
            return layer
        }
        /// SwiftUI RadialGradient eşdeğeri: renkler başlangıç ve bitiş yarıçapı arasında eşit aralıklı.
        func radial(center: CGPoint, frame: CGRect, from startRadius: CGFloat, to endRadius: CGFloat, colors: [NSColor]) -> CAGradientLayer {
            let layer = CAGradientLayer()
            layer.type = .radial
            layer.frame = frame
            layer.colors = colors.map(\.cgColor)
            let local = CGPoint(x: center.x - frame.minX, y: center.y - frame.minY)
            layer.startPoint = CGPoint(x: local.x / frame.width, y: local.y / frame.height)
            layer.endPoint = CGPoint(x: (local.x + endRadius) / frame.width, y: (local.y + endRadius) / frame.height)
            layer.locations = colors.indices.map { index in
                let radius = startRadius + (endRadius - startRadius) * CGFloat(index) / CGFloat(max(1, colors.count - 1))
                return NSNumber(value: Double(radius / endRadius))
            }
            root.addSublayer(layer)
            return layer
        }
        let longest = max(size.width, size.height)
        let screenCenter = CGPoint(x: size.width / 2, y: size.height / 2)

        switch moment.kind {
        case .war:
            let vignette = radial(center: screenCenter, frame: root.bounds,
                                  from: min(size.width, size.height) * 0.22, to: longest * 0.75,
                                  colors: [.clear, NSColor(srgbRed: 0.35, green: 0.02, blue: 0.02, alpha: 0.55),
                                           NSColor(srgbRed: 0.12, green: 0, blue: 0, alpha: 0.92)])
            animate(vignette, "opacity") { t in Float(min(1, 0.42 * C.clamp(t / 0.2) + 0.5 * C.warBeat(t))) }
            let tint = fill(NSColor(srgbRed: 0.6, green: 0.05, blue: 0.02, alpha: 1))
            animate(tint, "opacity") { t in Float(0.16 * C.warBeat(t)) }
            if !reduceMotion {
                let embers = CALayer()
                embers.frame = root.bounds
                root.addSublayer(embers)
                animate(embers, "opacity") { t in Float(C.clamp(t / 0.6)) }
                let emitter = CAEmitterLayer()
                emitter.frame = root.bounds
                emitter.emitterShape = .line
                emitter.emitterPosition = CGPoint(x: size.width / 2, y: -6)
                emitter.emitterSize = CGSize(width: size.width, height: 0)
                let life: Float = 2.9
                emitter.emitterCells = [particle(color: NSColor(srgbRed: 1, green: 0.72, blue: 0.3, alpha: 1), backing: backing) { cell in
                    cell.birthRate = 46 / life
                    cell.lifetime = life
                    cell.lifetimeRange = 0.7
                    cell.velocity = size.height * 0.72 / CGFloat(life)
                    cell.velocityRange = cell.velocity * 0.3
                    cell.emissionLongitude = .pi / 2
                    cell.emissionRange = 0.12
                    cell.xAcceleration = 0
                    cell.scale = 0.35 * scale
                    cell.scaleRange = 0.18 * scale
                    cell.alphaRange = 0.3
                    cell.alphaSpeed = -0.25
                }]
                // Kor taneleri ilk anda ekranda dağılmış olsun: yayıcı geçmişten başlatılır.
                emitter.beginTime = start - 2.5
                embers.addSublayer(emitter)
            }
            // Sinematik siyah şeritler.
            let bar = size.height * 0.085
            for (index, edge) in [CGFloat(1), -1].enumerated() {
                let strip = CALayer()
                strip.backgroundColor = NSColor.black.cgColor
                strip.bounds = CGRect(x: 0, y: 0, width: size.width, height: bar)
                root.addSublayer(strip)
                let hidden = index == 0 ? size.height + bar / 2 : -bar / 2
                animate(strip, "position") { t in
                    let shown = C.easeOut(C.clamp(t / 0.35))
                    return NSValue(point: CGPoint(x: size.width / 2, y: hidden - edge * bar * shown))
                }
            }
        case .conquest, .triumph:
            let vignette = radial(center: center, frame: root.bounds, from: 120 * scale, to: longest * 0.8,
                                  colors: [NSColor(srgbRed: 0.1, green: 0.07, blue: 0.02, alpha: 0), NSColor.black.withAlphaComponent(0.5)])
            animate(vignette, "opacity") { t in Float(C.clamp(t / 0.3)) }
            let reach = longest * 0.9
            let rays = CALayer()
            rays.bounds = CGRect(x: 0, y: 0, width: reach * 2, height: reach * 2)
            rays.position = center
            rays.contents = rayImage(reach: reach)
            root.addSublayer(rays)
            animate(rays, "opacity") { t in Float(C.clamp(t / 0.35) * (0.8 + 0.2 * sin(t * 3))) }
            if !reduceMotion { animate(rays, "transform.rotation.z") { t in -t * 0.16 } }
            let glowSize = CGSize(width: 720 * scale, height: 440 * scale)
            let glow = radial(center: center, frame: CGRect(x: center.x - glowSize.width / 2, y: center.y - glowSize.height / 2,
                                                            width: glowSize.width, height: glowSize.height),
                              from: 0, to: 360 * scale,
                              colors: [NSColor(srgbRed: 1, green: 0.82, blue: 0.45, alpha: 0.38), .clear])
            glow.endPoint = CGPoint(x: 1, y: 1)
            animate(glow, "opacity") { t in Float(C.clamp(t / 0.3)) }
            let flash = fill(NSColor(srgbRed: 1, green: 0.9, blue: 0.62, alpha: 1))
            animate(flash, "opacity") { t in Float(C.conquestFlash(t)) }
        case .peace:
            let light = radial(center: center, frame: root.bounds, from: 40 * scale, to: longest * 0.7,
                               colors: [NSColor(srgbRed: 1, green: 0.97, blue: 0.86, alpha: 0.34),
                                        NSColor(srgbRed: 0.75, green: 0.85, blue: 0.95, alpha: 0.10), .clear])
            animate(light, "opacity") { t in Float(C.easeOut(C.clamp(t / 0.8))) }
            if !reduceMotion {
                let emitter = CAEmitterLayer()
                emitter.frame = root.bounds
                emitter.emitterShape = .line
                emitter.emitterPosition = CGPoint(x: center.x, y: center.y - 160 * scale)
                emitter.emitterSize = CGSize(width: size.width * 0.7, height: 0)
                emitter.emitterCells = [particle(color: NSColor(srgbRed: 1, green: 0.96, blue: 0.8, alpha: 0.7), backing: backing) { cell in
                    cell.birthRate = 9
                    cell.lifetime = 3.4
                    cell.lifetimeRange = 0.5
                    cell.velocity = 75 * scale
                    cell.velocityRange = 35 * scale
                    cell.emissionLongitude = .pi / 2
                    cell.emissionRange = 0.2
                    cell.scale = 0.3 * scale
                    cell.scaleRange = 0.12 * scale
                    cell.alphaSpeed = -0.2
                }]
                emitter.beginTime = start - 0.6
                root.addSublayer(emitter)
            }
        }

        // Şerit: bir kez resme çevrilir, sonra yalnız ölçek, kayma ve saydamlık değişir.
        if let plate = bannerImage(moment, width: min(600, logical.width - 48), scale: scale, backing: backing) {
            let banner = CALayer()
            banner.contents = plate.image
            banner.contentsScale = backing
            banner.bounds = CGRect(origin: .zero, size: plate.size)
            banner.position = center
            root.addSublayer(banner)
            let kind = moment.kind
            animate(banner, "transform", fps: 60) { t in
                let shake = C.bannerShake(kind, t, reduceMotion: reduceMotion)
                let factor = CGFloat(C.bannerScale(kind, t, reduceMotion: reduceMotion))
                var transform = CATransform3DMakeTranslation(shake.width * scale, -(shake.height + C.bannerRise(kind, t)) * scale, 0)
                transform = CATransform3DScale(transform, factor, factor, 1)
                return NSValue(caTransform3D: transform)
            }
            animate(banner, "opacity") { t in Float(C.bannerOpacity(kind, t)) }
        }

        // Fetih kıvılcımları: ilk vuruşta ve fanfarın tepe notasında iki patlama; şeridin önünde.
        if moment.kind.glorious, !reduceMotion {
            let emitter = CAEmitterLayer()
            emitter.frame = root.bounds
            emitter.emitterShape = .point
            emitter.emitterPosition = center
            let gold = NSColor(srgbRed: 1, green: 0.88, blue: 0.55, alpha: 1)
            emitter.emitterCells = [particle(color: gold, backing: backing) { cell in
                cell.birthRate = 1800
                cell.lifetime = 1.7
                cell.lifetimeRange = 0.5
                cell.velocity = 300 * scale
                cell.velocityRange = 170 * scale
                cell.emissionRange = .pi * 2
                cell.yAcceleration = -260 * scale
                cell.scale = 0.45 * scale
                cell.scaleRange = 0.2 * scale
                cell.scaleSpeed = -0.15 * scale
                cell.alphaSpeed = -0.55
                cell.greenRange = 0.1
                cell.blueRange = 0.2
            }]
            root.addSublayer(emitter)
            // Her patlama ~0,05 sn sürer (≈90 kıvılcım).
            animate(emitter, "birthRate", fps: 100, until: 0.75, discrete: true) { t in
                Float((t < 0.05 || (t >= 0.62 && t < 0.67)) ? 1 : 0)
            }
            if still == nil { emitter.birthRate = 0 }
        }

        animate(root, "opacity") { t in Float(C.fadeOut(moment, t)) }
        return root
    }

    private static func particle(color: NSColor, backing: CGFloat, configure: (CAEmitterCell) -> Void) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = dot
        cell.color = color.cgColor
        configure(cell)
        return cell
    }

    /// Yumuşak kenarlı parıltı tanesi (bir kez çizilir).
    private static let dot: CGImage? = {
        let side = 24
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let middle = CGPoint(x: side / 2, y: side / 2)
        let colors = [CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.3),
                      CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.4, 1]) {
            context.drawRadialGradient(gradient, startCenter: middle, startRadius: 0, endCenter: middle,
                                       endRadius: CGFloat(side) / 2, options: [])
        }
        return context.makeImage()
    }()

    /// Fetih ışınları: 18 kama, merkezden dışa sönen altın ışık. Yarım çözünürlükte bir kez çizilir.
    private static var rayCache: (reach: CGFloat, image: CGImage)?
    private static func rayImage(reach: CGFloat) -> CGImage? {
        if let rayCache, rayCache.reach == reach { return rayCache.image }
        let side = Int(reach)   // 2×reach nokta, yarım çözünürlük
        guard side > 0, let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let unit = CGFloat(side) / (reach * 2)
        let middle = CGPoint(x: CGFloat(side) / 2, y: CGFloat(side) / 2)
        let colors = [CGColor(srgbRed: 1, green: 0.86, blue: 0.5, alpha: 0.16), CGColor(srgbRed: 1, green: 0.86, blue: 0.5, alpha: 0)] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) else { return nil }
        for index in 0..<18 {
            let angle = Double(index) / 18 * 2 * .pi
            let spread = 0.07 + 0.03 * Double((index * 7_919) % 10) / 10
            let far = reach * unit
            context.saveGState()
            context.move(to: middle)
            context.addLine(to: CGPoint(x: middle.x + cos(angle - spread) * far, y: middle.y + sin(angle - spread) * far))
            context.addLine(to: CGPoint(x: middle.x + cos(angle + spread) * far, y: middle.y + sin(angle + spread) * far))
            context.closePath()
            context.clip()
            context.drawRadialGradient(gradient, startCenter: middle, startRadius: 40 * unit, endCenter: middle,
                                       endRadius: reach * 0.5 * unit, options: [.drawsBeforeStartLocation])
            context.restoreGState()
        }
        guard let image = context.makeImage() else { return nil }
        rayCache = (reach, image)
        return image
    }

    /// Şerit levhası, gölgeleriyle birlikte tek resim olarak (arayüz ölçeği ve ekran yoğunluğunda).
    @MainActor
    private static func bannerImage(_ moment: GameMoment, width: CGFloat, scale: CGFloat,
                                    backing: CGFloat) -> (image: CGImage, size: CGSize)? {
        let margin: CGFloat = 48
        let renderer = ImageRenderer(content: MomentPlate(moment: moment).frame(width: width).padding(margin))
        renderer.scale = backing * scale
        guard let image = renderer.cgImage else { return nil }
        return (image, CGSize(width: CGFloat(image.width) / backing, height: CGFloat(image.height) / backing))
    }
}
