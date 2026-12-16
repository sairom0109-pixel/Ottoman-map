import AppKit
import SpriteKit

final class MilitaryMapOrders: SKNode {
    // İkmal hattı: koyu zemin üstünde durumuna göre renklenen noktalı çizgi ve kaynakta depo halkası.
    private let supplyCasing = SKShapeNode()
    private let supplyLine = SKShapeNode()
    private let supplyDepot = SKShapeNode(circleOfRadius: 5)
    // Yürüyüş oku: koyu gölge, akan pirinç kesik çizgi, ara duraklar ve uçta ok başı.
    private let routeCasing = SKShapeNode()
    private let route = SKShapeNode()
    private let waypoints = SKShapeNode()
    private let arrowHead = SKShapeNode()
    private let arrival = SKNode()
    private let confirmation = SKShapeNode()
    private let reason = SKNode()
    private var selection: Int?
    private var stops: [CGPoint] = []
    private var remainingDays: Int?
    private var supplyPoints: [CGPoint] = []
    private var supplyTone = SupplyTone.good
    private var scale: CGFloat = 1

    enum SupplyTone {
        case good, strained, broken

        init(_ report: ArmySupply) {
            self = report.supportsAdvance ? .good : report.coverage >= 0.4 ? .strained : .broken
        }

        var color: NSColor {
            switch self {
            case .good: NSColor(srgbRed: 0.45, green: 0.80, blue: 0.66, alpha: 1)
            case .strained: NSColor(srgbRed: 0.95, green: 0.74, blue: 0.36, alpha: 1)
            case .broken: NSColor(srgbRed: 0.93, green: 0.42, blue: 0.36, alpha: 1)
            }
        }
    }

    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    override init() {
        super.init()
        route.name = "army.route"
        confirmation.name = "army.order-confirmation"
        reason.name = "army.order-reason"
        supplyLine.name = "army.supply"
        arrival.name = "army.arrival"

        supplyCasing.strokeColor = MapArtwork.ink.withAlphaComponent(0.55)
        supplyCasing.lineCap = .round
        supplyLine.lineCap = .round
        supplyDepot.lineWidth = 1.6
        supplyDepot.isHidden = true
        for node in [supplyCasing, supplyLine, supplyDepot] { addChild(node) }

        routeCasing.strokeColor = MapArtwork.ink.withAlphaComponent(0.5)
        routeCasing.lineCap = .round
        routeCasing.lineJoin = .round
        route.strokeColor = MapArtwork.brass
        route.lineCap = .butt
        route.lineJoin = .round
        route.strokeShader = flow
        route.zPosition = 1
        waypoints.fillColor = MapArtwork.ivory
        waypoints.strokeColor = MapArtwork.ink.withAlphaComponent(0.8)
        waypoints.zPosition = 2
        arrowHead.fillColor = MapArtwork.brass
        arrowHead.strokeColor = MapArtwork.ink.withAlphaComponent(0.85)
        arrowHead.lineJoin = .round
        arrowHead.zPosition = 2
        arrowHead.isHidden = true
        arrival.zPosition = 3
        arrival.isHidden = true
        for node in [routeCasing, route, waypoints, arrowHead, arrival] { addChild(node) }

        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: -9, y: -9, width: 18, height: 18))
        path.addLines(between: [CGPoint(x: -4, y: 0), CGPoint(x: -1, y: -3), CGPoint(x: 5, y: 4)])
        confirmation.path = path
        confirmation.strokeColor = MapArtwork.brass
        confirmation.lineWidth = 1.35
        confirmation.lineCap = .round
        confirmation.lineJoin = .round
        confirmation.zPosition = 4
        confirmation.isHidden = true
        addChild(confirmation)
        reason.zPosition = 21
    }

    required init?(coder: NSCoder) { nil }

    func attachReason(to camera: SKCameraNode) { camera.addChild(reason) }

    func updateRoute(using engine: MilitaryEngine, player: String?, selected: Int?, showsSupply: Bool = false) {
        let army = selected.flatMap { engine.state.armies[$0] }.flatMap { $0.owner == player ? $0 : nil }
        var supply: [CGPoint] = []
        if showsSupply, let army, let report = engine.supply(for: army.owner)[army.id], report.route.count > 1 {
            supply = report.route.compactMap { engine.theater.territories[$0]?.center }
            supplyTone = SupplyTone(report)
        }
        if supply != supplyPoints {
            supplyPoints = supply
            redrawSupply()
        }
        if selection != army?.id {
            clearFeedback()
            selection = army?.id
        }
        var points: [CGPoint] = []
        var days: Int?
        if let army, let march = army.cityMarch {
            points = engine.cityMarchPoints(army, march: march)
            days = march.remaining
        } else if let army, let movement = army.movement {
            points = [engine.armyMapOrigin(army)].compactMap { $0 } + movement.stops.compactMap { engine.theater.territories[$0]?.center }
            days = Self.totalDays(engine, army: army, movement: movement)
        }
        guard points != stops || days != remainingDays else { return }
        stops = points
        remainingDays = days
        redrawRoute()
        if points.isEmpty { clearFeedback() }
    }

    /// Kalan toplam gün: sürmekte olan ayağın kalanı ve sonraki durakların yürüyüş süreleri.
    private static func totalDays(_ engine: MilitaryEngine, army: MilitaryArmy, movement: ArmyMovement) -> Int {
        var days = movement.remaining
        var walker = army
        walker.movement = nil
        walker.province = movement.destination
        for stop in movement.route {
            guard let leg = engine.nextMovement(walker, route: [stop]) else { break }
            days += leg.days
            walker.province = stop
        }
        return days
    }

    func resize(to scale: CGFloat) {
        guard self.scale != scale else { return }
        self.scale = scale
        confirmation.setScale(scale)
        arrival.setScale(scale)
        // Yol çizgileri yalnız ölçek belirgin değişince yeniden çizilir (her yakınlaştırma karesinde değil).
        let stroke = MapProjection.strokeScale(scale)
        guard stroke != drawnStrokeScale else { return }
        drawnStrokeScale = stroke
        redrawSupply()
        redrawRoute()
    }
    private var drawnStrokeScale: CGFloat = 0

    // MARK: Yürüyüş

    private func redrawRoute() {
        route.removeAction(forKey: "flow")
        guard stops.count > 1 else {
            for node in [route, routeCasing, waypoints, arrowHead] as [SKShapeNode] { node.path = nil }
            arrowHead.isHidden = true
            arrival.isHidden = true
            return
        }
        let curve = Self.smooth(stops)
        // Ok başı çizginin üstüne binmesin diye çizgi ucundan biraz kısaltılır.
        let tip = stops[stops.count - 1]
        let before = Self.point(on: curve, back: 9 * scale, from: tip)
        let body = Self.smooth(Array(stops.dropLast()) + [before])
        routeCasing.path = body
        routeCasing.lineWidth = 4.6 * scale
        route.lineWidth = 2.1 * scale
        // Kesikler ve akış ekran kartında çizilir (gölgelendirici): yol düz tek çizgi kalır. Yolu işlemcide
        // kesiklere bölmek (uzun yolda binlerce parça) her emirde ve yakınlaştırırken kareleri düşürüyordu.
        route.path = body
        flow.uniformNamed("u_period")?.floatValue = Float(10 * scale)
        flow.uniformNamed("u_speed")?.floatValue = Self.reduceMotion ? 0 : Float(10 * scale / 0.6)

        let dots = CGMutablePath()
        for stop in stops.dropFirst().dropLast() {
            dots.addEllipse(in: CGRect(x: stop.x - 2.6 * scale, y: stop.y - 2.6 * scale, width: 5.2 * scale, height: 5.2 * scale))
        }
        waypoints.path = dots
        waypoints.lineWidth = 0.9 * scale

        let angle = atan2(tip.y - before.y, tip.x - before.x)
        let head = CGMutablePath()
        head.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: -12, y: 6.5), CGPoint(x: -8.5, y: 0), CGPoint(x: -12, y: -6.5)])
        head.closeSubpath()
        var transform = CGAffineTransform(translationX: tip.x, y: tip.y).rotated(by: angle).scaledBy(x: scale, y: scale)
        arrowHead.path = head.copy(using: &transform)
        arrowHead.lineWidth = 1 * scale
        arrowHead.isHidden = false
        drawArrival(at: tip, heading: angle)
    }

    /// Yürüyüş yolunun kesikli akışı: 6 birim çizgi, 4 birim boşluk; desen yol boyunca ileri kayar.
    private let flow: SKShader = {
        let shader = SKShader(source: """
        void main() {
            float d = mod(v_path_distance - u_time * u_speed, u_period);
            float edge = max(u_period * 0.04, 0.0001);
            float on = 1.0 - smoothstep(u_period * 0.6 - edge, u_period * 0.6, d);
            vec4 color = SKDefaultShading();
            gl_FragColor = color * on;
        }
        """)
        shader.uniforms = [SKUniform(name: "u_period", float: 10), SKUniform(name: "u_speed", float: 0)]
        return shader
    }()

    /// Varış etiketi: ok başının yanında küçük plaka, kum saati ve kalan gün.
    private var arrivalShown: (days: Int, right: Bool, width: CGFloat)?

    private func drawArrival(at tip: CGPoint, heading: CGFloat) {
        guard let days = remainingDays else {
            arrival.removeAllChildren()
            arrivalShown = nil
            arrival.isHidden = true
            return
        }
        // Yakınlaştırırken yalnız yeri değişir; plaka (yazı, kum saati) gün sayısı değişmedikçe yeniden kurulmaz.
        let right = cos(heading) >= -0.2
        if let shown = arrivalShown, shown.days == days, shown.right == right, !arrival.children.isEmpty {
            arrival.position = CGPoint(x: tip.x + (right ? 10 : -10 - shown.width) * scale, y: tip.y + 12 * scale)
            arrival.isHidden = false
            return
        }
        arrival.removeAllChildren()
        let text = MapArtwork.text(days <= 1 ? "Yarın varış" : "\(days) gün", size: 10.5, color: MapArtwork.ivory, tracking: 0.06)
        text.horizontalAlignmentMode = .left
        let glass = Self.hourglass()
        let width = ceil(text.frame.width) + 28
        let plateRect = CGRect(x: 0, y: -10, width: width, height: 20)
        let plate = SKShapeNode(rect: plateRect, cornerRadius: 10)
        plate.fillColor = MapArtwork.panelFill
        plate.strokeColor = MapArtwork.brass.withAlphaComponent(0.7)
        plate.lineWidth = 0.8
        let shadow = SKShapeNode(rect: plateRect.offsetBy(dx: 0.6, dy: -1.2), cornerRadius: 10)
        shadow.fillColor = NSColor.black.withAlphaComponent(0.3)
        shadow.strokeColor = .clear
        glass.position = CGPoint(x: 11, y: 0)
        text.position = CGPoint(x: 20, y: 0)
        for (z, node) in [shadow, plate, glass, text].enumerated() {
            node.zPosition = CGFloat(z)
            arrival.addChild(node)
        }
        // Plaka okun gittiği yöne değil, yanına düşer: sağa giden okta sağ üstte, sola gidende sol üstte.
        arrivalShown = (days, right, width)
        arrival.position = CGPoint(x: tip.x + (right ? 10 : -10 - width) * scale, y: tip.y + 12 * scale)
        arrival.isHidden = false
        if !Self.reduceMotion {
            arrival.alpha = 0
            arrival.run(.fadeIn(withDuration: 0.25))
        }
    }

    private static func hourglass() -> SKShapeNode {
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: -3.5, y: 5), CGPoint(x: 3.5, y: 5), CGPoint(x: -3.5, y: -5), CGPoint(x: 3.5, y: -5)])
        path.closeSubpath()
        let glass = SKShapeNode(path: path)
        glass.strokeColor = MapArtwork.brass
        glass.fillColor = MapArtwork.brass.withAlphaComponent(0.35)
        glass.lineWidth = 1
        glass.lineJoin = .round
        return glass
    }

    // MARK: İkmal

    private func redrawSupply() {
        guard supplyPoints.count > 1 else {
            supplyLine.path = nil
            supplyCasing.path = nil
            supplyDepot.isHidden = true
            return
        }
        let curve = Self.smooth(supplyPoints)
        let color = supplyTone.color
        supplyCasing.path = curve
        supplyCasing.lineWidth = 4.4 * scale
        supplyLine.path = curve.copy(dashingWithPhase: 0, lengths: [0.1 * scale, 5 * scale])
        supplyLine.lineWidth = 2.6 * scale
        supplyLine.strokeColor = color
        let depot = supplyPoints[0]
        supplyDepot.position = depot
        supplyDepot.setScale(scale)
        supplyDepot.strokeColor = color
        supplyDepot.fillColor = MapArtwork.ink.withAlphaComponent(0.7)
        supplyDepot.isHidden = false
        supplyDepot.removeAllActions()
        if supplyTone == .broken, !Self.reduceMotion {
            supplyLine.run(.repeatForever(.sequence([.fadeAlpha(to: 0.45, duration: 0.7), .fadeAlpha(to: 1, duration: 0.7)])))
        } else {
            supplyLine.removeAllActions()
            supplyLine.alpha = 1
        }
    }

    // MARK: Geometri

    /// Duraklardan geçen yumuşak eğri (Catmull–Rom, ikinci dereceden parçalarla).
    static func smooth(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            if points.count == 2 { path.addLine(to: points[1]) }
            return path
        }
        for index in 0..<(points.count - 1) {
            let p0 = points[max(0, index - 1)], p1 = points[index]
            let p2 = points[index + 1], p3 = points[min(points.count - 1, index + 2)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        return path
    }

    /// Eğrinin sonundan geriye `back` kadar uzaktaki nokta (yaklaşık: son parçanın yönü).
    private static func quadratic(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint) -> [CGPoint] {
        (1...12).map { step -> CGPoint in
            let t = CGFloat(step) / 12
            let u: CGFloat = 1 - t
            let a: CGFloat = u * u, b: CGFloat = 2 * u * t, c: CGFloat = t * t
            return CGPoint(x: a * p0.x + b * p1.x + c * p2.x, y: a * p0.y + b * p1.y + c * p2.y)
        }
    }

    private static func cubic(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint) -> [CGPoint] {
        (1...12).map { step -> CGPoint in
            let t = CGFloat(step) / 12
            let u: CGFloat = 1 - t
            let a: CGFloat = u * u * u, b: CGFloat = 3 * u * u * t
            let c: CGFloat = 3 * u * t * t, d: CGFloat = t * t * t
            let x: CGFloat = a * p0.x + b * p1.x + c * p2.x + d * p3.x
            let y: CGFloat = a * p0.y + b * p1.y + c * p2.y + d * p3.y
            return CGPoint(x: x, y: y)
        }
    }

    /// Uçtan `back` kadar geride (düz çizgi uzaklığıyla) eğrinin üstündeki ilk nokta. Eğri, yolu birim
    /// kesiklere bölmek yerine (uzun yolda binlerce parça) eğri başına 12 noktayla düzleştirilir.
    private static func point(on curve: CGPath, back: CGFloat, from tip: CGPoint) -> CGPoint {
        var samples: [CGPoint] = []
        var current = CGPoint.zero
        curve.applyWithBlock { element in
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint:
                current = points[0]
                samples.append(current)
            case .addLineToPoint:
                current = points[0]
                samples.append(current)
            case .addQuadCurveToPoint:
                samples += quadratic(current, points[0], points[1])
                current = points[1]
            case .addCurveToPoint:
                samples += cubic(current, points[0], points[1], points[2])
                current = points[2]
            default:
                break
            }
        }
        // Son noktadan geriye: uzaklığı `back`i geçen ilk parçada tam yeri bul.
        var previous = samples.last ?? tip
        for sample in samples.reversed().dropFirst() {
            let distance = hypot(sample.x - tip.x, sample.y - tip.y)
            if distance >= back {
                let before = hypot(previous.x - tip.x, previous.y - tip.y)
                let t = distance > before ? (back - before) / (distance - before) : 1
                return CGPoint(x: previous.x + (sample.x - previous.x) * t, y: previous.y + (sample.y - previous.y) * t)
            }
            previous = sample
        }
        return samples.first ?? tip
    }

    // MARK: Geri bildirim

    func showConfirmation(at point: CGPoint) {
        clearFeedback()
        confirmation.position = point
        confirmation.isHidden = false
        expire(confirmation, after: 0.85)
    }

    func showReason(_ message: String, near point: CGPoint, in frame: CGRect, avoiding exclusions: [CGRect]) {
        clearFeedback()
        let text = MapArtwork.text(message, size: 12, color: MapArtwork.ivory)
        text.numberOfLines = 2
        text.preferredMaxLayoutWidth = max(80, min(320, frame.width - 36))
        let plateBounds = text.frame.insetBy(dx: -10, dy: -6)
        let plate = SKShapeNode(rect: plateBounds, cornerRadius: 5)
        plate.fillColor = MapArtwork.panelFill
        plate.strokeColor = MapArtwork.panelEdge
        plate.lineWidth = 0.75
        text.zPosition = 1
        let x = min(frame.maxX - plateBounds.maxX - 8, max(frame.minX - plateBounds.minX + 8, point.x))
        let locations = [CGPoint(x: x, y: point.y + 27), CGPoint(x: x, y: point.y - 27),
                         CGPoint(x: 0, y: 0), CGPoint(x: 0, y: frame.minY + 62)]
        guard let origin = locations.first(where: {
            let rect = plateBounds.offsetBy(dx: $0.x, dy: $0.y)
            return frame.contains(rect) && !exclusions.contains { $0.intersects(rect) }
        }) else { return }
        reason.position = origin
        reason.addChild(plate)
        reason.addChild(text)
        reason.isHidden = false
        expire(reason, after: 2.1)
    }

    func clearFeedback() {
        for node in [confirmation, reason] {
            node.removeAllActions()
            node.isHidden = true
            node.alpha = 1
        }
        reason.removeAllChildren()
    }

    private func expire(_ node: SKNode, after duration: TimeInterval) {
        let fade = Self.reduceMotion ? 0 : 0.15
        node.run(.sequence([.wait(forDuration: duration - fade), .fadeOut(withDuration: fade), .hide()]))
    }
}
