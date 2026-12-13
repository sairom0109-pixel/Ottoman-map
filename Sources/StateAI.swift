import Foundation

struct StateAIMemory: Codable, Equatable {
    enum Goal: String, Codable {
        case stability, defense, fiscalRecovery
    }

    var goal: Goal
    var lastEvaluatedDay: Int
    var lastOrderDay: Int?

    func isValid(on day: Int) -> Bool {
        (0...day).contains(lastEvaluatedDay)
            && (lastOrderDay.map { $0 > 0 && $0 <= lastEvaluatedDay } ?? true)
    }
}

enum StateAI {
    struct Observation {
        struct Contact {
            let kind: Kind
            let province: Int
            let opponent: String

            enum Kind { case battle, siege }
        }

        struct Economy {
            let dailyCenterRevenue: Double
            let completedBuildings: [EconomicBuilding: Int]
            let activeProjects: Int
            let estimates: [EconomicBuilding: ConstructionEstimate]
            let workPaused: Bool
        }

        struct Reinforcement {
            let army: Int
            let gold: Double
            let soldiers: Int
        }

        struct Budget {
            let reviewInterval: Int
            let operatingBalance: Double
            let centerShare: Double
            let upkeep: Double
            let nearTermObligations: Double
            let regimentLimit: Int
            let recruitKind: RegimentKind
            let recruitment: [Int: RecruitmentQuote]
            let cityRecruitment: [RecruitmentQuote]
            let recruitmentTravel: [Int: Int]
            let trainingCount: Int
            let regimentCapacityUsed: Int
            let reinforcements: [Reinforcement]
        }

        let owner: String
        let day: Int
        let era: MapScenario
        let treasury: MilitaryTreasury
        let budget: Budget
        let armies: [MilitaryArmy]
        let ownProvinces: [Int]
        let localEconomies: [Int: Economy]
        let owners: [Int: String]
        let neighbors: [Int: [Int]]
        let relations: [String: RelationReadout]
        let wars: Set<CountryPair>
        let contacts: [Contact]
        let memory: StateAIMemory
    }

    enum Order {
        case save
        case construct(EconomicBuilding, province: Int)
        case recruit(RegimentKind, province: Int, cityID: String? = nil)
        case reinforce(army: Int)
        case move(army: Int, province: Int)
        case gesture(DiplomaticGesture, toward: String)
        case war(with: String)
        case peace(with: String)

        // Stable command, resource and target identifiers break score ties.
        var key: (Int, Int, Int, String) {
            switch self {
            case .construct(let building, let province): (0, province, 0, building.rawValue)
            case .recruit(let kind, let province, let city): (1, province, 0, kind.rawValue + (city ?? ""))
            case .reinforce(let army): (2, army, 0, "")
            case .move(let army, let province): (3, army, province, "")
            case .gesture(let gesture, let owner): (4, gesture == .improve ? 0 : 1, 0, owner)
            case .war(let owner): (5, 0, 0, owner)
            case .peace(let owner): (6, 0, 0, owner)
            case .save: (7, 0, 0, "")
            }
        }
    }

    struct Candidate {
        let score: Int
        let order: Order
    }

    // A policy consumes a read-only view and has no side effects.
    struct Policy: Sendable {
        let interval: Int
        let usesFullObservation: Bool
        let propose: @Sendable (Observation) -> [Candidate]

        init(interval: Int = 1, usesFullObservation: Bool = true, propose: @escaping @Sendable (Observation) -> [Candidate]) {
            self.interval = max(1, interval)
            self.usesFullObservation = usesFullObservation
            self.propose = propose
        }
    }

}

extension MilitaryEngine {
    func warRestriction(as owner: String, against other: String, campaign: CampaignRun?) -> String? {
        guard owner != other else { return nil }
        if state.vassals?[owner] == other { return "Tabi devlet metbuuna savaş açamaz." }
        if state.vassals?[other] == owner { return "Kendi tabi devletine savaş açamazsın." }
        let record = relationRecord(CountryPair(owner, other))
        if let assurance = record.assurance, state.day <= assurance.until {
            return "Saldırmazlık güvencesi \(assurance.until). günün sonuna kadar yürürlükte."
        }
        if let deadline = record.armisticeUntil, state.day <= deadline {
            return "Ateşkes \(deadline). günün sonuna kadar yürürlükte."
        }
        if let deadline = record.campaignTruceUntil, state.day <= deadline {
            return "Saldırmazlık taahhüdü \(deadline). günün sonuna kadar yürürlükte."
        }
        guard let campaign else { return nil }
        let participant = campaign.definition.start.player
        let counterpart = owner == participant ? other : other == participant ? owner : nil
        guard let counterpart, campaign.preventsWar(with: counterpart, on: state.day) else { return nil }
        return "Saldırmazlık taahhüdü \(campaign.definition.deadlineDay). günün sonuna kadar yürürlükte."
    }

    func commandIssue(as owner: String, spending: Bool = false, declaringAgainst other: String? = nil,
                      campaign: CampaignRun?, settlingPeace: Bool = false) -> String? {
        guard state.treasuries[owner] != nil,
              settlingPeace || owner == state.player || state.owners.values.contains(owner) else { return "Emir verebilen bir ülke seç." }
        if let campaign, owner == campaign.definition.start.player {
            if campaign.progress.outcome != nil { return "Yeni emirler için sonuç fermanından serbest oyuna geç." }
            if spending && campaign.needsOpening(on: state.day) { return "Önce 1877 Krizi fermanından açılış kararını ver." }
        }
        return other.flatMap { warRestriction(as: owner, against: $0, campaign: campaign) }
    }

    func stateObservation(for owner: String, memory: StateAIMemory, account: TreasuryDay? = nil,
                          reviewInterval: Int = 1, fullObservation: Bool = true, campaign: CampaignRun? = nil) -> StateAI.Observation? {
        guard owner != state.player, let treasury = state.treasuries[owner] else { return nil }
        let provinces = held(by: owner).map(\.id)
        guard !provinces.isEmpty else { return nil }
        let relations = (fullObservation ? state.treasuries.keys.sorted() : []).reduce(into: [String: RelationReadout]()) { result, other in
            result[other] = relation(between: owner, and: other)
        }
        let battles = state.battles.values.sorted { $0.province < $1.province }.compactMap { battle -> StateAI.Observation.Contact? in
            guard battle.winner == nil, battle.attacker == owner || battle.defender == owner else { return nil }
            return .init(kind: .battle, province: battle.province,
                         opponent: battle.attacker == owner ? battle.defender : battle.attacker)
        }
        let sieges = state.sieges.keys.sorted().compactMap { province -> StateAI.Observation.Contact? in
            guard let attacker = state.sieges[province]?.attacker, let holder = state.owners[province],
                  attacker == owner || holder == owner else { return nil }
            return .init(kind: .siege, province: province, opponent: attacker == owner ? holder : attacker)
        }
        let economies = Dictionary(uniqueKeysWithValues: provinces.map { province in
            let activeProjects = constructionProjects(in: province).count
            let paused = constructionIsPaused(in: province)
            var estimates: [EconomicBuilding: ConstructionEstimate] = [:]
            var levels: [EconomicBuilding: Int] = [:]
            if activeProjects == 0, !paused {
                for building in EconomicBuilding.allCases {
                    let city = automaticConstructionCity(building, in: province)
                    levels[building] = constructionLevels(in: province, cityID: city)[building] ?? 0
                    if constructionIssue(building, in: province, cityID: city, as: owner, campaign: campaign) == nil {
                        estimates[building] = constructionEstimate(building, in: province, cityID: city)
                    }
                }
            }
            return (province, StateAI.Observation.Economy(dailyCenterRevenue: regionalRevenue(in: province).treasury,
                completedBuildings: levels, activeProjects: activeProjects, estimates: estimates, workPaused: paused))
        })
        let armies = state.armies.values.filter { $0.owner == owner }.sorted { $0.id < $1.id }
        let account = account ?? treasuryProjection().accounts[owner] ?? TreasuryDay()
        let kind: RegimentKind = theater.era == .historical ? .redif : .infantry
        let reinforcements = armies.compactMap { army -> StateAI.Observation.Reinforcement? in
            guard army.regiments.contains(where: { $0.strength < $0.kind.stats.manpower }),
                  let plan = reinforcementPlan(army.id, as: owner), plan.soldiers > 0 else { return nil }
            return .init(army: army.id, gold: plan.gold, soldiers: plan.soldiers)
        }
        let trainingCount = state.regimentTraining?.filter { $0.owner == owner }.count ?? 0
        let canPlanTraining = theater.era == .historical && trainingCount == 0
        let hostileBorders = provinces.filter { province in
            (theater.links[province] ?? []).contains { neighbor in
                state.owners[neighbor].map { hostile(owner, $0) } ?? false
            }
        }
        let immediateFronts = Set((battles + sieges).map(\.province)).intersection(provinces)
        let fronts = immediateFronts.isEmpty ? hostileBorders : immediateFronts.sorted()
        let travel = canPlanTraining ? Dictionary(uniqueKeysWithValues: provinces.compactMap { province -> (Int, Int)? in
            let muster = MilitaryArmy(id: 0, owner: owner, province: province, regiments: [Regiment(kind)])
            return fronts.compactMap { militaryTravelDays(muster, to: $0) }.min().map { (province, $0) }
        }) : [:]
        let cityQuotes: [RecruitmentQuote] = canPlanTraining ? provinces.flatMap { province in
            var profiles = Set<MilitaryTerrain>()
            let occupied = Set((state.regimentTraining ?? []).map(\.cityID))
            return theater.cities(in: province).compactMap { city -> RecruitmentQuote? in
                guard !occupied.contains(city.id), let terrain = city.terrain ?? theater.territories[province]?.terrain,
                      profiles.insert(terrain).inserted else { return nil }
                return recruitmentQuote(kind, in: province, cityID: city.id, as: owner, campaign: campaign)
            }
        } : []
        let budget = StateAI.Observation.Budget(reviewInterval: reviewInterval, operatingBalance: account.operatingBalance,
                                                centerShare: account.centerShare, upkeep: account.upkeep,
                                                nearTermObligations: cashObligations(for: owner, through: state.day + reviewInterval),
                                                regimentLimit: regimentLimit(owner), recruitKind: kind,
                                                recruitment: Dictionary(uniqueKeysWithValues: provinces.map {
                                                    ($0, recruitmentQuote(kind, in: $0, as: owner, campaign: campaign))
                                                }), cityRecruitment: cityQuotes, recruitmentTravel: travel, trainingCount: trainingCount,
                                                regimentCapacityUsed: recruitmentCapacityUsed(owner), reinforcements: reinforcements)
        return .init(owner: owner, day: state.day, era: theater.era, treasury: treasury, budget: budget, armies: armies,
                     ownProvinces: provinces, localEconomies: economies, owners: state.owners, neighbors: fullObservation ? theater.links.mapValues { $0.sorted() } : [:],
                     relations: relations, wars: state.wars, contacts: battles + sieges, memory: memory)
    }

    mutating func evaluateStates(campaign: CampaignRun?, policy: StateAI.Policy?, distributed: Bool = false,
                                 trace: StateAI.TraceSink? = nil) {
        guard state.day > 0 else { return }
        let owners = Set(state.owners.values).subtracting([state.player])
        let atWar = Set(state.wars.flatMap { [$0.first, $0.second] })
        var memory = (aiMemory ?? [:]).filter { owners.contains($0.key) }
        let interval = policy?.interval ?? 1
        let scheduled = owners.sorted().filter {
            StateAI.scheduled($0, day: state.day, first: 1, interval: interval, distributed: distributed)
        }
        let accounts = policy == nil || scheduled.isEmpty ? [:] : treasuryProjection().accounts
        var orders: [(String, StateAI.Order)] = []
        var regional: [RegionalCommitment] = []
        for owner in scheduled {
            guard let funds = state.treasuries[owner], (memory[owner]?.lastEvaluatedDay ?? 0) < state.day else { continue }
            let goal: StateAIMemory.Goal = atWar.contains(owner) ? .defense : funds.gold < 0 ? .fiscalRecovery : .stability
            let prior = memory[owner] ?? .init(goal: goal, lastEvaluatedDay: state.day - 1, lastOrderDay: nil)
            var updated = StateAIMemory(goal: goal, lastEvaluatedDay: state.day, lastOrderDay: prior.lastOrderDay)
            if policy != nil, let account = accounts[owner],
               let decision = regionalAIDecision(for: owner, account: account, campaign: campaign) {
                regional.append(decision)
                updated.lastOrderDay = state.day
            } else if let policy, let observation = stateObservation(for: owner, memory: prior, account: accounts[owner], reviewInterval: interval, fullObservation: policy.usesFullObservation, campaign: campaign),
               let choice = policy.propose(observation).min(by: {
                   if $0.score != $1.score { return $0.score > $1.score }
                   return $0.order.key < $1.order.key
               }) {
                switch choice.order {
                case .save: break
                default:
                    orders.append((owner, choice.order))
                    updated.lastOrderDay = state.day
                }
            }
            memory[owner] = updated
        }
        aiMemory = memory
        // All countries plan against the same end-of-day state. Resolve once in owner ID order.
        for item in regional {
            commitRegionalPriority(item.kind, province: item.province, as: item.owner, campaign: campaign)
        }
        for (owner, order) in orders {
            apply(order, as: owner, campaign: campaign, trace: trace)
        }
    }

    private mutating func apply(_ command: StateAI.Order, as owner: String, campaign: CampaignRun?, trace: StateAI.TraceSink?) {
        switch command {
        case .save: break
        case .construct(let building, let province):
            let city = automaticConstructionCity(building, in: province)
            let before = trace == nil ? nil : projectAtSite(building, in: province, cityID: city)
            _ = construct(building, in: province, as: owner, campaign: campaign)
            if let trace, before == nil, projectAtSite(building, in: province, cityID: city) != nil {
                trace(.init(owner: owner, kind: .building, detail: building.rawValue, province: province))
            }
        case .recruit(let kind, let province, let city):
            let count = trace == nil ? 0 : recruitmentCapacityUsed(owner)
            _ = recruit(kind, province: province, cityID: city, as: owner, campaign: campaign)
            if let trace, recruitmentCapacityUsed(owner) > count {
                trace(.init(owner: owner, kind: .recruit, detail: kind.rawValue, province: province))
            }
        case .reinforce(let army):
            let strength = state.armies[army]?.strength ?? 0
            _ = reinforce(army, as: owner, campaign: campaign)
            if let trace, let updated = state.armies[army], updated.strength > strength {
                trace(.init(owner: owner, kind: .reinforce, detail: String(updated.strength - strength), province: updated.province))
            }
        case .move(let army, let province): _ = order(army, to: province, as: owner, campaign: campaign)
        case .gesture(let gesture, let other): _ = perform(gesture, toward: other, as: owner, campaign: campaign)
        case .war(let other): _ = setWar(with: other, declared: true, as: owner, campaign: campaign)
        case .peace(let other): _ = setWar(with: other, declared: false, as: owner, campaign: campaign)
        }
    }
}
