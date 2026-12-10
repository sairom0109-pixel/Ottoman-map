import AppKit
import SpriteKit

final class MilitaryMapOrders: SKNode {
    private let supplyLine = SKShapeNode()
    private let route = SKShapeNode()
    private let confirmation = SKShapeNode()
    private let reason = SKNode()
    private var selection: Int?
    private var stops: [CGPoint] = []
    private var scale: CGFloat = 1

    override init() {
        super.init()
        route.name = "army.route"
        confirmation.name = "army.order-confirmation"
        reason.name = "army.order-reason"
        route.strokeColor = MapArtwork.brass.withAlphaComponent(0.84)
        route.lineCap = .round
        supplyLine.name = "army.supply"
        supplyLine.strokeColor = .systemTeal
        addChild(supplyLine)
        addChild(route)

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
        supplyLine.path = nil
        if showsSupply, let army, let report = engine.supply(for: army.owner)[army.id], report.route.count > 1 {
            let path = CGMutablePath()
            path.addLines(between: report.route.compactMap { engine.theater.territories[$0]?.center })
            supplyLine.path = path
        }
        if selection != army?.id {
            clearFeedback()
            selection = army?.id
        }
        var points: [CGPoint] = []
        if let army, let march = army.cityMarch {
            points = engine.cityMarchPoints(army, march: march)
        } else if let army, let movement = army.movement {
            points = [engine.armyMapOrigin(army)].compactMap { $0 } + movement.stops.compactMap { engine.theater.territories[$0]?.center }
        }
        guard points != stops else { return }
        stops = points
        redrawRoute()
        if points.isEmpty { clearFeedback() }
    }

    func resize(to scale: CGFloat) {
        guard self.scale != scale else { return }
        self.scale = scale
        supplyLine.lineWidth = 2 * scale
        confirmation.setScale(scale)
        redrawRoute()
    }

    private func redrawRoute() {
        guard stops.count > 1 else { route.path = nil; return }
        let path = CGMutablePath()
        path.addLines(between: stops)
        route.path = path.copy(dashingWithPhase: 0, lengths: [3 * scale, 6 * scale])
        route.lineWidth = 1.35 * scale
    }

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
        let fade = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.15
        node.run(.sequence([.wait(forDuration: duration - fade), .fadeOut(withDuration: fade), .hide()]))
    }
}
