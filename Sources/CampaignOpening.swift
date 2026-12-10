import Foundation

struct CampaignOpening: Decodable {
    enum Path: String, Codable, CaseIterable, Identifiable {
        case investment, preparation, diplomacy

        var id: Self { self }

        var title: String {
            switch self {
            case .investment: "Gelir yatırımı"
            case .preparation: "Rumeli’de askerî hazırlık"
            case .diplomacy: "Diplomatik görüşme"
            }
        }
    }

    struct Investment: Decodable {
        let province: String
        let building: EconomicBuilding
    }

    struct Preparation: Decodable {
        let province: String
        let regiment: RegimentKind
    }

    struct Diplomacy: Decodable {
        let partner: String
        let cost: Int
        let replyDay: Int
        let tradeGold: Int
    }

    struct Meeting: Codable {
        enum Reply: Codable, Equatable {
            case agreement(gold: Double)
            case refused
        }

        let replyDay: Int
        var reply: Reply?
    }

    struct Decision: Codable {
        let path: Path
        let paidGold: Int
        var meeting: Meeting?
    }

    enum Status: Codable {
        case pending
        case chosen(Decision)
    }

    struct Quote {
        let gold: Int
        let terms: String
        let benefit: String
        let uncertainty: String
        let issue: String?
    }

    let body: String
    let investment: Investment
    let preparation: Preparation
    let diplomacy: Diplomacy
    let pathTitles: [String: String]?

    func title(for path: Path) -> String { pathTitles?[path.rawValue] ?? path.title }

    func isValid(before deadline: Int, for start: CampaignDefinition.Start) -> Bool {
        !investment.province.isEmpty && !preparation.province.isEmpty
            && preparation.regiment.era == start.scenario
            && !diplomacy.partner.isEmpty && diplomacy.partner != start.player
            && (0...1_000_000).contains(diplomacy.cost) && (0...1_000_000).contains(diplomacy.tradeGold)
            && diplomacy.replyDay > 0 && diplomacy.replyDay < deadline
    }

    func canRestore(_ decision: Decision, on day: Int, before deadline: Int, usesDispatches: Bool) -> Bool {
        guard (0...1_000_000).contains(decision.paidGold) else { return false }
        if decision.path != .diplomacy || usesDispatches { return decision.meeting == nil }
        guard let meeting = decision.meeting, meeting.replyDay > 0, meeting.replyDay < deadline,
              (meeting.reply != nil) == (day >= meeting.replyDay) else { return false }
        if case let .agreement(gold) = meeting.reply { return (0...1_000_000).contains(gold) }
        return true
    }

    func quote(for path: Path, using engine: MilitaryEngine, usesDispatches: Bool = false) -> Quote {
        switch path {
        case .investment:
            let building = investment.building
            guard let province = engine.theater.territory(withKey: investment.province) else {
                return Quote(gold: building.cost(currentLevel: 0), terms: building.name(in: engine.theater.era),
                             benefit: "", uncertainty: "", issue: "Yatırım bölgesi haritada bulunamadı.")
            }
            let estimate = engine.constructionEstimate(building, in: province.id)
            let issue = engine.constructionIssue(building, in: province.id)
            return Quote(gold: estimate.cost, terms: "\(building.name(in: engine.theater.era)) · \(province.name)",
                         benefit: "\(estimate.duration) günde biter. Hazineye günde +\(Self.amount(estimate.treasuryDailyGain)) altın.",
                         uncertainty: "Muharebe ve kuşatma inşaatı durdurur.",
                         issue: budgetIssue(estimate.cost, using: engine) ?? issue)
        case .preparation:
            let province = engine.theater.territory(withKey: preparation.province)
            let regiment = preparation.regiment
            let quote = province.map { engine.recruitmentQuote(regiment, in: $0.id) }
            let cost = quote?.gold ?? regiment.stats.gold
            let issue = quote == nil ? "Hazırlık bölgesi haritada bulunamadı." : quote?.issue
            let days = quote?.trainingDays ?? 0
            let benefit = days == 0 ? "\(province?.name ?? "—") garnizonuna hemen 1 alay eklenir."
                : "\(province?.name ?? "—") için \(days) günlük eğitim emri verilir."
            let maintenance = "Konuşlandıktan sonra bakım günde \(Self.amount(regiment.stats.upkeep)) altın. Alay limiti aşılırsa artar."
            return Quote(gold: cost, terms: "\(regiment.stats.manpower) insan gücü · \(regiment.rawValue)",
                         benefit: benefit,
                         uncertainty: days == 0 ? maintenance : "Güvenlik bozulursa eğitim durur. Alay ancak konuşlandığında garnizon hedefine sayılır. " + maintenance,
                         issue: budgetIssue(cost, using: engine) ?? issue)
        case .diplomacy:
            let partner = engine.ownerName(diplomacy.partner)
            let issue = engine.state.treasuries[diplomacy.partner] == nil ? "Muhatap haritada bulunamadı." : nil
            return Quote(gold: diplomacy.cost, terms: "\(partner) · Heyet masrafı",
                         benefit: "\(diplomacy.replyDay). gün cevap gelir. Anlaşma olursa +\(diplomacy.tradeGold) altın.",
                         uncertainty: usesDispatches ? "Sınır hareketleri karşı teklif doğurabilir. Savaşta teklif reddedilir."
                             : "Savaşta veya muhatap topraksız kalırsa teklif reddedilir.",
                         issue: budgetIssue(diplomacy.cost, using: engine) ?? issue)
        }
    }

    func apply(_ path: Path, using engine: inout MilitaryEngine, usesDispatches: Bool) -> Decision? {
        let quote = quote(for: path, using: engine)
        guard quote.issue == nil else { return nil }
        switch path {
        case .investment:
            guard let province = engine.theater.territory(withKey: investment.province) else { return nil }
            _ = engine.construct(investment.building, in: province.id)
        case .preparation:
            guard let province = engine.theater.territory(withKey: preparation.province) else { return nil }
            _ = engine.recruit(preparation.regiment, province: province.id)
        case .diplomacy:
            engine.postCampaignGold(-Double(quote.gold), title: "Diplomatik heyet masrafı")
            return Decision(path: path, paidGold: quote.gold,
                            meeting: usesDispatches ? nil : Meeting(replyDay: diplomacy.replyDay))
        }
        return Decision(path: path, paidGold: quote.gold)
    }

    func resolveMeeting(using engine: inout MilitaryEngine) -> Meeting.Reply {
        let owner = engine.state.player
        guard !engine.hostile(owner, diplomacy.partner), engine.state.owners.values.contains(diplomacy.partner) else {
            return .refused
        }
        return .agreement(gold: CampaignDiplomacy.grant(diplomacy.tradeGold, using: &engine))
    }

    private func budgetIssue(_ cost: Int, using engine: MilitaryEngine) -> String? {
        let available = engine.state.treasuries[engine.state.player]?.gold ?? 0
        guard available < Double(cost) else { return nil }
        return "Hazine yetersiz. \(Self.amount(Double(cost) - available)) altın daha gerekli."
    }

    static func amount(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "tr_TR")))
    }
}
