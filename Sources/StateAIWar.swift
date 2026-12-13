import Foundation

struct StateWarPlan: Codable, Equatable {
    enum Objective: String, Codable { case recover, frontierDispute, defend, ambition }
    enum Assessment: String, Codable {
        case pursuing, secured, lost, unaffordable, stalled, supplyStalled, inaccessible, settled

        var title: String {
            switch self {
            case .pursuing: "Hedef için harekât sürüyor"
            case .secured: "Sınırlı hedef elde edildi"
            case .lost: "Sınırlı hedef kaybedildi"
            case .unaffordable: "Savaş giderleri sürdürülemiyor"
            case .supplyStalled: "Harekât ikmal yetersizliği yüzünden durdu"
            case .stalled: "Harekât sonuç vermedi"
            case .inaccessible: "Hedefe erişim kalmadı"
            case .settled: "Taraflar barışta anlaştı"
            }
        }
    }

    let attacker: String
    let province: Int
    let objective: Objective
    let openedDay: Int
    var lastReviewDay: Int?
    var lastHolder: String?
    var firstOrderDay: Int?
    var objectiveDay: Int?
    var endedDay: Int?
    var assessment: Assessment = .pursuing

    func isValid(for pair: CountryPair, on day: Int, territories: [Int: MilitaryTerritory]) -> Bool {
        (attacker == pair.first || attacker == pair.second) && territories[province] != nil
            && (0...day).contains(openedDay)
            && [lastReviewDay, firstOrderDay, objectiveDay, endedDay].compactMap { $0 }
                .allSatisfy { (openedDay...day).contains($0) }
    }
}

extension StateAI {
    // Only own troops and finances enter a side's assessment. Ownership and
    // diplomatic state are public. Combat contacts follow the existing rules.
    struct WarObservation {
        let owner: String
        let armies: [MilitaryArmy]
        let land: [Int]
        let cashAfterCommitments: Double
        let dailyBalance: Double
        let upkeep: Double
        let warCount: Int

        var canStartWar: Bool {
            warCount == 0 && cashAfterCommitments >= 55 + 10 * upkeep && dailyBalance >= 2
        }

        var exhausted: Bool {
            cashAfterCommitments < 10 || (dailyBalance < 0 && cashAfterCommitments < -12 * dailyBalance + 25)
        }
    }
}

extension MilitaryEngine {
    func defensiveWarPlan(attacker: String, defender: String) -> StateWarPlan? {
        let land = held(by: defender)
        let homeland = theater.territories.values.filter { $0.owner == defender }.sorted { $0.id < $1.id }
        guard let seat = land.first(where: \.isCapital) ?? land.first
            ?? homeland.first(where: \.isCapital) ?? homeland.first else { return nil }
        return .init(attacker: attacker, province: seat.id, objective: .defend, openedDay: state.day)
    }

    func warObservation(for owner: String, account: TreasuryDay?) -> StateAI.WarObservation {
        .init(owner: owner, armies: state.armies.values.filter { $0.owner == owner }.sorted { $0.id < $1.id },
              land: held(by: owner).map(\.id),
              cashAfterCommitments: (state.treasuries[owner]?.gold ?? 0) - cashObligations(for: owner, through: state.day + 12),
              dailyBalance: min(account?.operatingBalance ?? 0, (account?.centerShare ?? 0) - (account?.upkeep ?? 0)),
              upkeep: account?.upkeep ?? 0, warCount: state.wars.filter { $0.first == owner || $0.second == owner }.count)
    }

    func marchCandidate(_ view: StateAI.WarObservation, to province: Int, prospectiveEnemy: String? = nil, requireSupply: Bool = false,
                        within limit: Int = 12)
        -> MilitaryArmy? {
        view.armies.compactMap { army -> (MilitaryArmy, Int)? in
            guard view.land.contains(army.province), army.province != province, army.movement == nil, !hasScout(army.id),
                  activeBattle(in: army.province) == nil, state.sieges[army.province] == nil,
                  army.strength >= 300, army.morale >= 30,
                  let days = militaryTravelDays(army, to: province, prospectiveEnemy: prospectiveEnemy), days <= limit else { return nil }
            if requireSupply, supply(for: army.owner, moving: army.id, to: province)[army.id]?.supportsAdvance == false { return nil }
            return (army, days)
        }.min { ($0.1, -$0.0.strength, $0.0.id) < ($1.1, -$1.0.strength, $1.0.id) }?.0
    }

    private func declarationCandidate(_ view: StateAI.WarObservation, campaign: CampaignRun?) -> (String, StateWarPlan)? {
        guard view.canStartWar else { return nil }
        let owner = view.owner
        let priority = StateAI.Profile.forOwner(owner, era: theater.era)
        let frontier = Set(view.land.flatMap { theater.links[$0] ?? [] })
        let disputes = (state.relations ?? [:]).compactMap { pair, relation -> String? in
            guard pair.first == owner || pair.second == owner, relation.score <= -65,
                  let event = relation.lastChange, state.day - event.day <= CountryRelation.historyDays,
                  event.reason == .breached || event.reason == .protest else { return nil }
            return pair.first == owner ? pair.second : pair.first
        }
        let claimants = Set(disputes)
        let knownStrength = Dictionary(grouping: observations(for: owner), by: \.province)
            .mapValues { reports in
                reports.reduce(0) { total, report in
                    total + report.strength / (1 + (state.day - report.day) / 3)
                }
            }
        let targets = theater.territories.values.sorted {
            (knownStrength[$0.id] ?? 0, $0.id) < (knownStrength[$1.id] ?? 0, $1.id)
        }
        for objective: StateWarPlan.Objective in [.recover, .frontierDispute] {
            for target in targets {
                guard let holder = state.owners[target.id], holder != owner else { continue }
                let justification = objective == .recover ? target.owner == owner
                    : frontier.contains(target.id) && claimants.contains(holder)
                let pair = CountryPair(owner, holder)
                let relation = relationRecord(pair)
                // A capital claim requires a recent breach and extreme hostility,
                // so the modern one-territory powers can face a legitimate dispute.
                let seatDispute = objective == .frontierDispute && target.isCapital
                let sameUnresolvedClaim = relation.warPlan.map { plan in
                    guard let ended = plan.endedDay,
                          plan.attacker == owner, plan.province == target.id, plan.objective == objective,
                          plan.lastHolder == holder, plan.assessment != .secured else { return false }
                    return relation.lastChange?.reason != .breached || (relation.lastChange?.day ?? 0) <= ended
                } ?? false
                guard justification, !sameUnresolvedClaim, !seatDispute || (relation.lastChange?.reason == .breached && relation.score <= -80),
                      relation.score <= priority.warThreshold,
                      state.wars.filter({ $0.first == holder || $0.second == holder }).count < 2, relation.request == nil, relation.nextActionDay <= state.day,
                      commandIssue(as: owner, declaringAgainst: holder, campaign: campaign) == nil,
                      campaign?.reservesDiplomacy(pair) != true,
                      marchCandidate(view, to: target.id, prospectiveEnemy: holder) != nil else { continue }
                return (holder, .init(attacker: owner, province: target.id, objective: objective, openedDay: state.day))
            }
        }
        return nil
    }

    private func peaceAssessment(_ view: StateAI.WarObservation, plan: StateWarPlan, holder: String?, other: String)
        -> StateWarPlan.Assessment? {
        if view.exhausted || view.land.isEmpty { return .unaffordable }
        // İhtiras savaşı uzak ve büyük hedeflere gider; daha uzun sürer.
        let patience = plan.objective == .ambition ? StateAI.AmbitionRules.warDays : 24
        if supplyStalled(as: view.owner, against: other) && state.day - plan.openedDay >= (patience > 24 ? 30 : 8) { return .supplyStalled }
        if limitedGoal(as: other, against: view.owner)?.achieved == true { return .lost }
        if let goal = limitedGoal(as: view.owner, against: other) {
            let owner = state.owners[goal.province]
            if owner != view.owner && owner != other { return .inaccessible }
            if goal.achieved { return .secured }
            if state.day - plan.openedDay >= patience { return .stalled }
            return nil
        }
        if limitedGoal(as: other, against: view.owner) != nil {
            return state.day - plan.openedDay >= patience ? .stalled : nil
        }
        if holder != view.owner && holder != other { return .inaccessible }
        if !state.owners.values.contains(other) { return .secured }
        let age = state.day - plan.openedDay
        if plan.objective != .defend, holder == plan.attacker, plan.objectiveDay != nil {
            if view.owner == plan.attacker { return .secured }
            let present = view.armies.contains { $0.province == plan.province || $0.movement?.stops.last == plan.province }
            if !present && marchCandidate(view, to: plan.province) == nil { return .lost }
        }
        if plan.objective == .defend, holder != view.owner, view.owner != plan.attacker {
            let committed = view.armies.contains { $0.province == plan.province || $0.movement?.stops.last == plan.province }
            if !committed && marchCandidate(view, to: plan.province) == nil { return .lost }
        }
        if age >= patience { return .stalled }
        if age >= 12 && plan.objective == .defend && holder == view.owner,
           state.sieges[plan.province] == nil, activeBattle(in: plan.province) == nil { return .secured }
        return nil
    }

    private mutating func issueWarOrder(_ view: StateAI.WarObservation, plan: StateWarPlan, foe: String,
                                        holder: String?, campaign: CampaignRun?, trace: StateAI.TraceSink?) -> Bool {
        let owner = view.owner
        guard !view.exhausted else { return false }
        let capital = held(by: owner).first(where: \.isCapital)?.id
        // A siege of one's own land is visible. No enemy army positions are queried.
        let siege = view.land.filter { state.sieges[$0]?.attacker == foe }
            .min { ($0 != capital ? 1 : 0, $0) < ($1 != capital ? 1 : 0, $1) }
        let target: Int
        if let siege { target = siege }
        else if let goal = limitedGoal(as: owner, against: foe) {
            guard !goal.achieved, let holder = state.owners[goal.province], holder == owner || holder == foe else { return false }
            target = goal.province
        }
        else if owner == plan.attacker {
            guard plan.objective != .defend, holder == foe else { return false }
            target = plan.province
        } else {
            guard holder == owner || holder == foe else { return false }
            target = plan.province
        }

        if holder == owner || siege != nil {
            for army in view.armies where army.province == target {
                if let quote = reinforcementPlan(army.id, as: owner), quote.soldiers >= 75,
                   view.dailyBalance >= 0, view.cashAfterCommitments - quote.gold >= 30 + 7 * view.upkeep {
                    _ = reinforce(army.id, as: owner, campaign: campaign)
                    trace?(.init(owner: owner, kind: .reinforce, detail: String(quote.soldiers), province: army.province))
                    return true
                }
            }
        }
        if !theater.cities(in: target).isEmpty {
            let threatened = theater.cities(in: target).filter { cityOwner($0.id) == owner && state.citySieges?[$0.id] != nil }
            let objectives = threatened.isEmpty ? theater.cities(in: target).filter { cityOwner($0.id) == foe } : threatened
            let candidates = view.armies.filter { $0.movement == nil && $0.cityMarch == nil && !hasScout($0.id) }
            // İhtiras savaşında ordular aynı şehre yığılır; teker teker saldırmak yenilgi getirir.
            let committed = view.armies.compactMap { $0.cityMarch?.target ?? $0.stationCity }
                .reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
            let stack = plan.objective == .ambition ? 4 : 1
            let occupied = Set(committed.filter { $0.value >= stack }.keys)
            let free = plan.objective == .ambition ? candidates.filter { army in
                army.stationCity.map { cityOwner($0) == owner } ?? true
            } : candidates
            let options = free.flatMap { army in
                objectives.compactMap { city -> (MilitaryArmy, CityMarch)? in
                    guard !occupied.contains(city.id), let march = cityMarchPlan(army, to: city.id),
                          supply(for: owner, moving: army.id, to: target)[army.id]?.supportsAdvance == true else { return nil }
                    return (army, march)
                }
            }
            func gathering(_ city: String) -> Int { plan.objective == .ambition ? -(committed[city] ?? 0) : 0 }
            if let (army, march) = options.min(by: {
                (gathering($0.1.target), $0.1.days, $0.0.id, $0.1.target) < (gathering($1.1.target), $1.1.days, $1.0.id, $1.1.target)
            }),
               case .accepted = orderCity(army.id, to: march.target, as: owner, campaign: campaign) {
                trace?(.init(owner: owner, kind: .march, detail: march.target, province: target))
                return true
            }
            if !objectives.isEmpty { return false }
        }
        if view.armies.contains(where: { $0.province == target || $0.movement?.stops.last == target }) { return false }
        let reach = plan.objective == .ambition ? StateAI.AmbitionRules.marchDays : 12
        guard let army = marchCandidate(view, to: target, requireSupply: true, within: reach) else {
            if let waiting = marchCandidate(view, to: target, within: reach) {
                var record = relationRecord(CountryPair(owner, foe))
                var holds = record.supplyHoldDays ?? [:]
                holds[owner] = state.day
                record.supplyHoldDays = holds
                setRelation(record, for: CountryPair(owner, foe))
                trace?(.init(owner: owner, kind: .supplyHold, detail: "Varış ikmali yetersiz · Ordu #\(waiting.id)", province: target))
            }
            return false
        }
        if case .accepted = order(army.id, to: target, as: owner, campaign: campaign) {
            var record = relationRecord(CountryPair(owner, foe))
            record.supplyHoldDays?.removeValue(forKey: owner)
            setRelation(record, for: CountryPair(owner, foe))
            trace?(.init(owner: owner, kind: .march, detail: String(army.id), province: target))
            return true
        }
        return false
    }

    mutating func advanceWarPlans(campaign: CampaignRun?, distributed: Bool = false, trace: StateAI.TraceSink? = nil) {
        var potential = Set(theater.territories.values.compactMap { state.owners[$0.id] == $0.owner ? nil : $0.owner })
        for (pair, relation) in state.relations ?? [:]
        where relation.score <= -65 && (relation.lastChange?.reason == .breached || relation.lastChange?.reason == .protest) {
            if let day = relation.lastChange?.day, state.day - day <= CountryRelation.historyDays {
                potential.insert(pair.first)
                potential.insert(pair.second)
            }
        }
        let claimants = potential.sorted().filter {
            $0 != state.player && StateAI.scheduled($0, day: state.day, first: 1, interval: 4, distributed: distributed)
        }
        let reviewingWar = state.wars.contains { pair in
            guard let plan = state.relations?[pair]?.warPlan, let last = plan.lastReviewDay else { return true }
            let completed = state.relations?[pair]?.limitedGoals?.values.contains { $0.achieved } == true
            return (completed || state.day - last >= 4 || plan.lastHolder != state.owners[plan.province]) && last != state.day
        }
        guard !claimants.isEmpty || reviewingWar else { return }
        let ledger = treasuryProjection().accounts
        for owner in claimants {
            let view = warObservation(for: owner, account: ledger[owner])
            guard let (target, plan) = declarationCandidate(view, campaign: campaign) else { continue }
            let goal = limitedGoals(as: owner, against: target).first { $0.kind == .capture && $0.province == plan.province }
            _ = setWar(with: target, declared: true, as: owner, campaign: campaign, plan: plan, goal: goal)
        }

        var mobilized: Set<String> = []
        for pair in state.wars.sorted(by: { ($0.first, $0.second) < ($1.first, $1.second) }) {
            var relation = relationRecord(pair)
            let fallbackAttacker = pair.second == state.player ? pair.second : pair.first
            guard var plan = relation.warPlan ?? defensiveWarPlan(
                attacker: fallbackAttacker, defender: fallbackAttacker == pair.first ? pair.second : pair.first
            ) else { continue }
            let holder = state.owners[plan.province]
            if plan.objectiveDay == nil, plan.objective != .defend, holder == plan.attacker {
                plan.objectiveDay = state.day
            }
            let reviewing = plan.lastReviewDay.map { state.day - $0 >= 4 } ?? true
            let holderChanged = plan.lastHolder != nil && plan.lastHolder != holder
            let completed = relation.limitedGoals?.values.contains { $0.achieved } == true
            guard plan.lastReviewDay != state.day, reviewing || holderChanged || completed else { continue }
            plan.lastReviewDay = state.day
            plan.lastHolder = holder

            let first = warObservation(for: pair.first, account: ledger[pair.first])
            let second = warObservation(for: pair.second, account: ledger[pair.second])
            let firstReason = peaceAssessment(first, plan: plan, holder: holder, other: pair.second)
            let secondReason = peaceAssessment(second, plan: plan, holder: holder, other: pair.first)
            let objectiveOwner = plan.objective == .defend
                ? (plan.attacker == pair.first ? pair.second : pair.first) : plan.attacker
            plan.assessment = (objectiveOwner == pair.first ? firstReason : secondReason) ?? .pursuing
            if relation.limitedGoals?[plan.attacker] == nil, holder == plan.attacker, plan.objective != .defend, plan.objectiveDay != nil { plan.assessment = .secured }
            if plan.assessment == .secured, plan.objectiveDay == nil { plan.objectiveDay = state.day }
            if holderChanged, let offer = relation.request, offer.kind == .peace {
                let reason = offer.sender == pair.first ? firstReason : secondReason
                if reason != offer.peaceReason {
                    relation.request = nil
                    relation.nextActionDay = max(relation.nextActionDay, state.day + CountryRelation.requestInterval)
                }
            }
            relation.warPlan = plan
            setRelation(relation, for: pair)

            for (side, other, reason, response) in [(first, second, firstReason, secondReason), (second, first, secondReason, firstReason)]
            where side.owner != state.player && !side.land.isEmpty {
                if let reason {
                    if relation.request == nil, relation.nextActionDay <= state.day,
                       other.owner != state.player || playerRequest == nil {
                        let offer = proposePeace(from: side.owner, to: other.owner, reason: reason)
                        if let offer, other.owner != state.player {
                            _ = resolveRequest(offer, accepted: response != nil, as: other.owner, campaign: campaign)
                        }
                        break
                    }
                } else if !mobilized.contains(side.owner),
                          issueWarOrder(side, plan: plan, foe: other.owner, holder: holder, campaign: campaign, trace: trace) {
                    mobilized.insert(side.owner)
                    // İhtiras savaşında boşta kalan ordular da cepheye gider.
                    if plan.objective == .ambition {
                        for _ in 0..<5 where issueWarOrder(warObservation(for: side.owner, account: ledger[side.owner]), plan: plan,
                                                           foe: other.owner, holder: holder, campaign: campaign, trace: trace) {}
                    }
                    if plan.firstOrderDay == nil {
                        plan.firstOrderDay = state.day
                        relation = relationRecord(pair)
                        relation.warPlan = plan
                        setRelation(relation, for: pair)
                    }
                }
            }
        }
    }
}
