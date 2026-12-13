import AppKit
import SpriteKit

final class MapHoverCard: SKNode {
    private let plate = SKShapeNode()
    private let badge = SKShapeNode(rectOf: CGSize(width: 11, height: 11), cornerRadius: 2)
    private let title = SKLabelNode(fontNamed: MapArtwork.atlasDisplayFont)
    private let summary = SKLabelNode(fontNamed: AtlasFonts.interfaceMedium)
    private var regionID: Int?
    private var scenario: MapScenario?
    private var previousTerritory: ScenarioTerritory?
    private var previousPreview: String?
    private var width: CGFloat = 0
    private var height: CGFloat = 49
    private let intelligence = SKLabelNode(fontNamed: AtlasFonts.interfaceMedium)

    override init() {
        super.init()
        zPosition = 20
        isHidden = true
        Parchment.style(plate)
        addChild(plate)
        badge.position = CGPoint(x: 15, y: 32)
        badge.strokeColor = Parchment.ink.withAlphaComponent(0.40)
        badge.lineWidth = 0.65
        badge.zPosition = 1
        addChild(badge)

        for (label, point, size, color) in [
            (title, CGPoint(x: 27, y: 32), CGFloat(13), Parchment.ink),
            (summary, CGPoint(x: 12, y: 13), CGFloat(10), Parchment.muted)
        ] {
            label.position = point
            label.fontSize = size
            label.fontColor = color
            label.horizontalAlignmentMode = .left
            label.verticalAlignmentMode = .center
            label.zPosition = 1
            addChild(label)
        }
        intelligence.lineBreakMode = .byTruncatingTail
        intelligence.preferredMaxLayoutWidth = 237
        intelligence.fontSize = 10
        intelligence.fontColor = Parchment.muted
        intelligence.horizontalAlignmentMode = .left
        intelligence.verticalAlignmentMode = .center
        intelligence.position = CGPoint(x: 12, y: 12)
        intelligence.zPosition = 1
        addChild(intelligence)
        title.lineBreakMode = .byTruncatingTail
        title.preferredMaxLayoutWidth = 225
    }

    required init?(coder: NSCoder) { nil }

    func show(_ territory: ScenarioTerritory, regionID: Int, scenario: MapScenario, preview: String? = nil, near point: CGPoint,
              available: CGRect, avoiding exclusions: [CGRect]) {
        if self.regionID != regionID || self.scenario != scenario || previousPreview != preview || previousTerritory?.name != territory.name || previousTerritory?.owner != territory.owner || previousTerritory?.color != territory.color {
            self.regionID = regionID
            self.scenario = scenario
            title.text = territory.name
            previousPreview = preview
            previousTerritory = territory
            let lines = preview?.split(separator: "\n", maxSplits: 1)
            summary.text = lines?.first.map(String.init) ?? territory.owner
            intelligence.text = lines.flatMap { $0.count > 1 ? String($0[1]) : nil }
            height = intelligence.text == nil ? 49 : 65
            let shift = height - 49
            badge.position.y = 32 + shift
            title.position.y = 32 + shift
            summary.position.y = 13 + shift
            summary.lineBreakMode = .byTruncatingTail
            summary.preferredMaxLayoutWidth = 237
            badge.fillColor = territory.color
            width = min(266, max(115, title.frame.width + 40, summary.frame.width + 24, intelligence.frame.width + 24))
            let rect = CGRect(x: 0, y: 0, width: width, height: height)
            plate.path = CGPath(roundedRect: rect, cornerWidth: 7, cornerHeight: 7, transform: nil)
        }
        let shownWidth = width * xScale
        let shownHeight = height * yScale
        let offsets = [(14.0, -shownHeight - 12), (-shownWidth - 14, -shownHeight - 12),
                       (14, 14), (-shownWidth - 14, 14)]
        for (dx, dy) in offsets {
            let frame = CGRect(x: point.x + dx, y: point.y + dy, width: shownWidth, height: shownHeight)
            if available.contains(frame), !exclusions.contains(where: { $0.intersects(frame) }) {
                position = frame.origin
                isHidden = false
                return
            }
        }
        isHidden = true
    }
}
