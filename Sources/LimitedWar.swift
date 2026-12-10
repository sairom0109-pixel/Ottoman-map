import Foundation

struct LimitedWarGoal: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case capture, defend }
    static let duration = 3
    let kind: Kind
    let province: Int
    var heldDays = 0
    var id: String { "\(kind.rawValue):\(province)" }
    var achieved: Bool { heldDays >= Self.duration }
    var condition: String {
        let action = kind == .capture ? "Ele geçir ve elinde tut" : "Savun"
        return "\(action) · \(Self.duration) kesintisiz gün"
    }
}

extension MilitaryEngine {
    func limitedGoals(as owner: String, against other: String) -> [LimitedWarGoal] {
        guard theater.era == .historical, owner != other, state.treasuries[other] != nil else { return [] }
        let friendly = held(by: owner).map(\.id)
        let enemy = Set(held(by: other).map(\.id))
        let frontier = Set(friendly.flatMap { theater.links[$0] ?? [] })
        let attacks = frontier.intersection(enemy).sorted().map { LimitedWarGoal(kind: .capture, province: $0) }
        let defenses = friendly.filter { province in
            !(theater.links[province] ?? []).isDisjoint(with: enemy)
                || state.sieges[province]?.attacker == other
                || activeBattle(in: province).map { CountryPair($0.attacker, $0.defender) == CountryPair(owner, other) } == true
        }.map { LimitedWarGoal(kind: .defend, province: $0) }
        return attacks + defenses
    }

    func limitedGoal(as owner: String, against other: String) -> LimitedWarGoal? {
        relationRecord(CountryPair(owner, other)).limitedGoals?[owner]
    }

    mutating func chooseLimitedGoal(_ goal: LimitedWarGoal, as owner: String, against other: String) -> Bool {
        let pair = CountryPair(owner, other)
        guard state.wars.contains(pair), limitedGoal(as: owner, against: other) == nil,
              limitedGoals(as: owner, against: other).contains(goal) else { return false }
        var record = relationRecord(pair)
        var goals = record.limitedGoals ?? [:]
        goals[owner] = goal
        record.limitedGoals = goals
        setRelation(record, for: pair)
        return true
    }

    mutating func advanceLimitedGoals() {
        guard theater.era == .historical else { return }
        for pair in state.wars.sorted(by: { ($0.first, $0.second) < ($1.first, $1.second) }) {
            var record = relationRecord(pair)
            guard var goals = record.limitedGoals else { continue }
            for (owner, goal) in goals {
                var next = goal
                let secure = state.owners[goal.province] == owner
                    && activeBattle(in: goal.province) == nil && state.sieges[goal.province] == nil
                next.heldDays = secure ? min(LimitedWarGoal.duration, goal.heldDays + 1) : 0
                goals[owner] = next
            }
            record.limitedGoals = goals
            setRelation(record, for: pair)
        }
    }

    func supplyStalled(as owner: String, against other: String) -> Bool {
        guard let day = relationRecord(CountryPair(owner, other)).supplyHoldDays?[owner] else { return false }
        return state.day - day <= 4
    }

    func weeklyWarUpkeep(as owner: String) -> Double { 7 * upkeep(owner) }

    func negotiationReasons(as owner: String, against other: String) -> (StateWarPlan.Assessment?, String, String) {
        let pair = CountryPair(owner, other)
        let goal = limitedGoal(as: owner, against: other)
        let otherGoal = limitedGoal(as: other, against: owner)
        let plan = relationRecord(pair).warPlan
        let funds = (state.treasuries[owner]?.gold ?? 0) - cashObligations(for: owner, through: state.day + 7)
        let deficit = max(0, -dailyBalance(for: owner) * 7)
        let strained = funds < max(10, deficit)
        let assessment: StateWarPlan.Assessment?
        let front: String
        if goal?.achieved == true {
            assessment = .secured
            front = "Hedef üç gün elde tutuldu."
        } else if otherGoal?.achieved == true {
            assessment = .lost
            front = "Karşı taraf ilan ettiği hedefi üç gün elde tuttu."
        } else if supplyStalled(as: owner, against: other) {
            assessment = .supplyStalled
            front = "Harekât ikmal yetersizliği yüzünden durdu."
        } else if plan?.assessment == .stalled || plan?.assessment == .inaccessible {
            assessment = plan?.assessment
            front = "Cephede hedefe doğru ilerleme yok."
        } else if limitedGoals(as: owner, against: other).isEmpty && goal == nil {
            assessment = .inaccessible
            front = "Bu cephede geçerli bir sınır hedefi yok."
        } else {
            assessment = strained ? .unaffordable : nil
            front = "Savaş hedefi henüz tamamlanmadı."
        }
        let fiscal = strained ? "Yedi günlük mali görünüm savaşı sürdürmeyi zorlaştırıyor."
            : "Yedi günlük mali görünüm savaşı sürdürmeye elverişli."
        return (assessment, front, fiscal)
    }

    func peaceProposalIssue(with other: String, campaign: CampaignRun?) -> String? {
        let owner = state.player
        let pair = CountryPair(owner, other)
        guard theater.era == .historical, owner != other, state.wars.contains(pair) else { return "Etkin bir savaş seç." }
        if let issue = commandIssue(as: owner, campaign: campaign, settlingPeace: true) { return issue }
        let record = relationRecord(pair)
        if record.request != nil { return "Bu cephede yanıt bekleyen bir teklif var." }
        if record.nextActionDay > state.day { return "Yeni teklif için \(record.nextActionDay). günü bekle." }
        return nil
    }

    mutating func negotiatePeace(with other: String, campaign: CampaignRun?) -> String {
        if let issue = peaceProposalIssue(with: other, campaign: campaign) { return issue }
        let owner = state.player
        let own = negotiationReasons(as: owner, against: other)
        let response = negotiationReasons(as: other, against: owner)
        guard let request = proposePeace(from: owner, to: other, reason: own.0 ?? .pursuing) else { return "Teklif açılamadı." }
        let accept = response.0 != nil
        guard resolveRequest(request, accepted: accept, as: other, campaign: campaign) else {
            cancelRequest(CountryPair(owner, other))
            return "Teklifin koşulları değişti."
        }
        if accept {
            let reason: String
            if response.0 == .lost {
                reason = "İlan ettiğin hedefi üç gün elde tuttun."
            } else if response.0 == .secured {
                reason = "Karşı taraf ilan ettiği hedefi üç gün elde tuttu."
            } else {
                reason = "Karşı taraf mevcut cephe koşullarında ateşkesi kabul etti."
            }
            return "Barış kabul edildi. \(reason) Ateşkes \(state.day + DiplomaticRequest.assuranceDays). günün sonuna kadar geçerli."
        }
        return "Barış reddedildi. Karşı taraf savaş hedefini açık tutuyor. \(own.1) \(own.2)"
    }
}
