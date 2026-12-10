import Foundation

enum RegionalPriority: String, CaseIterable, Identifiable, Codable {
    case advance, investment
    var id: Self { self }
    var title: String { self == .advance ? "Merkeze avans" : "Yerel inşaata ayır" }
}

struct RegionalCommitment: Codable {
    static let duration = 6
    let owner: String
    let province: Int
    let kind: RegionalPriority
    let signedDay: Int
    let dailyGold: Double
    let building: EconomicBuilding?
    var cityID: String? = nil
    var diverted = 0.0
    var interruptedDays = 0
    var lastInterruption: String?

    var due: Int { signedDay + Self.duration }
    var advance: Double { kind == .advance ? dailyGold * 5 : 0 }

    static func work(for gold: Double) -> Int { min(8, Int(gold / 2)) }
}

struct RegionalOutcome: Codable {
    let owner: String
    let province: Int
    let day: Int
    let text: String
}

extension MilitaryEngine {
    func regionalOption(_ kind: RegionalPriority, province: Int, owner: String,
                        campaign: CampaignRun? = nil) -> (quote: RegionalCommitment?, issue: String?) {
        guard theater.era == .historical, state.owners[province] == owner else { return (nil, "Yönetilen bir 1877 vilayeti seç.") }
        if let issue = commandIssue(as: owner, spending: true, campaign: campaign) { return (nil, issue) }
        guard state.day <= 1_000_000 - RegionalCommitment.duration else { return (nil, "Vade oyun takvimini aşıyor.") }
        if state.regionalCommitments?[province] != nil { return (nil, "Vilayetin açık taahhüdü var.") }
        if constructionIsPaused(in: province) { return (nil, "Muharebe veya kuşatma nedeniyle işlem yapılamıyor.") }
        let daily = floor(regionalRevenue(in: province).treasury * 40) / 100
        guard daily >= 0.5 else { return (nil, "Vilayetin merkez payı yetersiz.") }
        var building: EconomicBuilding?
        var cityID: String?
        if kind == .advance {
            if let next = state.regionalAdvanceAfter?[owner], state.day < next { return (nil, "Yeni merkez avansı \(next). günde açılır.") }
            guard (state.treasuries[owner]?.gold ?? 0) + daily * 5 <= 1_000_000 else { return (nil, "Hazine avansın tamamını alamıyor.") }
        } else {
            let project = constructionProjects(in: province).filter {
                $0.project.remainingDays > RegionalCommitment.duration
            }.max {
                ($0.project.remainingDays, $0.building.rawValue, $0.cityID ?? "")
                    < ($1.project.remainingDays, $1.building.rawValue, $1.cityID ?? "")
            }
            guard let project else { return (nil, "Vade gününde sürecek bir inşaat gerekli.") }
            building = project.building
            cityID = project.cityID
            guard RegionalCommitment.work(for: daily * 6) > 0 else { return (nil, "Yerel pay bir günlük ek inşaat işine yetmiyor.") }
        }
        return (.init(owner: owner, province: province, kind: kind, signedDay: state.day, dailyGold: daily, building: building, cityID: cityID), nil)
    }

    func expectedRegionalWork(_ item: RegionalCommitment) -> Int {
        guard let building = item.building, let project = projectAtSite(building, in: item.province, cityID: item.cityID) else { return 0 }
        return min(max(0, project.remainingDays - (item.due - state.day)),
                   RegionalCommitment.work(for: item.diverted + item.dailyGold * Double(item.due - state.day)))
    }

    func regionalDeduction(_ commitment: RegionalCommitment) -> Double {
        guard state.owners[commitment.province] == commitment.owner else { return 0 }
        // The advance is repaid from the assigned proceeds even during a siege.
        if commitment.kind == .investment && constructionIsPaused(in: commitment.province) { return 0 }
        return min(commitment.dailyGold, max(0, regionalRevenue(in: commitment.province).treasury))
    }

    func regionalObligations(for owner: String, through lastDay: Int) -> Double {
        (state.regionalCommitments ?? [:]).values.sorted { $0.province < $1.province }.reduce(0) { sum, item in
            guard item.owner == owner, item.kind == .advance, state.owners[item.province] == owner else { return sum }
            return sum + Double(max(0, min(lastDay, item.due) - state.day)) * item.dailyGold
        }
    }

    func regionalDueSummary() -> [String] {
        let items = (state.regionalCommitments ?? [:]).values.filter { $0.owner == state.player }
            .sorted { ($0.due, $0.province) < ($1.due, $1.province) }
        var rows = items.prefix(3).map { item in
            let name = territoryName(in: item.province) ?? "Vilayet"
            return "\(name) · \(CampaignOpening.amount(item.diverted)) altın ayrıldı · \(item.due). gün"
        }
        if items.count > 3 { rows.append("Diğer \(items.count - 3) vade vilayetlerin Binalar panelinde.") }
        return rows
    }

    func regionalStatus(in province: Int, observer: String) -> String? {
        if let item = state.regionalCommitments?[province], item.owner == observer {
            return "\(item.kind.title) · \(CampaignOpening.amount(item.diverted)) ayrıldı · Vade \(item.due). gün"
        }
        return state.regionalOutcomes?.last(where: { $0.owner == observer && $0.province == province }).map {
            "\($0.day). gün · \($0.text)"
        }
    }

    func regionalAIDecision(for owner: String, account: TreasuryDay, campaign: CampaignRun?) -> RegionalCommitment? {
        guard theater.era == .historical, let funds = state.treasuries[owner] else { return nil }
        let foes = Set(state.wars.compactMap { pair -> String? in
            pair.first == owner ? pair.second : pair.second == owner ? pair.first : nil
        })
        let headroom = funds.gold - cashObligations(for: owner, through: state.day + 7)
        let front = held(by: owner).filter { province in
            (theater.links[province.id] ?? []).contains { state.owners[$0].map(foes.contains) == true }
        }
        let deficit = account.operatingBalance < 0
        let urgent = !front.isEmpty && headroom < 15 + account.upkeep * 7
        if (deficit || urgent) && headroom < max(25, account.upkeep * 10) {
            return held(by: owner).compactMap { regionalOption(.advance, province: $0.id, owner: owner, campaign: campaign).quote }
                .max { ($0.dailyGold, -$0.province) < ($1.dailyGold, -$1.province) }
        }
        if !front.isEmpty && account.operatingBalance > 2 && headroom > 70 + account.upkeep * 7 {
            return front.compactMap { regionalOption(.investment, province: $0.id, owner: owner, campaign: campaign).quote }
                .max { (expectedRegionalWork($0), -$0.province) < (expectedRegionalWork($1), -$1.province) }
        }
        return nil
    }
}
