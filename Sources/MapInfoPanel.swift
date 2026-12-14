import AppKit
import SpriteKit

final class MapInfoPanel: SKNode {
    static let preferredWidth: CGFloat = 290
    static let selectedHeight: CGFloat = 500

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
    // Hükümdar başlığı: portre madalyonu, yanında bayrak; altında ad ve unvan.
    private let body = SKNode()
    private let header = SKNode()
    private let portraitCrop = SKCropNode()
    private let portrait = SKSpriteNode()
    private let portraitBack = SKShapeNode(circleOfRadius: MapInfoPanel.portraitRadius)
    private let monogram = SKLabelNode(fontNamed: MapArtwork.atlasDisplayFont)
    private let portraitRing = SKShapeNode(circleOfRadius: MapInfoPanel.portraitRadius + 1.5)
    private let flag = SKSpriteNode()
    private let flagFrame = SKShapeNode()
    private let rulerName = SKLabelNode(fontNamed: MapArtwork.atlasDisplayFont)
    private let rulerTitle = SKLabelNode(fontNamed: MapArtwork.atlasItalicFont)
    private let headerRule = SKShapeNode()
    // Lacivert hükümdar şeridi ve altındaki devlet bilgileri (yönetim, din, ekonomi).
    private let band = SKShapeNode()
    private let bandTint = SKSpriteNode(texture: MapInfoPanel.glowTexture)
    private let bandStripe = SKShapeNode()
    private let facts = SKNode()
    private var factRows: [(icon: String, caption: String, value: String, meter: Double?)] = []
    private var headerHeight: CGFloat = 0
    private static let bandHeight: CGFloat = 122
    private static let factHeight: CGFloat = 29
    private static let portraitRadius: CGFloat = 31
    private static let flagSize = CGSize(width: 50, height: 31)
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
        addChild(body)
        body.addChild(title)
        setUpHeader()

        badge.position = CGPoint(x: 32, y: -35)
        // Arma kalkanı: düz kare yerine üstü düz, altı sivri kalkan.
        let shield = CGMutablePath()
        shield.move(to: CGPoint(x: -13, y: 14))
        shield.addLine(to: CGPoint(x: 13, y: 14))
        shield.addLine(to: CGPoint(x: 13, y: 0))
        shield.addQuadCurve(to: CGPoint(x: 0, y: -15), control: CGPoint(x: 12, y: -10))
        shield.addQuadCurve(to: CGPoint(x: -13, y: 0), control: CGPoint(x: -12, y: -10))
        shield.closeSubpath()
        badge.path = shield
        badge.lineWidth = 1.2
        badge.strokeColor = Parchment.edge
        badge.zPosition = 2
        body.addChild(badge)

        details.zPosition = 1
        body.addChild(details)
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
        body.addChild(actionButton)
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
        body.addChild(recruitmentButton)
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
    var baselineRecruitmentCenter: CGPoint { body.convert(recruitmentButton.position, to: self) }
    var baselineActionCenter: CGPoint { body.convert(actionButton.position, to: self) }
    var baselineRulerShown: Bool { !header.isHidden }
    #endif

    func action(at point: CGPoint) -> Action? {
        guard !isHidden else { return nil }
        let point = convert(point, to: body)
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
        showRuler(territory?.ruler.flatMap { owner in Rulers.ruler(for: owner, era: .historical).map { (owner, $0) } },
                  color: territory?.color, standing: territory?.standing)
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
        let height: CGFloat = (selected ? -(economySource.text == nil ? bottomY : sourceY) + 14 : 58) + headerHeight
        body.position = CGPoint(x: 0, y: -headerHeight)
        layoutHeader()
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

    private func setUpHeader() {
        header.zPosition = 2
        addChild(header)
        band.fillColor = AtlasTheme.navy
        band.strokeColor = .clear
        header.addChild(band)
        bandTint.colorBlendFactor = 1
        header.addChild(bandTint)
        bandStripe.lineWidth = 2.4
        bandStripe.lineCap = .butt
        header.addChild(bandStripe)
        header.addChild(facts)
        let mask = SKShapeNode(circleOfRadius: MapInfoPanel.portraitRadius)
        mask.fillColor = .white
        mask.strokeColor = .clear
        portraitCrop.maskNode = mask
        portraitBack.strokeColor = .clear
        portraitCrop.addChild(portraitBack)
        portrait.size = CGSize(width: Self.portraitRadius * 2, height: Self.portraitRadius * 2)
        portraitCrop.addChild(portrait)
        monogram.fontSize = 22
        monogram.fontColor = Parchment.light
        monogram.verticalAlignmentMode = .center
        monogram.horizontalAlignmentMode = .center
        portraitCrop.addChild(monogram)
        header.addChild(portraitCrop)
        // Pirinç çerçeve: dışta ince koyu hat, içte parlak halka.
        portraitRing.fillColor = .clear
        portraitRing.strokeColor = Parchment.edge
        portraitRing.lineWidth = 2.2
        let outer = SKShapeNode(circleOfRadius: Self.portraitRadius + 3.4)
        outer.fillColor = .clear
        outer.strokeColor = AtlasTheme.brassLight.withAlphaComponent(0.45)
        outer.lineWidth = 0.7
        portraitRing.addChild(outer)
        header.addChild(portraitRing)
        flag.size = Self.flagSize
        header.addChild(flag)
        flagFrame.path = CGPath(rect: CGRect(x: -Self.flagSize.width / 2, y: -Self.flagSize.height / 2,
                                             width: Self.flagSize.width, height: Self.flagSize.height), transform: nil)
        flagFrame.fillColor = .clear
        flagFrame.strokeColor = Parchment.edge
        flagFrame.lineWidth = 1
        let shadow = SKShapeNode(rect: CGRect(x: -Self.flagSize.width / 2 + 1.5, y: -Self.flagSize.height / 2 - 1.5,
                                              width: Self.flagSize.width, height: Self.flagSize.height))
        shadow.fillColor = NSColor.black.withAlphaComponent(0.35)
        shadow.strokeColor = .clear
        shadow.zPosition = -1
        flagFrame.addChild(shadow)
        header.addChild(flagFrame)
        for (label, size, color) in [(rulerName, CGFloat(16), AtlasTheme.ivory), (rulerTitle, CGFloat(10), AtlasTheme.brassLight)] {
            label.fontSize = size
            label.fontColor = color
            label.horizontalAlignmentMode = .center
            label.verticalAlignmentMode = .center
            label.lineBreakMode = .byTruncatingTail
            header.addChild(label)
        }
        headerRule.strokeColor = Parchment.muted.withAlphaComponent(0.24)
        headerRule.lineWidth = 0.75
        header.addChild(headerRule)
        header.isHidden = true
    }

    private func showRuler(_ entry: (owner: String, ruler: Rulers.Ruler)?, color: NSColor?, standing: EconomicStanding?) {
        guard let (owner, ruler) = entry else {
            header.isHidden = true
            headerHeight = 0
            return
        }
        header.isHidden = false
        factRows = []
        if let government = ruler.government { factRows.append(("building.columns.fill", "YÖNETİM ŞEKLİ", government, nil)) }
        if let religion = ruler.religion { factRows.append(("book.closed.fill", "DİN", religion, nil)) }
        if let standing {
            let number = standing.daily.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "tr_TR")))
            factRows.append(("chart.bar.fill", "EKONOMİK GÜÇ",
                             "\(number) altın/gün · Dünyada \(standing.rank). / \(standing.total)", standing.share))
        }
        headerHeight = Self.bandHeight + (factRows.isEmpty ? 0 : 10 + CGFloat(factRows.count) * Self.factHeight + 4)
        let tint = color ?? Parchment.accent
        bandTint.color = tint
        bandTint.alpha = 0.5
        bandStripe.strokeColor = tint
        let texture = Rulers.portrait(for: owner)
        portrait.texture = texture
        portrait.isHidden = texture == nil
        monogram.isHidden = texture != nil
        monogram.text = Rulers.monogram(ruler.name)
        portraitBack.fillColor = (color ?? Parchment.accent).blended(withFraction: 0.45, of: .black) ?? Parchment.accent
        let flagTexture = MilitaryFlags.texture(owner: owner, era: .historical)
        flag.texture = flagTexture
        flag.isHidden = flagTexture == nil
        flagFrame.isHidden = flagTexture == nil
        rulerName.text = ruler.name
        rulerTitle.text = "\(ruler.title) · \(Self.sinceText(ruler.since))"
    }

    private func layoutHeader() {
        guard !header.isHidden else { return }
        let diameter = Self.portraitRadius * 2
        let gap: CGFloat = flag.isHidden ? 0 : 16
        let group = diameter + (flag.isHidden ? 0 : gap + Self.flagSize.width)
        let left = (width - group) / 2
        let portraitCenter = CGPoint(x: left + Self.portraitRadius, y: -13 - Self.portraitRadius)
        // Şerit: kartın üst köşelerine oturan lacivert alan, sahibinin rengiyle hafif ışıltı.
        let bandRect = CGRect(x: 0, y: -Self.bandHeight, width: width, height: Self.bandHeight)
        let bandPath = CGMutablePath()
        bandPath.move(to: CGPoint(x: 0, y: -Self.bandHeight))
        bandPath.addLine(to: CGPoint(x: 0, y: -10))
        bandPath.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: 10, y: 0), radius: 10)
        bandPath.addLine(to: CGPoint(x: width - 10, y: 0))
        bandPath.addArc(tangent1End: CGPoint(x: width, y: 0), tangent2End: CGPoint(x: width, y: -10), radius: 10)
        bandPath.addLine(to: CGPoint(x: width, y: -Self.bandHeight))
        bandPath.closeSubpath()
        band.path = bandPath
        // Portrenin arkasında sahibinin renginde yumuşak ışıltı (kenarı görünmez).
        bandTint.size = CGSize(width: width * 0.95, height: Self.bandHeight * 0.98)
        bandTint.position = CGPoint(x: bandRect.midX, y: bandRect.midY)
        let stripe = CGMutablePath()
        stripe.addLines(between: [CGPoint(x: 0, y: -Self.bandHeight - 1.2), CGPoint(x: width, y: -Self.bandHeight - 1.2)])
        bandStripe.path = stripe
        layoutFacts()
        portraitCrop.position = portraitCenter
        portraitRing.position = portraitCenter
        let flagCenter = CGPoint(x: left + diameter + gap + Self.flagSize.width / 2, y: portraitCenter.y)
        flag.position = flagCenter
        flagFrame.position = flagCenter
        rulerName.position = CGPoint(x: width / 2, y: -91)
        rulerName.preferredMaxLayoutWidth = width - 32
        rulerName.fontSize = width > 230 ? 16 : 14
        rulerTitle.position = CGPoint(x: width / 2, y: -107)
        rulerTitle.preferredMaxLayoutWidth = width - 24
        rulerTitle.fontSize = width > 230 ? 10 : 9
        // Süslü ayraç: ortada pirinç elmas.
        let y = -headerHeight + 2
        let divider = CGMutablePath()
        divider.addLines(between: [CGPoint(x: 16, y: y), CGPoint(x: width / 2 - 7, y: y)])
        divider.addLines(between: [CGPoint(x: width / 2 + 7, y: y), CGPoint(x: width - 16, y: y)])
        divider.addLines(between: [CGPoint(x: width / 2 - 4, y: y), CGPoint(x: width / 2, y: y + 3),
                                   CGPoint(x: width / 2 + 4, y: y), CGPoint(x: width / 2, y: y - 3)])
        divider.closeSubpath()
        headerRule.path = divider
        headerRule.strokeColor = Parchment.edge.withAlphaComponent(0.7)
        headerRule.isHidden = factRows.isEmpty
    }

    private func layoutFacts() {
        facts.removeAllChildren()
        for (index, row) in factRows.enumerated() {
            let top = -Self.bandHeight - 10 - CGFloat(index) * Self.factHeight
            if let icon = Self.icon(row.icon) {
                let sprite = SKSpriteNode(texture: icon)
                let scale = 13 / max(icon.size().width, icon.size().height)
                sprite.size = CGSize(width: icon.size().width * scale, height: icon.size().height * scale)
                sprite.position = CGPoint(x: 24, y: top - 13)
                facts.addChild(sprite)
            }
            let caption = SKLabelNode(fontNamed: AtlasFonts.interface)
            caption.text = row.caption
            caption.fontSize = 8
            caption.fontColor = Parchment.muted
            caption.horizontalAlignmentMode = .left
            caption.verticalAlignmentMode = .center
            caption.position = CGPoint(x: 38, y: top - 6)
            facts.addChild(caption)
            let value = SKLabelNode(fontNamed: AtlasFonts.interfaceMedium)
            value.text = row.value
            value.fontSize = width > 230 ? 11.5 : 10
            value.fontColor = Parchment.ink
            value.horizontalAlignmentMode = .left
            value.verticalAlignmentMode = .center
            value.lineBreakMode = .byTruncatingTail
            value.preferredMaxLayoutWidth = width - 54
            value.position = CGPoint(x: 38, y: top - 19)
            facts.addChild(value)
            if let meter = row.meter {
                // Ekonomi çubuğu: dünyanın en büyük ekonomisine oranla.
                let trackWidth: CGFloat = min(84, width * 0.3)
                let track = SKShapeNode(rect: CGRect(x: 0, y: -2, width: trackWidth, height: 4), cornerRadius: 2)
                track.fillColor = Parchment.muted.withAlphaComponent(0.18)
                track.strokeColor = .clear
                track.position = CGPoint(x: width - 16 - trackWidth, y: top - 6)
                facts.addChild(track)
                let fill = SKShapeNode(rect: CGRect(x: 0, y: -2, width: max(4, trackWidth * meter), height: 4), cornerRadius: 2)
                fill.fillColor = Parchment.edge
                fill.strokeColor = .clear
                track.addChild(fill)
            }
        }
    }

    private static var icons: [String: SKTexture] = [:]

    /// Ortası beyaz, kenara doğru tamamen saydamlaşan radyal doku; renk sprite rengiyle verilir.
    private static let glowTexture: SKTexture = {
        let size = 128
        let space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: space, colors: [NSColor.white.cgColor,
                                                                    NSColor.white.withAlphaComponent(0.35).cgColor,
                                                                    NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
                                        locations: [0, 0.45, 1]),
              let image = { () -> CGImage? in
                  let center = CGPoint(x: size / 2, y: size / 2)
                  context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                             endRadius: CGFloat(size) / 2, options: [])
                  return context.makeImage()
              }() else { return SKTexture() }
        return SKTexture(cgImage: image)
    }()

    private static let iconLock = NSLock()

    private static func icon(_ name: String) -> SKTexture? {
        iconLock.lock()
        defer { iconLock.unlock() }
        if let cached = icons[name] { return cached }
        let configuration = NSImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
            .applying(.init(paletteColors: [Parchment.edge]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return nil }
        let texture = SKTexture(image: image)
        icons[name] = texture
        return texture
    }

    /// "1876'dan beri": Türkçe ayrılma eki sayının okunuşundaki son sözcüğe uyar.
    static func sinceText(_ year: Int) -> String {
        let ones = ["", "den", "den", "ten", "ten", "ten", "dan", "den", "den", "dan"]
        let tens = ["", "dan", "den", "dan", "tan", "den", "tan", "ten", "den", "dan"]
        let suffix = year % 10 != 0 ? ones[year % 10] : (year / 10) % 10 != 0 ? tens[(year / 10) % 10] : "den"
        return "\(year)'\(suffix) beri"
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
