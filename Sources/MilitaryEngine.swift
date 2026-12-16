import Foundation

struct MilitaryTerritory {
    let id: Int
    let name: String
    let owner: String
    let ownerName: String
    let center: CGPoint
    let population: Int
    let income: Double
    let terrain: MilitaryTerrain
    let fort: Int
    let isCapital: Bool
}

struct MilitaryTheater {
    let era: MapScenario
    let territories: [Int: MilitaryTerritory]
    let links: [Int: Set<Int>]
    var provinceIDsByKey: [String: Int] = [:] {
        didSet {
            provinceKeys = Self.keys(provinceIDsByKey)
            hasCities = Self.hasCities(provinceKeys, era: era)
        }
    }
    /// Bu haritada şehir bölgesi olan vilayet var mı (kendi döneminin atlasından).
    private(set) var hasCities = false
    /// Ters sözlük: şehir sorguları sık çalışır, her seferinde anahtar aramasın.
    private(set) var provinceKeys: [Int: String] = [:]

    init(era: MapScenario, territories: [Int: MilitaryTerritory], links: [Int: Set<Int>], provinceIDsByKey: [String: Int] = [:]) {
        self.era = era
        self.territories = territories
        self.links = links
        self.provinceIDsByKey = provinceIDsByKey
        provinceKeys = Self.keys(provinceIDsByKey)
        hasCities = Self.hasCities(provinceKeys, era: era)
    }

    private static func hasCities(_ keys: [Int: String], era: MapScenario) -> Bool {
        keys.values.contains { key in
            HistoricalCityAtlas.citiesByProvince[key]?.first.map { HistoricalCityAtlas.era(ofCity: $0.id) == era } == true
        }
    }

    private static func keys(_ ids: [String: Int]) -> [Int: String] {
        Dictionary(ids.map { ($0.value, $0.key) }, uniquingKeysWith: min)
    }

    func territory(withKey key: String) -> MilitaryTerritory? {
        provinceIDsByKey[key].flatMap { territories[$0] }
    }
}

struct Regiment: Codable, Equatable {
    var kind: RegimentKind
    var strength: Int
    var morale: Double
    var foundingCityID: String?

    init(_ kind: RegimentKind) {
        self.kind = kind
        strength = kind.stats.manpower
        morale = kind.stats.morale
    }
}

struct ArmyMovement: Codable {
    let destination: Int
    let days: Int
    var remaining: Int
    var route: [Int]
    // A first leg ordered partway through a day uses the rest of that day.
    var departurePhase: Double? = nil

    var stops: [Int] { [destination] + route }

    func visualProgress(at dayProgress: Double) -> Double {
        let start = remaining == days ? departurePhase ?? 0 : 0
        let fraction = min(1, max(0, (dayProgress - start) / max(0.000001, 1 - start)))
        return (Double(days - remaining) + fraction) / Double(days)
    }
}

struct CityCommission: Codable {
    let cityID: String
    let ordinal: Int
    let name: String
    let generatedGeneral: MilitaryGeneral?
    var atFoundingCity = true
}

struct MilitaryArmy: Codable, Identifiable {
    let id: Int
    let owner: String
    var province: Int
    var regiments: [Regiment]
    var general: String?
    var movement: ArmyMovement?
    var lastSupplyReceived: Double?
    var supplyStock: Double?
    var routeAfterOccupation: [Int]?
    var commission: CityCommission?
    var stationCity: String?
    var cityMarch: CityMarch?
    var needsCityTarget: Bool?

    var displayName: String { commission?.name ?? "Ordu #\(id)" }

    var strength: Int { regiments.reduce(0) { $0 + $1.strength } }
    var morale: Double {
        guard !regiments.isEmpty else { return 0 }
        return regiments.reduce(0) { $0 + $1.morale } / Double(regiments.count)
    }
}

struct MilitaryTreasury: Codable {
    var gold: Double
    var manpower: Int
}

struct MilitaryBattle: Codable {
    let province: Int
    let attacker: String
    let defender: String
    var days = 0
    var attackerLosses = 0
    var defenderLosses = 0
    var winner: String?
}

struct MilitarySiege: Codable {
    let attacker: String
    var progress: Double
}

struct CountryPair: Codable, Equatable, Hashable {
    let first: String
    let second: String

    init(_ a: String, _ b: String) {
        first = min(a, b)
        second = max(a, b)
    }
}

typealias MilitaryWar = CountryPair

struct MilitaryState: Codable {
    var day = 0
    var player: String
    var owners: [Int: String]
    var treasuries: [String: MilitaryTreasury]
    var armies: [Int: MilitaryArmy]
    var wars: Set<MilitaryWar> = []
    var battles: [Int: MilitaryBattle] = [:]
    var sieges: [Int: MilitarySiege] = [:]
    var nextArmy: Int
    var cityCommissionCounts: [String: Int]?
    var cityOwners: [String: String]?
    var cityForts: [String: Int]?
    var cityFortProjects: [String: CityFortProject]?
    var citySieges: [String: MilitarySiege]?
    var cityBattles: [String: MilitaryBattle]?
    var buildings: [Int: [EconomicBuilding: Int]]?
    var construction: [Int: [EconomicBuilding: ConstructionProject]]?
    var regimentTraining: [RegimentTraining]?
    var nextTrainingID: Int?
    var cityBuildings: [String: [EconomicBuilding: Int]]?
    var cityConstruction: [String: [EconomicBuilding: ConstructionProject]]?
    var relations: [CountryPair: CountryRelation]?
    var finance: CampaignFinanceState?
    var regionalCommitments: [Int: RegionalCommitment]?
    var regionalAdvanceAfter: [String: Int]?
    var regionalOutcomes: [RegionalOutcome]?
    var treasuryDay: TreasuryDayReport?
    var treasuryPending: TreasuryDayReport.Pending?
    var intelligence: [String: CountryIntelligence]?
    var scouts: [Int: ScoutOrder]?
    var scoutNotices: [DispatchNotice]?
    var supplyCenters: [String: Int]?
    var stateAI: [String: StateAIMemory]?
    /// Tabi devlet → metbuu (barış antlaşmasıyla).
    var vassals: [String: String]?
    /// Barıştan sonra süren tazminat taksitleri ve ticaret payları.
    var treatyObligations: [TreatyObligation]?
    /// Kıyı yapıları (şehir → 1 Liman, 2 Tersane); yoksa 1877'nin tarihî limanları geçerlidir.
    var harbors: [String: Int]?
    var harborProjects: [String: HarborProject]?
    var shipOrders: [String: ShipOrder]?
    var fleets: [Int: MilitaryFleet]?
    var nextFleet: Int?
    /// Ülke → uygulanmış ıslahatlar (Reforms.swift) ve sürmekte olan ıslahat.
    var reforms: [String: [String]]?
    var reformProjects: [String: ReformProject]?
    /// Vilayet → asayiş (Stability.swift).
    var stability: [Int: ProvinceStability]?
    /// Serbest oyunun olayları, millî hedefleri ve prestiji (Chronicle.swift).
    var chronicle: ChronicleState?
}

struct MilitaryEngine {
    let theater: MilitaryTheater
    let restoredFromSave: Bool
    private let regionalEconomy: [Int: CampaignEconomy.Region]
    let financeDefinition: CampaignDefinition?
    var state: MilitaryState
    var trainingNotices: [DispatchNotice] = []
    var aiMemory: [String: StateAIMemory]? {
        get { state.stateAI }
        set { state.stateAI = newValue }
    }
    var financeState: CampaignFinanceState? {
        get { state.finance }
        set { state.finance = newValue }
    }

    private static let historicalRemittances = (try? CampaignDefinition.load(id: CampaignDefinition.featuredID))?
        .economy?.regions.filter { $0.value.remittance != nil } ?? [:]

    init(theater: MilitaryTheater, saved: MilitaryState? = nil, economy: CampaignEconomy? = nil,
         campaign: CampaignDefinition? = nil) {
        self.theater = theater
        let definitionForEra = campaign?.start.scenario == theater.era ? campaign : nil
        financeDefinition = theater.era == .historical && definitionForEra?.economy?.finance != nil ? definitionForEra : nil
        let remittances = theater.era == .historical ? Self.historicalRemittances : [:]
        let profiles = remittances.merging((definitionForEra?.economy ?? economy)?.regions ?? [:]) { _, chosen in chosen }
        regionalEconomy = profiles.reduce(into: [:]) { regions, entry in
            if let id = theater.provinceIDsByKey[entry.key] { regions[id] = entry.value }
        }
        let territories = theater.territories.values.sorted { $0.id < $1.id }
        let groups = Dictionary(grouping: territories, by: \.owner)
        if let saved = saved.map({ Self.addReferenceTerritories(to: $0, theater: theater, groups: groups) }),
           Self.canRestore(saved, theater: theater, owners: Set(groups.keys)),
           Self.canRestoreFinance(saved, campaign: financeDefinition, owners: Set(groups.keys)) {
            restoredFromSave = true
            state = saved
            restoreTrainingReceipts()
            stopLegacyCityOffensives()
            let landed = Set(saved.owners.values)
            state.stateAI = saved.stateAI?.filter { $0.key != saved.player && landed.contains($0.key) }
            state.finance = financeDefinition.flatMap { definition in
                saved.finance ?? .init(campaignID: definition.id, owner: definition.start.player, lastProcessedDay: saved.day)
            }
            initializeSupply()
            if state.intelligence == nil { refreshIntelligence() }
            return
        }
        restoredFromSave = false
        let preferred = theater.era == .historical ? "ottoman" : "TUR"
        var armies: [Int: MilitaryArmy] = [:]
        var treasuries: [String: MilitaryTreasury] = [:]
        for (index, owner) in groups.keys.sorted().enumerated() {
            let land = groups[owner] ?? []
            guard let capital = land.first(where: \.isCapital) ?? land.first else { continue }
            let large = land.reduce(0) { $0 + $1.population } > 8_000_000 || land.count >= 3
            let front: RegimentKind = theater.era == .historical ? .regular : .mechanized
            let flank: RegimentKind = theater.era == .historical ? .cavalry : .armor
            let support: RegimentKind = theater.era == .historical ? .fieldGun : .howitzer
            let kinds = large ? [front, front, flank, support] : [front, front]
            armies[index + 1] = MilitaryArmy(id: index + 1, owner: owner, province: capital.id,
                                           regiments: kinds.map(Regiment.init))
            let pool = Self.capacity(of: land)
            treasuries[owner] = MilitaryTreasury(gold: large ? 540 : 275, manpower: pool / 2)
        }
        state = MilitaryState(player: groups[preferred] == nil ? groups.keys.sorted().first ?? "" : preferred,
                              owners: Dictionary(uniqueKeysWithValues: territories.map { ($0.id, $0.owner) }),
                              treasuries: treasuries, armies: armies, nextArmy: groups.count + 1,
                              cityOwners: [:])
        if let definition = financeDefinition {
            state.finance = .init(campaignID: definition.id, owner: definition.start.player, lastProcessedDay: 0)
        }
        initializeSupply()
        refreshIntelligence()
    }

    private mutating func initializeSupply() {
        guard theater.era == .historical else { return }
        if state.supplyCenters == nil {
            let land = Dictionary(grouping: theater.territories.values, by: { state.owners[$0.id] ?? $0.owner })
            state.supplyCenters = land.mapValues { areas in
                areas.sorted { a, b in
                    let aSeat = a.isCapital && a.owner == state.owners[a.id]
                    let bSeat = b.isCapital && b.owner == state.owners[b.id]
                    return aSeat != bSeat ? aSeat : a.id < b.id
                }[0].id
            }
        }
        for (id, army) in state.armies where army.supplyStock == nil {
            state.armies[id]?.supplyStock = 5 * army.supplyDemand
        }
    }

    private static func addReferenceTerritories(to saved: MilitaryState, theater: MilitaryTheater,
                                                groups: [String: [MilitaryTerritory]]) -> MilitaryState {
        guard theater.era == .historical else { return saved }
        var state = saved
        for key in ["jabal-shammar", "abu-dhabi", "aden", "bornu", "dahomey", "ethiopia", "yettishar", "pondicherry", "faroe", "kuwait", "bahrain"] {
            guard let id = theater.provinceIDsByKey[key], let territory = theater.territories[id],
                  state.owners[id] == nil else { continue }
            state.owners[id] = territory.owner
            if state.treasuries[territory.owner] == nil, let land = groups[territory.owner] {
                state.treasuries[territory.owner] = MilitaryTreasury(gold: 275, manpower: capacity(of: land) / 2)
            }
        }
        return state
    }

    private static func canRestoreFinance(_ state: MilitaryState, campaign: CampaignDefinition?, owners: Set<String>) -> Bool {
        guard let campaign, let rules = campaign.economy?.finance else { return true }
        guard state.player == campaign.start.player else { return false }
        guard let finance = state.finance else { return true }
        return finance.campaignID == campaign.id && finance.owner == state.player
            && finance.isValid(day: state.day, rules: rules, owners: owners)
    }

    private static func canRestore(_ state: MilitaryState, theater: MilitaryTheater, owners: Set<String>) -> Bool {
        guard (0...1_000_000).contains(state.day), owners.contains(state.player),
              Set(state.treasuries.keys) == owners, Set(state.owners.keys) == Set(theater.territories.keys),
              state.owners.values.allSatisfy(owners.contains),
              state.armies.count <= 4096, state.nextArmy > (state.armies.keys.max() ?? 0),
              state.nextArmy < 10_000_000 else { return false }
        return validNaval(state, theater: theater, owners: owners)
            && state.treasuries.values.allSatisfy { $0.gold.isFinite && abs($0.gold) <= 1_000_000 && (0...100_000).contains($0.manpower) }
            && (state.intelligence?.allSatisfy { owner, ledger in
                owners.contains(owner) && ledger.armies.allSatisfy { id, report in
                    id == report.id && owners.contains(report.owner) && report.owner != owner
                        && theater.territories[report.province] != nil && (0...state.day).contains(report.day)
                        && (1...64_000).contains(report.strength)
                } && ledger.provinces.allSatisfy { province, report in
                    theater.territories[province] != nil && (0...state.day).contains(report.day)
                }
            } ?? true)
            && (state.scouts?.allSatisfy { id, order in
                state.armies[id]?.owner == order.owner && theater.links[order.origin]?.contains(order.target) == true
                    && order.due > state.day && order.due <= state.day + Self.scoutDays
            } ?? true)
            && (state.stateAI?.allSatisfy { owners.contains($0.key) && $0.value.isValid(on: state.day) } ?? true)
            && (state.regionalCommitments?.allSatisfy { id, item in
                id == item.province && theater.territories[id] != nil && owners.contains(item.owner)
                    && (0...state.day).contains(item.signedDay) && item.due > state.day && item.due <= 1_000_000
                    && (0.5...1000).contains(item.dailyGold) && (0...item.dailyGold * 6 + 0.00001).contains(item.diverted)
                    && (item.cityID.map { theater.province(forCity: $0) == id && item.kind == .investment } ?? true)
                    && (0...6).contains(item.interruptedDays) && (item.kind == .investment) == (item.building != nil)
            } ?? true)
            && (state.regionalAdvanceAfter?.allSatisfy { owners.contains($0.key) && (0...state.day + 24).contains($0.value) } ?? true)
            && (state.regionalOutcomes.map { $0.count <= 96 && $0.allSatisfy {
                owners.contains($0.owner) && theater.territories[$0.province] != nil && (0...state.day).contains($0.day)
            } } ?? true)
            && (state.treasuryDay.map { report in
                report.owner == state.player && report.day == state.day && report.movements.count <= 256
                    && abs(report.opening) <= 1_000_000 && abs(report.closing) <= 1_000_000
                    && report.movements.allSatisfy { abs($0.gold) <= 1_000_000_000 } && report.reconciles
            } ?? true)
            && (state.treasuryPending.map { pending in
                pending.owner == state.player && abs(pending.opening) <= 1_000_000 && pending.movements.count <= 64
                    && pending.movements.allSatisfy { abs($0.gold) <= 1_000_000_000 }
            } ?? true)
            && (state.buildings?.allSatisfy { province, buildings in
                theater.territories[province] != nil
                    && buildings.values.allSatisfy { (1...EconomicBuilding.maximumLevel).contains($0) }
            } ?? true)
            && (state.construction?.allSatisfy { province, projects in
                theater.territories[province] != nil && projects.allSatisfy { building, project in
                    validProject(project, building: building, level: state.buildings?[province]?[building] ?? 0)
                }
            } ?? true)
            && (state.cityOwners?.allSatisfy { theater.province(forCity: $0.key) != nil && owners.contains($0.value) } ?? true)
            && (state.cityForts?.allSatisfy { theater.province(forCity: $0.key) != nil && (1...3).contains($0.value) } ?? true)
            && (state.cityFortProjects?.allSatisfy { theater.province(forCity: $0.key) != nil && owners.contains($0.value.owner)
                && (2...3).contains($0.value.level) && (1...16).contains($0.value.remaining) } ?? true)
            && (state.cityCommissionCounts?.allSatisfy { (1..<10_000_000).contains($0.value) } ?? true)
            && (state.regimentTraining.map { queue in
                let ids = queue.compactMap(\.id)
                return queue.count <= 4096 && Set(ids).count == ids.count
                    && queue.allSatisfy { order in
                        guard let province = theater.province(forCity: order.cityID) else { return false }
                        return order.kind.era == .historical && owners.contains(order.owner)
                            && (0...11).contains(order.remainingDays)
                            && (order.id.map { (1...1_000_000_000).contains($0) } ?? true)
                            && (order.province.map { $0 == province } ?? true)
                            && (order.paidGold.map { (0...1_000_000).contains($0) } ?? true)
                            && (order.reservedManpower.map { $0 == order.kind.stats.manpower } ?? true)
                            && (order.totalDays.map { (1...11).contains($0) && order.remainingDays <= $0 } ?? true)
                    }
            } ?? true)
            && (state.nextTrainingID.map { (1...1_000_004_097).contains($0) } ?? true)
            && (state.cityBuildings?.allSatisfy { city, buildings in
                theater.province(forCity: city) != nil
                    && buildings.values.allSatisfy { (1...EconomicBuilding.maximumLevel).contains($0) }
            } ?? true)
            && (state.cityConstruction?.allSatisfy { city, projects in
                theater.province(forCity: city) != nil && projects.allSatisfy { building, project in
                    validProject(project, building: building, level: state.cityBuildings?[city]?[building] ?? 0)
                }
            } ?? true)
            && state.wars.allSatisfy { owners.contains($0.first) && owners.contains($0.second) && $0.first < $0.second }
            && (state.relations?.allSatisfy { pair, relation in
                owners.contains(pair.first) && owners.contains(pair.second) && pair.first < pair.second
                    && CountryRelation.range.contains(relation.score)
                    && (0...(state.day + CountryRelation.requestInterval)).contains(relation.nextActionDay)
                    && relation.validDiplomacy(for: pair, on: state.day)
                    && (relation.limitedGoals?.allSatisfy { owner, goal in
                        (owner == pair.first || owner == pair.second) && theater.territories[goal.province] != nil
                            && (0...LimitedWarGoal.duration).contains(goal.heldDays)
                    } ?? true)
                    && (relation.supplyHoldDays?.allSatisfy { owner, day in
                        (owner == pair.first || owner == pair.second) && (0...state.day).contains(day)
                    } ?? true)
                    && (relation.warPlan.map { $0.isValid(for: pair, on: state.day, territories: theater.territories) } ?? true)
                    && (relation.pastWarPlans.map { history in
                        history.count <= 4 && history.allSatisfy {
                            $0.endedDay != nil && $0.isValid(for: pair, on: state.day, territories: theater.territories)
                        }
                    } ?? true)
            } ?? true)
            && state.battles.allSatisfy { key, battle in
                key == battle.province && theater.territories[key] != nil
                    && owners.contains(battle.attacker) && owners.contains(battle.defender)
                    && (0...1_000_000).contains(battle.days) && (0...10_000_000).contains(battle.attackerLosses)
                    && (0...10_000_000).contains(battle.defenderLosses)
            }
            && state.sieges.allSatisfy { theater.territories[$0.key] != nil && owners.contains($0.value.attacker)
                && (0...100).contains($0.value.progress) }
            && state.armies.allSatisfy { key, army in
                key == army.id && owners.contains(army.owner) && theater.territories[army.province] != nil
                    && (army.stationCity.map { theater.province(forCity: $0) == army.province } ?? true)
                    && (army.cityMarch.map { march in
                        theater.province(forCity: march.target) != nil && (1...365).contains(march.days)
                            && (1...march.days).contains(march.remaining) && (0...1).contains(march.departurePhase)
                            && march.route.count <= theater.territories.count
                            && march.route.allSatisfy { theater.territories[$0] != nil }
                            && (march.waypoints?.count ?? 0) <= 400
                    } ?? true)
                    && army.regiments.count <= 128 && !army.regiments.isEmpty
                    && army.regiments.allSatisfy { $0.kind.era == theater.era
                        && (1...$0.kind.stats.manpower).contains($0.strength)
                        && (0...$0.kind.stats.morale).contains($0.morale) }
                    && (army.movement.map { move in
                        theater.territories[move.destination] != nil && (1...365).contains(move.days)
                            && (1...move.days).contains(move.remaining)
                            && (move.departurePhase.map { (0...1).contains($0) } ?? true) && move.route.count <= theater.territories.count
                            && move.route.allSatisfy { theater.territories[$0] != nil }
                    } ?? true)
                    && (army.routeAfterOccupation.map { route in
                        route.count <= theater.territories.count && route.allSatisfy { theater.territories[$0] != nil }
                    } ?? true)
            }
    }

    func ownerName(_ id: String) -> String {
        theater.territories.values.first { $0.owner == id }?.ownerName ?? id
    }

    private static func capacity(of land: [MilitaryTerritory]) -> Int {
        guard !land.isEmpty else { return 0 }
        return min(100_000, 1_600 + land.count * 800 + land.reduce(0) { $0 + $1.population } / 18_000)
    }

    func held(by owner: String) -> [MilitaryTerritory] {
        theater.territories.values.filter { state.owners[$0.id] == owner }.sorted { $0.id < $1.id }
    }

    private static func validProject(_ project: ConstructionProject, building: EconomicBuilding, level: Int) -> Bool {
        guard (0..<EconomicBuilding.maximumLevel).contains(level) else { return false }
        let baseDays = building.constructionDays(currentLevel: level)
        let scheduled = project.scheduledDays ?? baseDays
        return (1...baseDays).contains(scheduled) && (1...scheduled).contains(project.remainingDays)
            && (project.paidGold.map { $0 == EconomicBuilding.cost(forDays: scheduled) } ?? true)
    }

    func cityBuildingLevels(_ cityID: String) -> [EconomicBuilding: Int] {
        state.cityBuildings?[cityID] ?? [:]
    }

    func buildingLevels(in province: Int) -> [EconomicBuilding: Int] {
        var levels = state.buildings?[province] ?? [:]
        guard state.cityBuildings != nil else { return levels }
        for city in theater.cities(in: province) {
            levels.merge(cityBuildingLevels(city.id), uniquingKeysWith: +)
        }
        return levels
    }

    func automaticConstructionCity(_ building: EconomicBuilding, in province: Int) -> String? {
        guard let preferred = theater.defaultCity(in: province) else { return nil }
        if cityBuildingLevels(preferred)[building, default: 0] < EconomicBuilding.maximumLevel { return preferred }
        return theater.cities(in: province).first {
            cityBuildingLevels($0.id)[building, default: 0] < EconomicBuilding.maximumLevel
        }?.id ?? preferred
    }

    func constructionLevels(in province: Int, cityID: String? = nil) -> [EconomicBuilding: Int] {
        if let city = cityID ?? theater.defaultCity(in: province) { return cityBuildingLevels(city) }
        return state.buildings?[province] ?? [:]
    }

    func projectAtSite(_ building: EconomicBuilding, in province: Int, cityID: String?) -> ConstructionProject? {
        if let cityID { return state.cityConstruction?[cityID]?[building] }
        return state.construction?[province]?[building]
    }

    func constructionProjects(in province: Int) -> [(building: EconomicBuilding, cityID: String?, project: ConstructionProject)] {
        let legacy: [(building: EconomicBuilding, cityID: String?, project: ConstructionProject)] = EconomicBuilding.allCases.compactMap { building in
            state.construction?[province]?[building].map { (building, nil as String?, $0) }
        }
        guard state.cityConstruction != nil else { return legacy }
        return legacy + theater.cities(in: province).flatMap { city -> [(EconomicBuilding, String?, ConstructionProject)] in
            EconomicBuilding.allCases.compactMap { building in
                state.cityConstruction?[city.id]?[building].map { (building, city.id as String?, $0) }
            }
        }
    }

    func constructionProject(_ building: EconomicBuilding, in province: Int) -> ConstructionProject? {
        constructionProjects(in: province).first { $0.building == building }?.project
    }

    func economyProfile(in province: Int) -> CampaignEconomy.Region? {
        regionalEconomy[province]
    }

    func remittance(in province: Int) -> CampaignEconomy.Remittance? {
        guard let rule = economyProfile(in: province)?.remittance, state.owners[province] == rule.owner else { return nil }
        return rule
    }

    func territoryName(in province: Int) -> String? {
        if let rule = economyProfile(in: province)?.remittance, remittance(in: province) == nil,
           let name = rule.nameAfterConquest { return name }
        return theater.territories[province]?.name
    }

    func treasuryShare(in province: Int) -> Double {
        Double(remittance(in: province)?.treasuryPercent ?? 100) / 100
    }

    private func specialty(for building: EconomicBuilding, in province: Int) -> CampaignEconomy.Specialty? {
        guard let specialty = economyProfile(in: province)?.specialty, specialty.building == building else { return nil }
        return specialty
    }

    func buildingIncomePerLevel(_ building: EconomicBuilding, in province: Int) -> Double {
        building.incomePerLevel * Double(specialty(for: building, in: province)?.incomePercent ?? 100) / 100
    }

    func buildingIncome(in province: Int) -> Double {
        legacyBuildingIncome(in: province) + cityBuildingsIncome(in: province)
    }

    func legacyBuildingIncome(in province: Int) -> Double {
        production(from: state.buildings?[province] ?? [:], in: province, owner: state.owners[province])
    }

    func cityBuildingsIncome(in province: Int) -> Double {
        guard state.cityBuildings != nil else { return 0 }
        return theater.cities(in: province).reduce(0) {
            $0 + production(from: cityBuildingLevels($1.id), in: province, owner: cityOwner($1.id) ?? state.owners[province])
        }
    }

    private func production(from levels: [EconomicBuilding: Int], in province: Int, owner: String?) -> Double {
        EconomicBuilding.allCases.reduce(0.0) { sum, building in
            let level = levels[building, default: 0]
            guard level > 0, building.incomePerLevel > 0 else { return sum }
            return sum + EconomicBuilding.cumulativeYield(level) * buildingIncomePerLevel(building, in: province)
                * (building == .trade ? tradeFactor(for: owner) : 1)
        }
    }

    /// Ticaret Hanı çarpanı: savaşta yarıya iner; dost komşu (ilişki +30 ve üstü) başına +%10, en çok +%30.
    func tradeFactor(for owner: String?) -> Double {
        guard let owner else { return 1 }
        if state.wars.contains(where: { $0.first == owner || $0.second == owner }) { return EconomicBuilding.tradeWarFactor }
        var neighbors = Set<String>()
        for (province, holder) in state.owners where holder == owner {
            for link in theater.links[province] ?? [] {
                if let other = state.owners[link], other != owner { neighbors.insert(other) }
            }
        }
        let friends = neighbors.filter {
            (state.relations?[CountryPair(owner, $0)]?.score ?? 0) >= EconomicBuilding.tradeFriendScore
        }.count
        return 1 + EconomicBuilding.tradeFriendBonus * Double(min(EconomicBuilding.tradeFriendCap, friends))
    }

    func regionalRevenue(in province: Int) -> RegionalRevenue {
        let produced = dailyIncome(in: province)
        return RegionalRevenue(produced: produced, treasury: produced * treasuryShare(in: province))
    }

    func dailyIncome(in province: Int) -> Double {
        (theater.territories[province]?.income ?? 0) + buildingIncome(in: province)
    }

    func treasuryBuildingIncome(_ building: EconomicBuilding, in province: Int) -> Double {
        // Vilayetteki her şehrin seviyesi ayrı ayrı azalan getiriyle sayılır.
        let sites = [production(from: (state.buildings?[province] ?? [:]).filter { $0.key == building }, in: province,
                                owner: state.owners[province])]
            + (state.cityBuildings == nil ? [] : theater.cities(in: province).map { city in
                production(from: cityBuildingLevels(city.id).filter { $0.key == building }, in: province,
                           owner: cityOwner(city.id) ?? state.owners[province])
            })
        return sites.reduce(0, +) * treasuryShare(in: province)
    }

    func cityBuildingIncome(_ cityID: String) -> RegionalRevenue {
        guard let province = theater.province(forCity: cityID) else { return .init(produced: 0, treasury: 0) }
        let levels = cityBuildingLevels(cityID)
        let produced = production(from: levels, in: province, owner: cityOwner(cityID) ?? state.owners[province])
        return .init(produced: produced, treasury: produced * treasuryShare(in: province))
    }

    func constructionEstimate(_ building: EconomicBuilding, in province: Int, cityID: String? = nil) -> ConstructionEstimate {
        estimate(building, in: province, site: cityID ?? automaticConstructionCity(building, in: province))
    }

    private func estimate(_ building: EconomicBuilding, in province: Int, site: String?) -> ConstructionEstimate {
        let level = site.map { cityBuildingLevels($0)[building] ?? 0 } ?? state.buildings?[province]?[building] ?? 0
        let baseDays = building.constructionDays(currentLevel: level)
        let planned = specialty(for: building, in: province)?.duration(for: baseDays) ?? baseDays
        let builder = site.flatMap { cityOwner($0) } ?? state.owners[province]
        let speed = builder.map { reformModifier(.constructionDays, for: $0) } ?? 0
        let duration = projectAtSite(building, in: province, cityID: site).map { $0.scheduledDays ?? baseDays }
            ?? (speed == 0 ? planned : max(1, min(planned, Int((Double(planned) * (1 + speed)).rounded()))))
        let local = buildingIncomePerLevel(building, in: province) * EconomicBuilding.marginalYield(atLevel: level)
            * (building == .trade ? tradeFactor(for: builder) : 1)
        return ConstructionEstimate(duration: duration, localDailyGain: local, treasuryDailyGain: local * treasuryShare(in: province))
    }

    func constructionPauseReason(in province: Int) -> String? {
        if activeBattle(in: province) != nil { return "Muharebe" }
        if state.sieges[province] != nil { return "Kuşatma" }
        if inRevolt(province) { return "İsyan" }
        return nil
    }

    func constructionIsPaused(in province: Int) -> Bool {
        constructionPauseReason(in: province) != nil
    }

    func ongoingInvestments(in province: Int) -> [ConstructionInvestment] {
        constructionProjects(in: province).map { item in
            ConstructionInvestment(province: province, cityID: item.cityID, building: item.building,
                place: item.cityID.flatMap { HistoricalCityAtlas.citiesByID[$0]?.name }
                    ?? territoryName(in: province) ?? "Vilayet",
                project: item.project, pauseReason: constructionPauseReason(in: province))
        }
    }

    func ongoingInvestments(for owner: String) -> [ConstructionInvestment] {
        held(by: owner).flatMap { ongoingInvestments(in: $0.id) }
    }

    func dailyBalance(for owner: String) -> Double {
        treasuryProjection().accounts[owner]?.cashChange ?? 0
    }

    func constructionIssue(_ building: EconomicBuilding, in province: Int, cityID: String? = nil,
                           as actor: String? = nil, campaign: CampaignRun? = nil) -> String? {
        let owner = actor ?? state.player
        if let issue = commandIssue(as: owner, spending: true, campaign: campaign) { return issue }
        if let cityID, theater.province(forCity: cityID) != province { return "Bu şehir seçilen vilayete bağlı değil." }
        let site = cityID ?? automaticConstructionCity(building, in: province)
        guard (site.flatMap { cityOwner($0) } ?? state.owners[province]) == owner else {
            return "Yalnızca kendi kontrolündeki bölgede inşa edebilirsin."
        }
        if let reason = site.flatMap({ cityWorkPaused($0) }) ?? constructionPauseReason(in: province) {
            switch reason {
            case "Muharebe": return "Muharebe sırasında inşa yapılamaz."
            case "İsyan": return "Vilayette isyan var. Asayiş sağlanmadan inşa yapılamaz."
            default: return "Vilayet kuşatma altında. İnşa yapılamaz."
            }
        }
        guard projectAtSite(building, in: province, cityID: site) == nil else {
            return "Bu binanın inşaatı sürüyor."
        }
        if site != nil, state.cityConstruction?.contains(where: {
            !$0.value.isEmpty && theater.province(forCity: $0.key) == province
        }) == true {
            return "Vilayetin şehir inşaat kapasitesi dolu. Açık proje tamamlanınca yeni işe başlanabilir."
        }
        let level = constructionLevels(in: province, cityID: site)[building] ?? 0
        guard level < EconomicBuilding.maximumLevel else { return "En yüksek seviyeye ulaşıldı." }
        guard (state.treasuries[owner]?.gold ?? 0) >= Double(estimate(building, in: province, site: site).cost) else {
            return "Hazine yetersiz."
        }
        return nil
    }

    mutating func construct(_ building: EconomicBuilding, in province: Int, cityID: String? = nil,
                            as actor: String? = nil, campaign: CampaignRun? = nil) -> String {
        let owner = actor ?? state.player
        if let issue = constructionIssue(building, in: province, cityID: cityID, as: owner, campaign: campaign) { return issue }
        let site = cityID ?? automaticConstructionCity(building, in: province)
        let estimate = estimate(building, in: province, site: site)
        let name = building.name(in: theater.era)
        let place = site.flatMap { HistoricalCityAtlas.citiesByID[$0]?.name }
        let expense = place.map { "\($0) · \(name) · İnşaat gideri" } ?? "İnşaat gideri"
        guard adjustGold(for: owner, by: -Double(estimate.cost), title: expense) else { return "Hazine yetersiz." }
        let project = ConstructionProject(remainingDays: estimate.duration, scheduledDays: estimate.duration,
                                          paidGold: site == nil ? nil : estimate.cost)
        if let site {
            if state.cityConstruction == nil { state.cityConstruction = [:] }
            state.cityConstruction?[site, default: [:]][building] = project
        } else {
            if state.construction == nil { state.construction = [:] }
            state.construction?[province, default: [:]][building] = project
        }
        let location = place.map { "\($0) · " } ?? ""
        return "\(location)\(name) · İnşaat başladı, \(estimate.duration) gün."
    }

    private mutating func advanceConstruction() {
        let paused = Set(state.battles.keys.filter { activeBattle(in: $0) != nil }).union(state.sieges.keys)
            .union((state.stability ?? [:]).filter { $0.value.revolt == true }.keys)
        Self.advanceProjects(&state.construction, levels: &state.buildings) { !paused.contains($0) }
        let theater = theater
        let pausedCities = Set((state.citySieges ?? [:]).keys).union((state.cityBattles ?? [:]).filter { $0.value.winner == nil }.keys)
        Self.advanceProjects(&state.cityConstruction, levels: &state.cityBuildings) { city in
            theater.province(forCity: city).map { !paused.contains($0) && !pausedCities.contains(city) } ?? false
        }
    }

    private static func advanceProjects<Key: Hashable>(_ queue: inout [Key: [EconomicBuilding: ConstructionProject]]?,
                                                       levels: inout [Key: [EconomicBuilding: Int]]?,
                                                       canAdvance: (Key) -> Bool) {
        guard let queued = queue else { return }
        for (site, projects) in queued where canAdvance(site) {
            var pending = projects
            for (building, project) in projects {
                if project.remainingDays == 1 {
                    if levels == nil { levels = [:] }
                    levels?[site, default: [:]][building, default: 0] += 1
                    pending.removeValue(forKey: building)
                } else {
                    pending[building]?.remainingDays -= 1
                }
            }
            queue?[site] = pending.isEmpty ? nil : pending
        }
        if queue?.isEmpty == true { queue = nil }
    }

    func manpowerCapacity(_ owner: String) -> Int { Self.capacity(of: held(by: owner)) }

    func regimentLimit(_ owner: String) -> Int {
        Self.regimentLimit(in: held(by: owner), barracks: barracksRegiments(owner))
    }

    /// Ülkenin elindeki kışlaların verdiği ek alay sınırı (EconomicBuilding.barracks).
    func barracksRegiments(_ owner: String) -> Int {
        barracksRegimentsByOwner()[owner] ?? 0
    }

    /// Bütün ülkelerin kışla katkısı tek geçişte (hazine hesabı her gün bütün ülkeler için ister).
    func barracksRegimentsByOwner() -> [String: Int] {
        var levels: [String: Int] = [:]
        for (city, buildings) in state.cityBuildings ?? [:] {
            guard let level = buildings[.barracks], level > 0, let owner = cityOwner(city) else { continue }
            levels[owner, default: 0] += level
        }
        for (province, buildings) in state.buildings ?? [:] {
            guard let level = buildings[.barracks], level > 0, let owner = state.owners[province] else { continue }
            levels[owner, default: 0] += level
        }
        return levels.mapValues { $0 * EconomicBuilding.regimentsPerBarracks }
    }

    private static func regimentLimit(in land: [MilitaryTerritory], barracks: Int = 0) -> Int {
        guard !land.isEmpty else { return 0 }
        return min(72 + barracks, 3 + land.count * 2 + land.reduce(0) { $0 + $1.population } / 12_000_000 + barracks)
    }

    func regimentCount(_ owner: String) -> Int {
        state.armies.values.filter { $0.owner == owner }.reduce(0) { $0 + $1.regiments.count }
    }

    func recruitmentPrice(_ kind: RegimentKind, owner: String) -> Int {
        let excess = max(0, regimentCount(owner) + 1 - regimentLimit(owner))
        return Int((Double(kind.stats.gold) * (1 + Double(excess) * 0.65)
            * (1 + reformModifier(.recruitGold, for: owner))).rounded(.up))
    }

    func upkeep(_ owner: String) -> Double {
        Self.maintenance(state.armies.values.filter { $0.owner == owner }, land: held(by: owner), barracks: barracksRegiments(owner))
            * (1 + reformModifier(.upkeep, for: owner)) + fleetUpkeep(owner)
    }

    static func maintenance(_ armies: [MilitaryArmy], land: [MilitaryTerritory], barracks: Int = 0) -> Double {
        let regiments = armies.sorted { $0.id < $1.id }.flatMap(\.regiments)
        let excess = max(0, regiments.count - regimentLimit(in: land, barracks: barracks))
        return regiments.reduce(0) { $0 + $1.kind.stats.upkeep } * (1 + Double(excess) * 0.55)
    }

    func hostile(_ first: String, _ second: String) -> Bool {
        first != second && state.wars.contains(MilitaryWar(first, second))
    }

    func relation(between first: String, and second: String) -> RelationReadout? {
        guard first != second, state.treasuries[first] != nil, state.treasuries[second] != nil else { return nil }
        let pair = CountryPair(first, second)
        let record = relationRecord(pair)
        let war = hostile(first, second)
        return RelationReadout(score: war ? min(-80, record.score) : record.score, atWar: war, lastChange: record.lastChange,
                               request: record.request?.recipient == first ? record.request : nil)
    }

    func diplomaticQuote(_ gesture: DiplomaticGesture, toward other: String, as actor: String? = nil, campaign: CampaignRun? = nil) -> DiplomaticQuote? {
        let owner = actor ?? state.player
        guard let relation = relation(between: owner, and: other) else { return nil }
        let cost = gesture == .improve ? 20 + max(0, -relation.score) / 5 : 0
        let change = CountryRelation.bounded(relation.score + gesture.adjustment) - relation.score
        let due = state.relations?[CountryPair(owner, other)]?.nextActionDay ?? 0
        let issue: String?
        if let blocked = commandIssue(as: owner, spending: gesture == .improve, campaign: campaign) {
            issue = blocked
        } else if relation.atWar {
            issue = "Diplomatik girişim için önce barış yap."
        } else if state.relations?[CountryPair(owner, other)]?.request != nil {
            issue = "Önce bekleyen diplomatik talep sonuçlanmalı."
        } else if due > state.day {
            issue = "Bu ülkeyle yeni girişime \(due - state.day) gün kaldı."
        } else if change == 0 {
            issue = "İlişki puanı sınıra ulaştı."
        } else if cost > 0 && (state.treasuries[owner]?.gold ?? 0) < Double(cost) {
            issue = "Hazine yetersiz. \(cost) altın gerekli."
        } else {
            issue = nil
        }
        return DiplomaticQuote(cost: cost, adjustment: change, issue: issue)
    }

    mutating func perform(_ gesture: DiplomaticGesture, toward other: String, as actor: String? = nil, campaign: CampaignRun? = nil) -> String {
        let owner = actor ?? state.player
        guard let quote = diplomaticQuote(gesture, toward: other, as: owner, campaign: campaign),
              relation(between: owner, and: other) != nil else { return "Geçerli bir dış güç seç." }
        if let issue = quote.issue { return issue }
        if quote.cost > 0 { _ = adjustGold(for: owner, by: -Double(quote.cost), title: "Diplomatik girişim") }
        let pair = CountryPair(owner, other)
        var record = relationRecord(pair)
        record.nextActionDay = state.day + CountryRelation.actionInterval
        let breach = gesture == .protest && record.assurance.map { !$0.breached && $0.until >= state.day } == true
        if breach { record.assurance?.breached = true }
        setRelation(record, for: pair)
        recordRelationChange(pair, id: "gesture:\(state.day)", reason: breach ? .breached : gesture == .improve ? .goodwill : .protest,
                             delta: quote.adjustment)
        return "\(ownerName(other)) · \(quote.adjustment > 0 ? "+" : "")\(quote.adjustment) ilişki"
    }

    mutating func addGoodwill(_ adjustment: Int, toward other: String, eventID: String? = nil) {
        guard let relation = relation(between: state.player, and: other), !relation.atWar else { return }
        recordRelationChange(CountryPair(state.player, other), id: eventID ?? "campaign:\(state.day):\(adjustment)",
                             reason: .campaign, delta: adjustment)
    }

    func relationRecord(_ pair: CountryPair) -> CountryRelation {
        state.relations?[pair] ?? CountryRelation(score: CountryRelationBaselines.score(for: pair, in: theater.era), nextActionDay: 0)
    }

    mutating func setRelation(_ relation: CountryRelation, for pair: CountryPair) {
        if state.relations == nil { state.relations = [:] }
        state.relations?[pair] = relation
    }

    mutating func switchPlayer(to owner: String) {
        if state.treasuries[owner] != nil, state.finance?.owner == nil || state.finance?.owner == owner {
            if state.player != owner {
                state.treasuryDay = nil
                state.treasuryPending = nil
                let former = state.player
                state.stateAI?.removeValue(forKey: former)
                for pair in state.relations?.keys.sorted(by: { ($0.first, $0.second) < ($1.first, $1.second) }) ?? []
                where pair.first == former || pair.second == former || pair.first == owner || pair.second == owner {
                    if state.wars.contains(pair) { state.relations?[pair]?.warPlan = nil }
                    state.relations?[pair]?.request = nil
                }
            }
            if state.chronicle?.owner != owner { state.chronicle = nil }
            state.player = owner
            state.stateAI?.removeValue(forKey: owner)
        }
    }

    mutating func adjustPlayerGold(by change: Double, title: String? = "Senaryo ödemesi") -> Bool {
        adjustGold(for: state.player, by: change, title: title)
    }

    mutating func adjustGold(for owner: String, by change: Double, title: String?) -> Bool {
        guard let gold = state.treasuries[owner]?.gold else { return false }
        let closing = min(1_000_000, max(-1_000_000, gold + change))
        state.treasuries[owner]?.gold = closing
        if let title { recordTreasuryMovement(for: owner, from: gold, to: closing, title: title) }
        return true
    }

    private mutating func recordTreasuryMovement(for owner: String, from opening: Double, to closing: Double, title: String) {
        guard owner == state.player, closing != opening else { return }
        if state.treasuryPending == nil {
            state.treasuryPending = .init(owner: state.player, opening: opening)
        }
        state.treasuryPending?.add(closing - opening, title: title)
    }

    mutating func closeTreasuryAfterEvents() {
        guard var report = state.treasuryDay, report.day == state.day,
              let pending = state.treasuryPending, pending.owner == report.owner,
              let closing = state.treasuries[report.owner]?.gold else { return }
        report.movements += pending.movements
        report.closing = closing
        state.treasuryDay = report
        state.treasuryPending = nil
    }
    private mutating func restoreTrainingReceipts() {
        guard var queue = state.regimentTraining else { return }
        var next = max(state.nextTrainingID ?? 1, (queue.compactMap(\.id).max() ?? 0) + 1)
        for index in queue.indices {
            let order = queue[index]
            if order.id == nil {
                queue[index].id = next
                next += 1
            }
            queue[index].province = theater.province(forCity: order.cityID)
            // The old queue did not record the original price or capacity surcharge.
            queue[index].paidGold = order.paidGold ?? 0
            queue[index].reservedManpower = order.reservedManpower ?? order.kind.stats.manpower
            if order.totalDays == nil, let province = queue[index].province,
               let city = HistoricalCityAtlas.citiesByID[order.cityID],
               let terrain = city.terrain ?? theater.territories[province]?.terrain {
                let days = CityRecruitmentBalance.trainingDays[order.kind] ?? 0
                queue[index].totalDays = max(order.remainingDays,
                    days + CityRecruitmentBalance.adjustments(for: order.kind.stats.role, terrain: terrain).days)
            }
        }
        state.nextTrainingID = next
        state.regimentTraining = queue
        closeLostTrainingOrders()
    }

    func recruitmentCities(in province: Int?) -> [HistoricalCityAtlas.City] {
        let provinces = province.map { [$0] } ?? theater.territories.keys.sorted()
        return provinces.flatMap { theater.cities(in: $0) }
            .filter { cityOwner($0.id) == state.player }
            .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    func recruitmentCity(in province: Int) -> String? {
        guard let preferred = theater.defaultCity(in: province) else { return nil }
        let occupied = Set((state.regimentTraining ?? []).map(\.cityID))
        if !occupied.contains(preferred) { return preferred }
        return theater.cities(in: province).first { !occupied.contains($0.id) }?.id ?? preferred
    }

    func trainingPauseReason(in province: Int, owner: String, city: String? = nil) -> String? {
        if let city, let pause = cityWorkPaused(city) { return pause }
        if let reason = constructionPauseReason(in: province) { return reason }
        if state.armies.values.contains(where: { army in
            army.province == province && hostile(owner, army.owner)
                && (city == nil || army.stationCity == nil || army.stationCity == city)
        }) {
            return "Düşman birliği var"
        }
        return nil
    }

    func recruitmentCapacityUsed(_ owner: String) -> Int {
        regimentCount(owner) + (state.regimentTraining?.filter { $0.owner == owner }.count ?? 0)
    }

    func recruitmentQuote(_ kind: RegimentKind, cityID: String, as actor: String? = nil,
                          campaign: CampaignRun? = nil) -> RecruitmentQuote {
        recruitmentQuote(kind, in: theater.province(forCity: cityID) ?? -1, cityID: cityID, as: actor, campaign: campaign)
    }

    func recruitmentQuote(_ kind: RegimentKind, in province: Int, cityID: String? = nil,
                          as actor: String? = nil, campaign: CampaignRun? = nil) -> RecruitmentQuote {
        let owner = actor ?? state.player
        let requested = cityID ?? recruitmentCity(in: province)
        let validCity = requested.flatMap { theater.province(forCity: $0) == province ? HistoricalCityAtlas.citiesByID[$0] : nil }
        let terrain = validCity.flatMap { $0.terrain ?? theater.territories[province]?.terrain }
        let training = CityRecruitmentBalance.trainingDays[kind]
        let modifiers = terrain.map { CityRecruitmentBalance.adjustments(for: kind.stats.role, terrain: $0) } ?? (goldPercent: 0, days: 0)
        let days = validCity == nil ? 0 : training.map { $0 + modifiers.days } ?? 0
        let count = validCity == nil ? regimentCount(owner) : recruitmentCapacityUsed(owner)
        let capacity = max(0, count + 1 - regimentLimit(owner)) * 65
        let workshop = validCity.map { cityBuildingLevels($0.id)[.production, default: 0] } ?? 0
        let reformPercent = Int((reformModifier(.recruitGold, for: owner) * 100).rounded())
            - workshop * EconomicBuilding.workshopRecruitDiscount
        let cityPrice = (kind.stats.gold * (100 + modifiers.goldPercent) * (100 + capacity) + 9_999) / 10_000
        let price = validCity == nil ? recruitmentPrice(kind, owner: owner)
            : reformPercent == 0 ? cityPrice : max(1, (cityPrice * (100 + reformPercent) + 99) / 100)
        let issue: String?
        if requested != nil && validCity == nil {
            issue = "Geçerli bir 1877 şehri seç."
        } else if let blocked = commandIssue(as: owner, spending: true, campaign: campaign) {
            issue = blocked
        } else if inRevolt(province) {
            issue = "Vilayette isyan var. Asayiş sağlanmadan asker toplanamaz."
        } else if kind.era != theater.era || (validCity.flatMap { cityOwner($0.id) } ?? state.owners[province]) != owner
                    || (days == 0 && state.armies.values.contains { $0.province == province && hostile(owner, $0.owner) }) {
            issue = "Birlik yalnızca güvenli dost bölgede kurulabilir."
        } else if days > 0, let reason = requested.flatMap({ cityWorkPaused($0) }) ?? trainingPauseReason(in: province, owner: owner, city: requested) {
            issue = "\(reason). Eğitim başlatılamaz."
        } else if let requested, state.regimentTraining?.contains(where: { $0.cityID == requested }) == true {
            issue = "Bu şehirde bir alay zaten eğitimde veya konuşlanmayı bekliyor."
        } else if days > 0 && ((state.regimentTraining?.count ?? 0) >= 4096 || (state.nextTrainingID ?? 1) > 1_000_000_000) {
            issue = "Eğitim kuyruğu doldu."
        } else if days == 0 && (state.armies.count >= 4096 || state.nextArmy >= 9_999_999) {
            issue = "Yeni ordu kapasitesi doldu."
        } else if let treasury = state.treasuries[owner],
                  treasury.gold < Double(price) || treasury.manpower < kind.stats.manpower {
            let missingGold = max(0, Double(price) - treasury.gold)
            let missingManpower = max(0, kind.stats.manpower - treasury.manpower)
            let shortages = [
                missingGold > 0 ? "\(CampaignOpening.amount(missingGold)) altın eksik." : nil,
                missingManpower > 0 ? "\(missingManpower) insan gücü eksik." : nil
            ]
            issue = shortages.compactMap { $0 }.joined(separator: " ")
        } else {
            issue = nil
        }
        return RecruitmentQuote(cityID: requested, province: province, owner: validCity.flatMap { cityOwner($0.id) } ?? state.owners[province], kind: kind, baseGold: kind.stats.gold,
            terrain: terrain, usesCityTerrain: validCity?.terrain != nil, terrainPercent: modifiers.goldPercent,
            capacityPercent: capacity, gold: price, manpower: kind.stats.manpower, trainingDays: days, issue: issue, orderToken: validCity == nil ? nil : state.nextTrainingID ?? 1)
    }

    func recruitmentIssue(_ kind: RegimentKind, in province: Int, as actor: String? = nil, campaign: CampaignRun? = nil) -> String? {
        recruitmentQuote(kind, in: province, as: actor, campaign: campaign).issue
    }

    mutating func recruit(_ kind: RegimentKind, province: Int, cityID: String? = nil, quotedGold: Int? = nil, orderToken: Int? = nil,
                          as actor: String? = nil, campaign: CampaignRun? = nil) -> String {
        let owner = actor ?? state.player
        let quote = recruitmentQuote(kind, in: province, cityID: cityID, as: owner, campaign: campaign)
        if let quotedGold, quotedGold != quote.gold { return "Bedel değişti: \(quote.gold) altın. Güncel teklifi onayla." }
        if let issue = quote.issue { return issue }
        if let orderToken, orderToken != quote.orderToken { return "Eğitim listesi değişti. Güncel teklifi onayla." }
        _ = adjustGold(for: owner, by: -Double(quote.gold), title: "Alay kuruluşu")
        state.treasuries[owner]?.manpower -= quote.manpower
        if let city = quote.cityID {
            if state.regimentTraining == nil { state.regimentTraining = [] }
            let id = state.nextTrainingID ?? 1
            state.nextTrainingID = id + 1
            state.regimentTraining?.append(.init(cityID: city, owner: owner, kind: kind,
                remainingDays: quote.trainingDays, id: id, province: province, paidGold: quote.gold,
                reservedManpower: quote.manpower, totalDays: quote.trainingDays))
            return "Eğitim başladı · \(quote.trainingDays) gün · −\(quote.gold) altın, −\(quote.manpower) insan gücü."
        }
        deployRegiment(kind, in: province, owner: owner)
        return "Alay kuruldu · −\(quote.gold) altın, −\(quote.manpower) insan gücü."
    }

    @discardableResult
    private mutating func deployRegiment(_ kind: RegimentKind, in province: Int, owner: String) -> Int? {
        let regiment = Regiment(kind)
        if let existing = state.armies.keys.sorted().first(where: { id in
            guard let army = state.armies[id] else { return false }
            return army.owner == owner && army.province == province && army.movement == nil && !hasScout(id) && army.regiments.count < 128
        }) {
            state.armies[existing]?.regiments.append(regiment)
            return existing
        }
        guard state.armies.count < 4096, state.nextArmy < 9_999_999 else { return nil }
        let id = state.nextArmy
        state.nextArmy += 1
        state.armies[id] = MilitaryArmy(id: id, owner: owner, province: province, regiments: [regiment],
                                      supplyStock: theater.era == .historical ? 0 : nil)
        return id
    }

    private mutating func commissionArmy(_ order: RegimentTraining, in province: Int) -> MilitaryArmy? {
        guard state.armies.count < 4096, state.nextArmy < 9_999_999,
              let city = HistoricalCityAtlas.citiesByID[order.cityID] else { return nil }
        let id = state.nextArmy
        let key = "\(city.id)|\(order.kind.rawValue)"
        let ordinal = (state.cityCommissionCounts?[key] ?? 0) + 1
        let assigned = Set(state.armies.values.filter { $0.owner == order.owner }.compactMap(\.general))
        let historicalOfficers = ["ottoman", "russia", "germany"].contains(order.owner)
            ? MilitaryGeneral.roster(for: order.owner, era: theater.era) : []
        let available = historicalOfficers.first { !assigned.contains($0.id) }
        let generated = available == nil ? MilitaryGeneral.localCommander(owner: order.owner, city: city.name, armyID: id) : nil
        var regiment = Regiment(order.kind)
        regiment.foundingCityID = city.id
        let kindTitle = order.kind.rawValue.replacingOccurrences(of: " Piyadesi", with: "")
        let cityTitle = "\(ordinal). \(city.name) \(kindTitle)"
        let name = kindTitle.hasSuffix("Alayı") ? cityTitle : "\(cityTitle) Alayı"
        let army = MilitaryArmy(id: id, owner: order.owner, province: province, regiments: [regiment],
            general: (available ?? generated)?.id, supplyStock: 0,
            commission: CityCommission(cityID: city.id, ordinal: ordinal, name: name, generatedGeneral: generated))
        state.nextArmy += 1
        if state.cityCommissionCounts == nil { state.cityCommissionCounts = [:] }
        state.cityCommissionCounts?[key] = ordinal
        state.armies[id] = army
        return army
    }

    func armyMapOrigin(_ army: MilitaryArmy) -> CGPoint? {
        if let city = army.stationCity, theater.province(forCity: city) == army.province {
            return HistoricalCityAtlas.citiesByID[city]?.selectionPoint
        }
        if let commission = army.commission, commission.atFoundingCity,
           theater.province(forCity: commission.cityID) == army.province {
            return HistoricalCityAtlas.citiesByID[commission.cityID]?.selectionPoint
        }
        return theater.territories[army.province]?.center
    }

    func trainingRefund(for id: Int, as owner: String) -> TrainingRefund? {
        guard let order = state.regimentTraining?.first(where: { $0.id == id && $0.owner == owner }) else { return nil }
        return trainingRefund(for: order)
    }

    private func trainingRefund(for order: RegimentTraining) -> TrainingRefund {
        let proportionalGold = (order.paidGold ?? 0) * order.remainingDays / max(1, order.totalDays ?? 1)
        let funds = state.treasuries[order.owner]
        let gold = min(Double(proportionalGold), max(0, 1_000_000 - (funds?.gold ?? 0)))
        let room = max(0, manpowerCapacity(order.owner) - (funds?.manpower ?? 0))
        return TrainingRefund(gold: gold, manpower: min(room, order.reservedManpower ?? 0))
    }

    private mutating func refundTraining(_ order: RegimentTraining) {
        let refund = trainingRefund(for: order)
        _ = adjustGold(for: order.owner, by: refund.gold, title: "Alay eğitimi iadesi")
        state.treasuries[order.owner]?.manpower += refund.manpower
    }

    mutating func cancelTraining(_ id: Int, as owner: String, expected: TrainingRefund) -> Bool {
        guard let index = state.regimentTraining?.firstIndex(where: { $0.id == id && $0.owner == owner }),
              let order = state.regimentTraining?[index], trainingRefund(for: order) == expected else { return false }
        state.regimentTraining?.remove(at: index)
        if state.regimentTraining?.isEmpty == true { state.regimentTraining = nil }
        refundTraining(order)
        return true
    }

    private mutating func closeLostTrainingOrders() {
        guard let queue = state.regimentTraining else { return }
        let lost = queue.filter { order in cityOwner(order.cityID) != order.owner }
        guard !lost.isEmpty else { return }
        let ids = Set(lost.map(\.id))
        state.regimentTraining?.removeAll { ids.contains($0.id) }
        if state.regimentTraining?.isEmpty == true { state.regimentTraining = nil }
        for order in lost { refundTraining(order) }
    }

    private mutating func advanceRegimentTraining() {
        closeLostTrainingOrders()
        guard let queue = state.regimentTraining else { return }
        var pending: [RegimentTraining] = []
        for var order in queue {
            guard let province = order.province else { continue }
            if cityWorkPaused(order.cityID) == nil && trainingPauseReason(in: province, owner: order.owner, city: order.cityID) == nil {
                order.remainingDays = max(0, order.remainingDays - 1)
                if order.remainingDays == 0,
                   let army = commissionArmy(order, in: province) {
                    if order.owner == state.player, let city = HistoricalCityAtlas.citiesByID[order.cityID] {
                        trainingNotices.append(.init(day: state.day, title: "Alay eğitimi tamamlandı",
                            body: "\(army.displayName) · \(order.kind.rawValue) · #\(army.id) numaralı ordu kuruldu.",
                            provinceKey: city.province, armyID: army.id, recipient: order.owner))
                    }
                    continue
                }
            }
            pending.append(order)
        }
        state.regimentTraining = pending.isEmpty ? nil : pending
    }

    struct ReinforcementPlan {
        let army: MilitaryArmy
        let remaining: MilitaryTreasury
        let gold: Double
        let soldiers: Int
    }

    func reinforcementPlan(_ id: Int, as owner: String) -> ReinforcementPlan? {
        guard var army = state.armies[id], army.owner == owner, army.movement == nil, !hasScout(id),
              state.owners[army.province] == owner, activeBattle(in: army.province) == nil,
              var funds = state.treasuries[owner] else { return nil }
        let coverage = supply(for: owner)[id]?.coverage ?? 1
        let openingGold = funds.gold
        var restored = 0
        let prices = Dictionary(uniqueKeysWithValues: Set(army.regiments.map(\.kind)).map {
            ($0, Double(recruitmentPrice($0, owner: owner)) / Double($0.stats.manpower))
        })
        for index in army.regiments.indices {
            let regiment = army.regiments[index]
            guard let rate = prices[regiment.kind] else { continue }
            let affordable = Int(max(0, funds.gold) / rate)
            let count = min(Int(Double(regiment.kind.stats.manpower - regiment.strength) * coverage), funds.manpower, affordable)
            guard count > 0 else { continue }
            funds.gold -= Double(count) * rate
            funds.manpower -= count
            army.regiments[index].strength += count
            restored += count
        }
        return ReinforcementPlan(army: army, remaining: funds, gold: openingGold - funds.gold, soldiers: restored)
    }

    mutating func reinforce(_ id: Int, as actor: String? = nil, campaign: CampaignRun? = nil) -> String {
        let owner = actor ?? state.player
        if let issue = commandIssue(as: owner, spending: true, campaign: campaign) { return issue }
        guard let plan = reinforcementPlan(id, as: owner), let opening = state.treasuries[owner]?.gold else {
            return "Takviye için güvenli dost bölge gerekli."
        }
        state.treasuries[owner] = plan.remaining
        recordTreasuryMovement(for: owner, from: opening, to: plan.remaining.gold, title: "Alay takviyesi")
        state.armies[id] = plan.army
        return plan.soldiers == 0 ? "Takviye gerekmiyor veya kaynak yetersiz." : "\(plan.soldiers) asker takviye edildi."
    }

    mutating func appoint(_ general: String?, to id: Int) -> String {
        guard let army = state.armies[id], army.owner == state.player,
              activeBattle(in: army.province) == nil else { return "Komutan şu anda değiştirilemez." }
        if let general {
            guard availableGenerals(for: army).contains(where: { $0.id == general }),
                  !state.armies.values.contains(where: { $0.id != id && $0.owner == army.owner && $0.general == general })
            else { return "Komutan başka bir orduya atanmış." }
        }
        state.armies[id]?.general = general
        return general == nil ? "Komutan görevden alındı." : "Komutan atandı."
    }

    mutating func setWar(with other: String, declared: Bool, acceptedTerms: PeaceTerms? = nil,
                         as actor: String? = nil, campaign: CampaignRun? = nil, plan: StateWarPlan? = nil, goal: LimitedWarGoal? = nil) -> String {
        let owner = actor ?? state.player
        if let issue = commandIssue(as: owner, declaringAgainst: declared ? other : nil, campaign: campaign, settlingPeace: !declared) { return issue }
        guard other != owner, state.treasuries[other] != nil else { return "Geçerli bir dış güç seç." }
        let war = MilitaryWar(owner, other)
        if declared {
            if let goal, !limitedGoals(as: owner, against: other).contains(goal) {
                return "Sınır hedefi artık geçerli değil."
            }
            let before = relationRecord(war).score
            if state.wars.insert(war).inserted {
                cancelRequest(war)
                var record = relationRecord(war)
                if let previous = record.warPlan, previous.endedDay != nil {
                    record.pastWarPlans = Array(((record.pastWarPlans ?? []) + [previous]).suffix(4))
                }
                record.limitedGoals = nil
                record.supplyHoldDays = nil
                record.warPlan = plan ?? defensiveWarPlan(attacker: owner, defender: other)
                if let goal, plan == nil {
                    record.warPlan = StateWarPlan(attacker: owner, province: goal.province,
                                                  objective: goal.kind == .capture ? .frontierDispute : .defend, openedDay: state.day)
                }

                setRelation(record, for: war)
                if let goal { _ = chooseLimitedGoal(goal, as: owner, against: other) }
                recordRelationChange(war, id: "war:\(state.day)", reason: .war, delta: min(-80, before) - before, publicBefore: before)
            }
            return "\(ownerName(other)) ile savaş başladı."
        }
        guard state.wars.contains(war) else { return "\(ownerName(other)) ile barış yürürlükte." }
        if let acceptedTerms {
            guard peaceTerms(with: other, as: owner) == acceptedTerms else {
                return "Barış koşulları değişti. Şartları yeniden incele."
            }
            state.finance?.settlements[war] = .init(terms: acceptedTerms, nextDueDay: acceptedTerms.firstDueDay,
                                                    remaining: acceptedTerms.installments)
        }
        state.finance?.conflicts.removeValue(forKey: war)
        let previous = relation(between: owner, and: other)
        if state.wars.remove(war) != nil, let previous {
            cancelRequest(war)
            var record = relationRecord(war)
            record.warPlan?.endedDay = state.day
            record.supplyHoldDays = nil
            if record.warPlan?.assessment == .pursuing { record.warPlan?.assessment = .settled }
            setRelation(record, for: war)
            recordRelationChange(war, id: "peace:\(state.day)", reason: .peace,
                                 delta: min(-25, previous.score + 35) - relationRecord(war).score, publicBefore: previous.score)
        }
        state.battles = state.battles.filter { MilitaryWar($0.value.attacker, $0.value.defender) != war }
        state.cityBattles = state.cityBattles?.filter { MilitaryWar($0.value.attacker, $0.value.defender) != war }
        let liftedCities = (state.citySieges ?? [:]).compactMap { city, siege in
            cityOwner(city).map { MilitaryWar(siege.attacker, $0) == war } == true ? city : nil
        }
        for city in liftedCities { state.citySieges?.removeValue(forKey: city) }
        state.sieges = state.sieges.filter { province, siege in
            state.owners[province].map { hostile(siege.attacker, $0) } ?? false
        }
        for id in state.armies.keys.sorted() {
            if var army = state.armies[id], army.owner == owner || army.owner == other {
                let formerEnemy = army.owner == owner ? other : owner
                if army.movement?.stops.contains(where: { state.owners[$0] == formerEnemy }) == true { army.movement = nil }
                if army.routeAfterOccupation?.contains(where: { state.owners[$0] == formerEnemy }) == true { army.routeAfterOccupation = nil }
                state.armies[id] = army
            }
            guard var army = state.armies[id],
                  let holder = army.stationCity.flatMap({ cityOwner($0) }) ?? state.owners[army.province],
                  holder != army.owner, MilitaryWar(holder, army.owner) == war else { continue }
            let land = held(by: army.owner)
            let home = land.first(where: { (theater.links[army.province] ?? []).contains($0.id) })
                ?? land.first(where: \.isCapital) ?? land.first
            if let home {
                army.stationCity = nil
                army.cityMarch = nil
                army.province = home.id
                army.commission?.atFoundingCity = false
            }
            army.movement = nil
            army.routeAfterOccupation = nil
            state.armies[id] = army
        }
        return "\(ownerName(other)) ile barış yapıldı."
    }

    func availableGenerals(for army: MilitaryArmy) -> [MilitaryGeneral] {
        MilitaryGeneral.roster(for: army.owner, era: theater.era) + [army.commission?.generatedGeneral].compactMap { $0 }
    }

    func general(for army: MilitaryArmy) -> MilitaryGeneral? {
        if let generated = army.commission?.generatedGeneral, generated.id == army.general { return generated }
        return MilitaryGeneral.roster(for: army.owner, era: theater.era).first { $0.id == army.general }
    }

    /// Ordunun girebileceği vilayet: kendi toprağı, savaştaki düşmanınki, tabi devletinin veya metbuunun toprağı.
    func mayEnter(_ province: Int, owner: String) -> Bool {
        guard let target = state.owners[province] else { return false }
        return target == owner || hostile(owner, target)
            || state.vassals?[target] == owner || state.vassals?[owner] == target
    }

    func route(from start: Int, to target: Int, owner: String, prospectiveEnemy: String? = nil) -> [Int]? {
        var queue = [start]
        var previous = [start: start]
        var index = 0
        while index < queue.count {
            let step = queue[index]
            index += 1
            if step == target {
                var path = [target]
                while let last = path.last, last != start, let prior = previous[last] { path.append(prior) }
                return Array(path.reversed().dropFirst())
            }
            for next in (theater.links[step] ?? []).sorted() where previous[next] == nil
                && (mayEnter(next, owner: owner) || prospectiveEnemy.map { state.owners[next] == $0 } == true) {
                previous[next] = step
                queue.append(next)
            }
        }
        return nil
    }

    func nextMovement(_ army: MilitaryArmy, route: [Int]) -> ArmyMovement? {
        guard let destination = route.first, let from = theater.territories[army.province],
              let to = theater.territories[destination] else { return nil }
        let distance = hypot(from.center.x - to.center.x, from.center.y - to.center.y) / 4
        let speed = (army.regiments.map { $0.kind.stats.speed }.min() ?? 1) * (1 + (general(for: army)?.speed ?? 0))
        let days = min(30, max(2, Int((2 + distance * 0.38 / speed).rounded(.up))))
        return ArmyMovement(destination: destination, days: days, remaining: days, route: Array(route.dropFirst()))
    }

    func militaryTravelDays(_ army: MilitaryArmy, to target: Int, prospectiveEnemy: String? = nil) -> Int? {
        guard let stops = route(from: army.province, to: target, owner: army.owner, prospectiveEnemy: prospectiveEnemy) else { return nil }
        var origin = army
        var days = 0
        for stop in stops {
            guard let leg = nextMovement(origin, route: [stop]) else { return nil }
            days += leg.days
            origin.province = stop
        }
        return days
    }

    enum OrderResult: Equatable {
        case accepted(firstLegDays: Int)
        case rejected(String)

        var message: String {
            switch self {
            case .accepted(let days): "Yürüyüş emri verildi · ilk durak \(days) gün."
            case .rejected(let reason): reason
            }
        }
    }

    func marchReadinessIssue(_ army: MilitaryArmy, to destination: Int, campaign: CampaignRun? = nil) -> String? {
        if let issue = commandIssue(as: army.owner, campaign: campaign) { return issue }
        if hasScout(army.id) { return "Ordu keşifle meşgul." }
        if activeBattle(in: army.province) != nil { return "Muharebe sürerken emir verilemez." }
        if destination == army.province { return "Ordu zaten bu bölgede." }
        return nil
    }

    mutating func order(_ id: Int, to destination: Int, dayProgress: Double = 0,
                        as actor: String? = nil, campaign: CampaignRun? = nil) -> OrderResult {
        let owner = actor ?? state.player
        guard let army = state.armies[id], army.owner == owner else { return .rejected("Önce kendi ordunu seç.") }
        if let issue = marchReadinessIssue(army, to: destination, campaign: campaign) { return .rejected(issue) }
        guard let route = route(from: army.province, to: destination, owner: army.owner),
              var movement = nextMovement(army, route: route) else {
            return .rejected("Geçerli rota yok. Dost veya savaş hâlindeki bölgeyi seç.")
        }
        movement.departurePhase = min(1, max(0, dayProgress))
        state.armies[id]?.movement = movement
        state.armies[id]?.cityMarch = nil
        state.armies[id]?.needsCityTarget = nil
        state.armies[id]?.routeAfterOccupation = nil
        return .accepted(firstLegDays: movement.days)
    }

    func activeBattle(in province: Int) -> MilitaryBattle? {
        guard let battle = state.battles[province], battle.winner == nil else { return nil }
        return battle
    }

    mutating func advanceDay(campaign: CampaignRun? = nil, aiPolicy: StateAI.Policy? = nil, diplomacy: Bool = false, warAI: Bool = false, distributedAI: Bool = false,
                             ambitions: Bool = false, trace: StateAI.TraceSink? = nil, measureAI: ((StateAI.Timing) -> Void)? = nil) {
        guard state.day < 1_000_000 else { return }
        // Revenue is posted at the start of the day, before battles, occupation and construction.
        let ledger = treasuryProjection()
        state.day += 1
        trainingNotices.removeAll(keepingCapacity: true)
        if theater.era == .historical { state.scoutNotices = [] }
        let player = state.player
        if let openingCash = state.treasuries[player]?.gold, let closing = ledger.cash[player],
           let account = ledger.accounts[player] {
            let pending = state.treasuryPending
            state.treasuryDay = .init(day: state.day, owner: player, opening: pending?.opening ?? openingCash,
                                      movements: (pending?.movements ?? []) + account.cashMovements(), closing: closing)
            state.treasuryPending = nil
        }
        state.finance = ledger.finance
        let landByOwner = Dictionary(grouping: theater.territories.values, by: { state.owners[$0.id] ?? $0.owner })
        for owner in state.treasuries.keys.sorted() {
            guard var funds = state.treasuries[owner] else { continue }
            let land = landByOwner[owner] ?? []
            let pool = Self.capacity(of: land)
            funds.gold = ledger.cash[owner] ?? funds.gold
            funds.manpower = min(pool, funds.manpower + (pool == 0 ? 0 : max(12, pool / 125)))
            state.treasuries[owner] = funds
        }
        settleTreatyObligations(income: ledger.accounts.mapValues(\.centerShare))
        // All AI movement reviews see the same opening positions and stocks.
        let opening = self
        var arrivals: [Int: String] = [:]
        for id in state.armies.keys.sorted() {
            guard var army = state.armies[id] else { continue }
            if army.cityMarch != nil {
                advanceCityMarch(&army)
            } else if var movement = army.movement {
                if warAI, theater.era == .historical, army.owner != state.player,
                   state.owners[army.province] == army.owner,
                   opening.supply(for: army.owner, moving: id, to: movement.destination)[id]?.supportsAdvance == false {
                    army.movement = nil
                    trace?(.init(owner: army.owner, kind: .supplyHold, detail: "Yürüyüş ikmal için durdu · Ordu #\(id)", province: movement.destination))
                } else if !mayEnter(movement.destination, owner: army.owner) {
                    army.movement = nil
                } else {
                    movement.remaining -= 1
                    if movement.remaining <= 0 {
                        army.stationCity = nil
                        army.province = movement.destination
                        army.commission?.atFoundingCity = false
                        arrivals[army.province] = army.owner
                        if state.owners[army.province] == army.owner {
                            army.movement = nextMovement(army, route: movement.route)
                        } else {
                            army.movement = nil
                            army.routeAfterOccupation = movement.route
                        }
                    } else {
                        army.movement = movement
                    }
                }
            } else if activeBattle(in: army.province) == nil, state.owners[army.province] == army.owner {
                for i in army.regiments.indices {
                    army.regiments[i].morale = min(army.regiments[i].kind.stats.morale, army.regiments[i].morale + 6)
                }
            }
            state.armies[id] = army
        }
        resolveBattles(arrivals: arrivals)
        var coverage: [Int: Double] = [:]
        if theater.era == .historical {
            for owner in Set(state.armies.values.map(\.owner)) {
                for (id, report) in supply(for: owner) {
                    coverage[id] = report.coverage
                    state.armies[id]?.lastSupplyReceived = report.received
                    state.armies[id]?.supplyStock = max(0, min(5 * report.demand, report.stock + report.dailyChange))
                }
            }
        }
        if theater.era == .historical {
            advanceFleets()
            resolveNavalBattles()
        }
        resolveSieges(coverage: coverage)
        resolveCitySieges(coverage: coverage)
        advanceCityForts()
        if theater.era == .historical {
            advanceHarbors()
            advanceShipyards()
        }
        settleRegionalCommitments(opening: opening)
        advanceLimitedGoals()
        refreshIntelligence(completeScouts: true)
        advanceConstruction()
        advanceReforms()
        advanceStability()
        advanceRegimentTraining()
        let timingEconomy = measureAI == nil ? 0 : DispatchTime.now().uptimeNanoseconds
        evaluateStates(campaign: campaign, policy: aiPolicy, distributed: distributedAI, trace: trace)
        // Kampanyalar kendi senaryolarını yürütür; ihtiras katmanı serbest oyunda çalışır.
        if ambitions && campaign == nil {
            advanceChronicle()
            advanceAmbitions(trace: trace)
        }
        let timingDiplomacy = measureAI == nil ? 0 : DispatchTime.now().uptimeNanoseconds
        advanceDiplomacy(campaign: campaign, proposes: diplomacy, distributed: distributedAI,
                         rivalries: ambitions && campaign == nil && theater.era == .historical)
        let timingWar = measureAI == nil ? 0 : DispatchTime.now().uptimeNanoseconds
        if warAI { advanceWarPlans(campaign: campaign, distributed: distributedAI, trace: trace) }
        if let measureAI {
            measureAI(.init(economy: timingDiplomacy - timingEconomy, diplomacy: timingWar - timingDiplomacy,
                            war: DispatchTime.now().uptimeNanoseconds - timingWar))
        }
    }
}

extension MilitaryEngine {
    private struct Formation {
        let line: [Fighter]
        let support: [Fighter]
    }

    private struct Fighter {
        let armyID: Int
        let slot: Int
        let regiment: Regiment
        let general: MilitaryGeneral?
    }

    private func formation(_ armies: [MilitaryArmy], width: Int) -> Formation {
        let fighters = armies.sorted { $0.id < $1.id }.flatMap { army in
            army.regiments.enumerated().compactMap { slot, regiment in
                regiment.strength > 0 && regiment.morale > 0
                    ? Fighter(armyID: army.id, slot: slot, regiment: regiment, general: general(for: army))
                    : nil
            }
        }
        let front = fighters.filter { $0.regiment.kind.stats.role == .front }
        let flank = fighters.filter { $0.regiment.kind.stats.role == .flank }
        let wings = Array(flank.prefix(min(2, width / 3)))
        let center = Array((front + flank.dropFirst(wings.count)).prefix(width - wings.count))
        let split = min(1, wings.count)
        return Formation(line: Array(wings.prefix(split)) + center + Array(wings.dropFirst(split)),
                         support: Array(fighters.filter { $0.regiment.kind.stats.role == .support }.prefix(width)))
    }

    func deployment(for owner: String, in province: Int) -> (front: Int, flank: Int, support: Int) {
        let armies = state.armies.values.filter { $0.owner == owner && $0.province == province }
        let positions = formation(armies, width: theater.territories[province]?.terrain.width ?? 0)
        let flank = positions.line.filter { $0.regiment.kind.stats.role == .flank }.count
        return (positions.line.count - flank, flank, positions.support.count)
    }

    private struct Hit {
        let target: Fighter
        let losses: Int
        let morale: Double
    }

    private func hits(from source: Formation, to target: Formation, terrain: Double) -> [Hit] {
        let enemies = target.line.isEmpty ? target.support : target.line
        guard !enemies.isEmpty else { return [] }
        let onFront = source.line.enumerated().map { ($0.offset, $0.element, 1) }
        let behindFront = source.support.enumerated().map { ($0.offset, $0.element, 2) }
        return (onFront + behindFront).compactMap { (position, fighter, depth) -> Hit? in
            let stats = fighter.regiment.kind.stats
            let opposingSlot = position + (enemies.count - source.line.count) / 2
            let candidates = enemies.indices.filter { abs($0 - opposingSlot) + depth <= stats.range }
            guard let destination = candidates.min(by: { abs($0 - opposingSlot) < abs($1 - opposingSlot) }) else { return nil }
            let opponent = enemies[destination]
            let defending = state.armies[opponent.armyID].map { reformModifier(.defense, for: $0.owner) } ?? 0
            let attacking = state.armies[fighter.armyID].map { reformModifier(.attack, for: $0.owner) } ?? 0
            let defense = opponent.regiment.kind.stats.defense * terrain * (1 + (opponent.general?.defense ?? 0)) * (1 + defending)
            let flank = stats.role == .flank && (destination == 0 || destination == enemies.count - 1) ? 1.25 : 1
            let strength = Double(fighter.regiment.strength) / Double(stats.manpower)
            let morale = 0.35 + 0.65 * fighter.regiment.morale / stats.morale
            let impact = 33 * stats.attack * strength * morale * flank * (1 + (fighter.general?.attack ?? 0)) * (1 + attacking)
                / (5 + defense)
            return Hit(target: opponent, losses: max(1, Int(impact.rounded())),
                       morale: 3 + impact * 0.20 + (depth == 2 ? 2 : 0))
        }
    }

    private mutating func apply(_ hits: [Hit]) -> Int {
        var lost = 0
        for hit in hits {
            guard var unit = state.armies[hit.target.armyID]?.regiments[hit.target.slot] else { continue }
            let losses = min(unit.strength, hit.losses)
            lost += losses
            unit.strength -= losses
            unit.morale = max(0, unit.morale - hit.morale)
            state.armies[hit.target.armyID]?.regiments[hit.target.slot] = unit
        }
        return lost
    }

    private func canFight(_ armies: [MilitaryArmy]) -> Bool {
        armies.contains { army in
            army.regiments.contains { $0.strength > 0 && $0.morale >= 10 && $0.kind.stats.role != .support }
        }
    }

    private mutating func retreat(_ ids: [Int], from province: Int) {
        for id in ids {
            guard var army = state.armies[id] else { continue }
            let haven = (theater.links[province] ?? []).sorted().first { target in
                state.owners[target] == army.owner && !state.armies.values.contains {
                    $0.province == target && hostile(army.owner, $0.owner)
                }
            }
            army.regiments.removeAll { $0.strength == 0 }
            guard let haven, !army.regiments.isEmpty else {
                state.armies.removeValue(forKey: id)
                continue
            }
            army.stationCity = nil
            army.cityMarch = nil
            army.province = haven
            army.commission?.atFoundingCity = false
            army.movement = nil
            army.routeAfterOccupation = nil
            state.armies[id] = army
        }
    }

    private mutating func resolveBattles(arrivals: [Int: String]) {
        let byProvince = Dictionary(grouping: state.armies.values.filter { $0.cityMarch == nil && $0.stationCity == nil && $0.needsCityTarget != true }, by: \.province)
        for province in byProvince.keys.sorted() {
            guard let area = theater.territories[province] else { continue }
            let battle = resolveEngagement(byProvince[province] ?? [], previous: activeBattle(in: province),
                area: area, holder: state.owners[province], arriving: arrivals[province], site: String(province))
            if let battle { state.battles[province] = battle }
        }
    }

    mutating func resolveEngagement(_ present: [MilitaryArmy], previous: MilitaryBattle?,
                                    area: MilitaryTerritory, holder: String?, arriving: String?, site: String) -> MilitaryBattle? {
        let province = area.id
        let participants = Dictionary(grouping: present, by: \.owner)
        var battle = previous
        if battle == nil {
            let owners = participants.keys.sorted()
            for first in owners {
                guard let second = owners.first(where: { hostile(first, $0) }) else { continue }
                let attacker = arriving.flatMap { $0 == first || $0 == second ? $0 : nil }
                    ?? (holder == first ? second : first)
                battle = MilitaryBattle(province: province, attacker: attacker, defender: attacker == first ? second : first)
                break
            }
        }
        guard var battle else { return nil }
        let attackers = participants[battle.attacker] ?? []
        let defenders = participants[battle.defender] ?? []
        let attackerIDs = attackers.map(\.id).sorted()
        let defenderIDs = defenders.map(\.id).sorted()
        for id in attackerIDs + defenderIDs { state.armies[id]?.movement = nil }

        let frontA = formation(attackers, width: area.terrain.width)
        let frontB = formation(defenders, width: area.terrain.width)
        let attack = hits(from: frontA, to: frontB, terrain: area.terrain.defense)
        let defense = hits(from: frontB, to: frontA, terrain: 1)
        battle.days += 1
        let hadFighting = battle.defenderLosses > 0 || battle.attackerLosses > 0
        let defenderLosses = apply(attack)
        let attackerLosses = apply(defense)
        battle.defenderLosses += defenderLosses
        battle.attackerLosses += attackerLosses
        recordConflict(battle.attacker, battle.defender, losses: defenderLosses - attackerLosses)
        if !hadFighting && defenderLosses + attackerLosses > 0 {
            let started = state.day - battle.days + 1
            recordRelationChange(CountryPair(battle.attacker, battle.defender), id: "battle:\(site):\(started)",
                                 reason: .battle, delta: -5)
        }
        let aliveA = canFight(attackerIDs.compactMap { state.armies[$0] })
        let aliveB = canFight(defenderIDs.compactMap { state.armies[$0] })
        if !aliveA || !aliveB {
            if !aliveA { retreat(attackerIDs, from: province) }
            if !aliveB { retreat(defenderIDs, from: province) }
            battle.winner = aliveA ? battle.attacker : aliveB ? battle.defender : ""
        }
        for id in attackerIDs + defenderIDs {
            state.armies[id]?.regiments.removeAll { $0.strength == 0 }
            if state.armies[id]?.regiments.isEmpty == true { state.armies.removeValue(forKey: id) }
        }
        return battle
    }

    private mutating func resolveSieges(coverage: [Int: Double]) {
        let byProvince = Dictionary(grouping: state.armies.values.filter { $0.cityMarch == nil && $0.stationCity == nil && $0.needsCityTarget != true }, by: \.province)
        for province in state.sieges.keys.sorted() where byProvince[province] == nil {
            state.sieges.removeValue(forKey: province)
        }
        for province in byProvince.keys.sorted() {
            guard let area = theater.territories[province], let holder = state.owners[province],
                  activeBattle(in: province) == nil else { continue }
            if cityControl(in: province).count > 1 {
                state.sieges.removeValue(forKey: province)
                continue
            }
            let armies = (byProvince[province] ?? []).filter { hostile(holder, $0.owner) && $0.movement == nil }
            guard let owner = armies.map(\.owner).sorted().first else {
                state.sieges.removeValue(forKey: province)
                continue
            }
            var force = 0.0
            var supportedForce = 0.0
            for army in armies.sorted(by: { $0.id < $1.id }) where army.owner == owner {
                let regimentPower = army.regiments.reduce(0.0) { score, regiment in
                    score + regiment.kind.stats.siege * Double(regiment.strength) / Double(regiment.kind.stats.manpower)
                }
                let power = regimentPower * (1 + (general(for: army)?.siege ?? 0))
                force += power
                supportedForce += power * (coverage[army.id] ?? 1)
            }
            let efficiency = force > 0 ? 0.25 + 0.75 * (supportedForce / force) : 1
            let previous = state.sieges[province]
            let dailyGain = max(1.5, (5 + force * 1.5) / Double(1 + area.fort))
            let progress = (previous?.attacker == owner ? previous?.progress ?? 0 : 0) + dailyGain * efficiency
            if progress >= 100 {
                recordConflict(owner, holder, captures: 1)
                recordOccupation("p\(province)", from: holder, by: owner)
                state.owners[province] = owner
                if theater.era == .historical, state.supplyCenters?[owner] == nil {
                    state.supplyCenters?[owner] = province
                }
                state.sieges.removeValue(forKey: province)
                for id in armies.map(\.id).sorted() {
                    guard var army = state.armies[id], army.owner == owner, let route = army.routeAfterOccupation else { continue }
                    if let destination = route.first, mayEnter(destination, owner: owner) {
                        army.movement = nextMovement(army, route: route)
                    }
                    army.routeAfterOccupation = nil
                    state.armies[id] = army
                }
            } else {
                state.sieges[province] = MilitarySiege(attacker: owner, progress: progress)
            }
        }
    }
}

extension MilitaryEngine {
    func observations(for owner: String, in province: Int? = nil) -> [ArmyObservation] {
        (state.intelligence?[owner]?.armies.values.filter { province == nil || $0.province == province } ?? [])
            .sorted { ($0.province, $0.owner, $0.id) < ($1.province, $1.owner, $1.id) }
    }

    func intelligenceSummary(for owner: String, in province: Int) -> String {
        let reports = observations(for: owner, in: province)
        let current = reports.filter { $0.day == state.day }
        if !current.isEmpty {
            return "Bugün doğrulandı · ≈\(current.reduce(0) { $0 + $1.strength }) yabancı asker"
        }
        if let latest = reports.map(\.day).max() { return "Son görülme · \(latest). gün" }
        if let survey = state.intelligence?[owner]?.provinces[province] {
            return "\(survey.day). gün · Yabancı ordu görülmedi"
        }
        return "Askerî gözlem yok"
    }

    func hasScout(_ id: Int) -> Bool { theater.era == .historical && state.scouts?[id] != nil }

    func scoutTargets(for army: MilitaryArmy) -> [Int] {
        guard theater.era == .historical, !hasScout(army.id), army.movement == nil,
              army.routeAfterOccupation == nil, activeBattle(in: army.province) == nil,
              state.sieges[army.province] == nil, state.owners[army.province] == army.owner else { return [] }
        return (theater.links[army.province] ?? []).filter {
            state.owners[$0] != nil && state.owners[$0] != army.owner
        }.sorted()
    }

    static let scoutDays = 2

    mutating func orderScout(army id: Int, target: Int, campaign: CampaignRun?) -> Bool {
        guard state.day <= 1_000_000 - Self.scoutDays, let army = state.armies[id], army.owner == state.player,
              commandIssue(as: army.owner, campaign: campaign) == nil, scoutTargets(for: army).contains(target) else { return false }
        state.scouts?[id] = ScoutOrder(owner: army.owner, origin: army.province, target: target, due: state.day + Self.scoutDays)
        return true
    }

    mutating func refreshIntelligence(completeScouts: Bool = false) {
        guard theater.era == .historical else { return }
        var ledgers = state.intelligence ?? [:]
        let byProvince = Dictionary(grouping: state.armies.values.filter { $0.cityMarch == nil && $0.stationCity == nil && $0.needsCityTarget != true }, by: \.province)
        let garrisons = Dictionary(grouping: state.armies.values, by: \.owner)
        let land = Dictionary(grouping: state.owners.keys, by: { state.owners[$0] ?? "" })
        var scouts = state.scouts ?? [:]
        for owner in state.treasuries.keys.sorted() {
            var ledger = ledgers[owner] ?? CountryIntelligence()
            let contact = Set(land[owner] ?? []).union((garrisons[owner] ?? []).map(\.province))
            var inspected = Dictionary(uniqueKeysWithValues: contact.map { ($0, IntelligenceSource.contact) })
            if completeScouts {
                for id in scouts.keys.sorted() {
                    guard let order = scouts[id], order.owner == owner else { continue }
                    guard let army = state.armies[id], army.owner == owner, army.province == order.origin,
                          state.owners[order.origin] == owner, activeBattle(in: order.origin) == nil,
                          state.sieges[order.origin] == nil else {
                        scouts.removeValue(forKey: id)
                        if owner == state.player { recordScoutNotice(order.target, body: "Keşif, çıkış vilayetindeki temas veya kontrol kaybı nedeniyle iptal edildi.") }
                        continue
                    }
                    guard order.due <= state.day else { continue }
                    inspected[order.target] = .scouting
                    scouts.removeValue(forKey: id)
                    if owner == state.player {
                        let sightings = (byProvince[order.target] ?? []).filter { $0.owner != owner }.sorted { $0.id < $1.id }
                        let body = sightings.isEmpty ? "Yabancı ordu görülmedi." : sightings.map {
                            "\(ownerName($0.owner)) · yaklaşık \(Self.estimatedStrength($0)) asker"
                        }.joined(separator: " · ")
                        recordScoutNotice(order.target, body: body)
                    }
                }
            }
            ledger.armies = ledger.armies.filter { inspected[$0.value.province] == nil }
            for (province, source) in inspected {
                ledger.provinces[province] = ProvinceObservation(day: state.day, source: source)
                for army in byProvince[province] ?? [] where army.owner != owner {
                    ledger.armies[army.id] = ArmyObservation(id: army.id, owner: army.owner, province: province,
                                                          day: state.day, strength: Self.estimatedStrength(army), source: source)
                }
            }
            ledgers[owner] = ledger
        }
        state.scouts = scouts
        state.intelligence = ledgers
    }

    private static func estimatedStrength(_ army: MilitaryArmy) -> Int {
        max(100, ((army.strength + 50) / 100) * 100)
    }

    private mutating func recordScoutNotice(_ province: Int, body: String) {
        let name = territoryName(in: province) ?? "Vilayet"
        let key = theater.provinceIDsByKey.first { $0.value == province }?.key
        state.scoutNotices?.append(DispatchNotice(day: state.day, title: "Keşif raporu",
                                                body: "\(name) · \(body)", provinceKey: key))
    }
}


extension MilitaryEngine {
    @discardableResult
    mutating func commitRegionalPriority(_ kind: RegionalPriority, province: Int, as owner: String,
                                         campaign: CampaignRun? = nil) -> String {
        let option = regionalOption(kind, province: province, owner: owner, campaign: campaign)
        guard let item = option.quote else { return option.issue ?? "Taahhüt açılamadı." }
        let name = territoryName(in: province) ?? "Vilayet"
        if item.advance > 0 {
            _ = adjustGold(for: owner, by: item.advance, title: "\(name) · Merkez avansı")
            if state.regionalAdvanceAfter == nil { state.regionalAdvanceAfter = [:] }
            state.regionalAdvanceAfter?[owner] = state.day + 24
        }
        if state.regionalCommitments == nil { state.regionalCommitments = [:] }
        state.regionalCommitments?[province] = item
        return "\(name) · \(kind.title) · Bugün +\(CampaignOpening.amount(item.advance)) altın · Vade \(item.due). gün."
    }

    private mutating func settleRegionalCommitments(opening: Self) {
        guard theater.era == .historical, let commitments = state.regionalCommitments else { return }
        for (province, var item) in commitments.sorted(by: { $0.key < $1.key }) {
            let received = opening.regionalDeduction(item)
            item.diverted += received
            if received + 0.00001 < item.dailyGold && opening.state.owners[province] == item.owner {
                item.interruptedDays += 1
                if item.kind == .investment && opening.activeBattle(in: province) != nil {
                    item.lastInterruption = "muharebe"
                } else if item.kind == .investment && opening.state.sieges[province] != nil {
                    item.lastInterruption = "kuşatma"
                } else {
                    item.lastInterruption = "merkez payı yetersiz"
                }
            }
            var result: String?
            if state.owners[province] != item.owner {
                result = "Kontrol değişti. Gelecek kesintiler ve yerel destek iptal edildi."
            } else if state.day == item.due {
                if let building = item.building {
                    if !constructionIsPaused(in: province), let project = projectAtSite(building, in: province, cityID: item.cityID) {
                        // Normal construction still advances once later in the day.
                        let work = min(project.remainingDays - 1, RegionalCommitment.work(for: item.diverted))
                        if let city = item.cityID {
                            state.cityConstruction?[city]?[building]?.remainingDays -= work
                        } else {
                            state.construction?[province]?[building]?.remainingDays -= work
                        }
                        result = work > 0 ? "\(building.name(in: theater.era)) \(work) gün hızlandı."
                            : "Birikim ek inşaat işine yetmedi."
                    } else {
                        result = "İnşaat durduğu için vade desteği uygulanamadı."
                    }
                } else {
                    result = "Merkez avansının gelir kesintisi sona erdi."
                }
            }
            if let result {
                let reason = item.lastInterruption.map { " \(item.interruptedDays) gün aksama · Son neden \($0)." } ?? ""
                let text = "\(result) Ayrılan toplam \(CampaignOpening.amount(item.diverted)) altın.\(reason)"
                if state.regionalOutcomes == nil { state.regionalOutcomes = [] }
                state.regionalOutcomes?.append(.init(owner: item.owner, province: province, day: state.day, text: text))
                state.regionalOutcomes = Array((state.regionalOutcomes ?? []).suffix(96))
                state.regionalCommitments?.removeValue(forKey: province)
                if item.owner == state.player {
                    let name = territoryName(in: province) ?? "Vilayet"
                    state.treasuryDay?.movements.append(.init(title: "\(name) · \(text)", gold: 0))
                }
            } else {
                state.regionalCommitments?[province] = item
            }
        }
    }
}
