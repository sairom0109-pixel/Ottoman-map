import AppKit
import SpriteKit

final class MapInfoPanel: SKNode {
    static let preferredWidth: CGFloat = 290
    static let selectedHeight: CGFloat = 290

    enum Action {
        case construction, cityEconomy, cityRecruitment, diplomacy, diplomaticRequest

        var title: String {
            switch self {
            case .construction: "Binalar"
            case .cityEconomy: "İnşaat ve ekonomi"
            case .cityRecruitment: "Alay Kur"
            case .diplomacy: "Diplomasi"
            case .diplomaticRequest: "Fermanı aç"
            }
        }
    }

    private var width = MapInfoPanel.preferredWidth
    private let card = SKShapeNode()
    private let corners = SKShapeNode()
    private let title = SKLabelNode(fontNamed: MapArtwork.atlasDisplayFont)
    private let badge = SKShapeNode(rectOf: CGSize(width: 32, height: 26), cornerRadius: 4)
    private let details = SKNode()
    private let actionButton = SKShapeNode()
    private let actionLabel = SKLabelNode(fontNamed: AtlasFonts.interface)
    private let recruitmentButton = SKShapeNode()
    private let recruitmentLabel = SKLabelNode(fontNamed: AtlasFonts.interface)
    private let owner = SKLabelNode(fontNamed: AtlasFonts.interface)
    private let ownerCaption = SKLabelNode(fontNamed: AtlasFonts.interface)
    private let scenarioDetail = SKLabelNode(fontNamed: MapArtwork.atlasItalicFont)
    private let relationLabel = SKLabelNode(fontNamed: AtlasFonts.interface)
    private let relationReason = SKLabelNode(fontNamed: AtlasFonts.interfaceMedium)
    private let relationRequest = SKLabelNode(fontNamed: AtlasFonts.interface)
    private let economySource = SKLabelNode(fontNamed: AtlasFonts.interfaceMedium)
    private let horizontalRule = SKShapeNode()
    private let verticalRule = SKShapeNode()
    private var slots: [(caption: SKLabelNode, value: SKLabelNode)] = []
    private var metricCount = 0
    private var isCity = false
    #if DEBUG
    var baselineTerritory: ScenarioTerritory? { displayedTerritory }
    #endif
    private var displayedTerritory: ScenarioTerritory?
    private var displayedMessage: String?
    private var displayedAction: Action?
    private var displayedRelation: RelationReadout?

    private(set) var hitBounds = CGRect.zero

    override init() {
        super.init()
        zPosition = 10
        Parchment.style(card)
        addChild(card)
        corners.strokeColor = Parchment.edge.withAlphaComponent(0.75)
        corners.lineWidth = 0.7
        corners.zPosition = 0.5
        addChild(corners)

        title.fontColor = Parchment.ink
        title.horizontalAlignmentMode = .left
        title.verticalAlignmentMode = .center
        title.numberOfLines = 2
        title.zPosition = 2
        addChild(title)

        badge.position = CGPoint(x: 32, y: -35)
        badge.lineWidth = 0.8
        badge.strokeColor = Parchment.ink.withAlphaComponent(0.53)
        badge.zPosition = 2
        addChild(badge)

        details.zPosition = 1
        addChild(details)
        for rule in [horizontalRule, verticalRule] {
            rule.strokeColor = Parchment.muted.withAlphaComponent(0.24)
            rule.lineWidth = 0.75
            details.addChild(rule)
        }
        configure(ownerCaption, size: 9, color: Parchment.muted)
        ownerCaption.text = "SAHİP"
        ownerCaption.position = CGPoint(x: 16, y: -72)
        actionButton.fillColor = Parchment.light
        actionButton.strokeColor = Parchment.edge
        actionButton.lineWidth = 0.7
        actionButton.zPosition = 2
        addChild(actionButton)
        actionLabel.fontSize = 9
        actionLabel.fontColor = Parchment.ink
        actionLabel.verticalAlignmentMode = .center
        actionLabel.zPosition = 1
        actionButton.addChild(actionLabel)
        recruitmentButton.fillColor = Parchment.light
        recruitmentButton.strokeColor = Parchment.edge
        recruitmentButton.lineWidth = 0.7
        recruitmentButton.zPosition = 2
        recruitmentButton.isHidden = true
        addChild(recruitmentButton)
        recruitmentLabel.fontSize = 9
        recruitmentLabel.fontColor = Parchment.ink
        recruitmentLabel.verticalAlignmentMode = .center
        recruitmentLabel.text = Action.cityRecruitment.title
        recruitmentButton.addChild(recruitmentLabel)
        configure(owner, size: 14, color: Parchment.ink)
        owner.position = CGPoint(x: 16, y: -87)
        configure(scenarioDetail, size: 10, color: Parchment.muted)
        scenarioDetail.position = CGPoint(x: 16, y: -101)
        configure(relationLabel, size: 11, color: Parchment.accent)
        configure(relationReason, size: 10, color: Parchment.muted)
        relationReason.numberOfLines = 2
        configure(relationRequest, size: 10, color: Parchment.accent)
        configure(economySource, size: 9, color: Parchment.muted)

        for _ in 0..<6 {
            let caption = SKLabelNode(fontNamed: AtlasFonts.interface)
            let value = SKLabelNode(fontNamed: AtlasFonts.interface)
            configure(caption, size: 9, color: Parchment.muted)
            configure(value, size: 13, color: Parchment.ink)
            slots.append((caption, value))
        }
        show(territory: nil)
    }

    required init?(coder: NSCoder) { nil }

    #if DEBUG
    var baselineRecruitmentCenter: CGPoint { recruitmentButton.position }
    var baselineActionCenter: CGPoint { actionButton.position }
    #endif

    func action(at point: CGPoint) -> Action? {
        guard !isHidden else { return nil }
        if !recruitmentButton.isHidden, recruitmentButton.frame.contains(point) { return .cityRecruitment }
        guard !actionButton.isHidden, actionButton.frame.contains(point) else { return nil }
        return displayedAction
    }

    func show(territory: ScenarioTerritory?, message: String = "Haritadan bir ülke seç",
              action: Action? = nil, relation: RelationReadout? = nil, city: Bool = false) {
        guard displayedTerritory != territory || displayedMessage != message
            || displayedAction != action || displayedRelation != relation || isCity != city else { return }
        isCity = city
        displayedAction = action
        displayedRelation = relation
        actionButton.isHidden = action == nil
        recruitmentButton.isHidden = action != .cityEconomy
        actionLabel.text = action?.title
        relationLabel.text = relation.map { "İlişki · \($0.text)" }
        relationReason.text = relation?.lastChange?.text
        relationRequest.text = relation?.request.map { "\($0.kind.title) · \($0.deadline). güne dek" }
        displayedTerritory = territory
        displayedMessage = message
        let selected = territory != nil
        title.text = territory?.name ?? message
        title.position = CGPoint(x: selected ? 59 : 16, y: selected ? -35 : -29)
        badge.isHidden = !selected
        details.isHidden = !selected
        var metrics = territory?.economy.metrics ?? []
        if let territory, !city {
            let total = territory.troops?.formatted(.number.locale(Locale(identifier: "tr_TR")))
            metrics.append(.init(label: total == nil ? "ASKER" : "KENDİ ASKERİN", value: total ?? "Bilinmiyor"))
        }
        metricCount = min(slots.count, metrics.count)
        for (index, slot) in slots.enumerated() {
            slot.caption.isHidden = index >= metricCount
            slot.value.isHidden = index >= metricCount
            slot.caption.text = index < metricCount ? metrics[index].label : nil
            slot.value.text = index < metricCount ? metrics[index].value : nil
        }
        owner.text = territory?.owner
        scenarioDetail.text = territory?.detail
        economySource.text = territory?.economy.source
        if let territory { badge.fillColor = territory.color }
        updateLayout()
    }

    func resize(to width: CGFloat) {
        guard width != self.width else { return }
        self.width = width
        updateLayout()
    }

    private func updateLayout() {
        let selected = !details.isHidden
        let cityEconomy = displayedAction == .cityEconomy
        let baseY: CGFloat = isCity ? (cityEconomy ? -158 : -132) : scenarioDetail.text == nil ? -110 : -118
        let reasonHeight: CGFloat = relationReason.text == nil ? 0 : 29
        let requestHeight: CGFloat = relationRequest.text == nil ? 0 : 16
        let startY = baseY - (displayedRelation == nil ? 0 : 18) - reasonHeight - requestHeight
        let bottomY = startY - CGFloat(max(0, isCity ? metricCount - 1 : (metricCount - 1) / 2)) * 32 - 14
        let sourceY = bottomY - 17
        let height: CGFloat = selected ? -(economySource.text == nil ? bottomY : sourceY) + 14 : 58
        hitBounds = CGRect(x: 0, y: -height, width: width, height: height)
        card.path = CGPath(roundedRect: hitBounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
        corners.path = Parchment.corners(in: hitBounds)
        title.fontSize = selected && width > 230 ? 19 : 16
        title.lineBreakMode = isCity ? .byWordWrapping : .byTruncatingTail
        title.preferredMaxLayoutWidth = width - title.position.x - 16
        owner.fontSize = width > 230 ? 14 : 12
        owner.preferredMaxLayoutWidth = width - 32
        owner.numberOfLines = isCity ? 2 : 1
        owner.lineBreakMode = isCity ? .byWordWrapping : .byTruncatingTail
        owner.position.y = isCity ? -89 : -87
        scenarioDetail.position.y = isCity ? -115 : -101
        scenarioDetail.lineBreakMode = .byTruncatingTail
        scenarioDetail.preferredMaxLayoutWidth = width - 32
        relationLabel.preferredMaxLayoutWidth = width - 32
        relationLabel.position = CGPoint(x: 16, y: baseY + 1)
        relationReason.preferredMaxLayoutWidth = width - 32
        relationReason.position = CGPoint(x: 16, y: baseY - 19)
        relationRequest.preferredMaxLayoutWidth = width - 32
        relationRequest.position = CGPoint(x: 16, y: baseY - 15 - reasonHeight)
        economySource.preferredMaxLayoutWidth = width - 32
        economySource.position = CGPoint(x: 16, y: sourceY)
        let buttonWidth: CGFloat = cityEconomy ? min(112, width - 94) : 64
        actionButton.path = CGPath(roundedRect: CGRect(x: -buttonWidth / 2, y: -9, width: buttonWidth, height: 18),
                                   cornerWidth: 4, cornerHeight: 4, transform: nil)
        actionButton.position = cityEconomy ? CGPoint(x: 16 + buttonWidth / 2, y: -134)
            : CGPoint(x: width - 46, y: -71)

        recruitmentButton.path = CGPath(roundedRect: CGRect(x: -27, y: -9, width: 54, height: 18),
                                        cornerWidth: 4, cornerHeight: 4, transform: nil)
        recruitmentButton.position = CGPoint(x: 16 + buttonWidth + 6 + 27, y: -134)

        let middle = width / 2
        for (index, slot) in slots.enumerated() {
            let x = isCity || index.isMultiple(of: 2) ? 16 : middle + 10
            let y = startY - CGFloat(isCity ? index : index / 2) * 32
            slot.caption.position = CGPoint(x: x, y: y)
            slot.value.position = CGPoint(x: x, y: y - 14)
            let contentWidth = isCity ? width - 32 : middle - 23
            slot.caption.preferredMaxLayoutWidth = contentWidth
            slot.value.preferredMaxLayoutWidth = contentWidth
            slot.caption.fontSize = width < 215 ? 8 : 9
            slot.value.fontSize = width < 215 ? 11 : 13
        }
        horizontalRule.path = Self.rule(from: CGPoint(x: 16, y: -58), to: CGPoint(x: width - 16, y: -58))
        verticalRule.isHidden = isCity || metricCount < 2
        verticalRule.path = Self.rule(from: CGPoint(x: middle, y: startY + 5), to: CGPoint(x: middle, y: bottomY - 5))
    }

    private func configure(_ label: SKLabelNode, size: CGFloat, color: NSColor) {
        label.fontSize = size
        label.fontColor = color
        label.horizontalAlignmentMode = .left
        label.verticalAlignmentMode = .center
        label.lineBreakMode = .byTruncatingTail
        details.addChild(label)
    }

    private static func rule(from start: CGPoint, to end: CGPoint) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: [start, end])
        return path
    }
}
