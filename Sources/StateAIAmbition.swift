import Foundation

// Serbest oyunda AI devletlerinin oyuncu gibi davranmasını sağlayan katman:
// rekabet gerginliği, ordu büyütme, hazineyi yatırıma çevirme ve toprak iddiasıyla savaş.
// Kararlar yalnız gün ve ülke kimliğinden türetilir; aynı kayıt aynı sonucu verir.
extension StateAI {
    struct Ambition: Decodable, Equatable {
        let aggression: Int
        let militarism: Int
        // Rakip ülke → o ülkeden istenen vilayet anahtarları.
        let claims: [String: [String]]

        static let standard = Self(aggression: 15, militarism: 40, claims: [:])

        static let historical: [String: Self] = {
            guard let url = Bundle.module.url(forResource: "ai_ambitions_1877", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let values = try? JSONDecoder().decode([String: Self].self, from: data) else { return [:] }
            return values.filter { (0...100).contains($0.value.aggression) && (0...100).contains($0.value.militarism) }
        }()
    }

    // Toprak iddiası olan çiftler birbirine güvence, ticaret veya yakınlaşma önermez.
    static func rivals(_ first: String, _ second: String) -> Bool {
        Ambition.historical[first]?.claims[second] != nil || Ambition.historical[second]?.claims[first] != nil
    }

    enum AmbitionRules {
        static let openingPeace = 20          // ilk günlerde ihtiras savaşı yok
        static let playerGrace = 90           // oyuncuya karşı ek hazırlık süresi
        static let maximumWars = 5            // dünyada aynı anda
        static let restDays = 60              // bir ülkenin iki savaşı arasında
        static let warDays = 75               // sonuçsuz ihtiras savaşının süresi
        static let marchDays = 30
        static let tensionInterval = 6
        static let buildupInterval = 5
        static let declarationInterval = 5
    }

    static func roll(_ owner: String, day: Int, salt: Int) -> Int {
        let value = (owner + "|\(day)|\(salt)").utf8.reduce(UInt64(14_695_981_039_346_656_037)) {
            ($0 ^ UInt64($1)) &* 1_099_511_628_211
        }
        return Int((value >> 17) % 100)
    }
}

extension MilitaryEngine {
    mutating func advanceAmbitions(trace: StateAI.TraceSink? = nil) {
        guard theater.era == .historical, state.day >= 2 else { return }
        let owners = Set(state.owners.values).subtracting([state.player]).sorted()
        func due(_ owner: String, _ interval: Int) -> Bool {
            StateAI.scheduled(owner, day: state.day, first: 2, interval: interval, distributed: true)
        }
        for owner in owners where due(owner, StateAI.AmbitionRules.tensionInterval) {
            raiseTension(of: owner)
        }
        let builders = owners.filter { due($0, StateAI.AmbitionRules.buildupInterval) }
        let claimants = state.day < StateAI.AmbitionRules.openingPeace ? [] : owners.filter {
            due($0, StateAI.AmbitionRules.declarationInterval) && StateAI.Ambition.historical[$0] != nil
        }
        guard !builders.isEmpty || !claimants.isEmpty else { return }
        let ledger = treasuryProjection().accounts
        for owner in builders {
            buildArmy(owner, account: ledger[owner], trace: trace)
            pacifyIfNeeded(owner, account: ledger[owner])
            adoptReformIfRich(owner, account: ledger[owner],
                              militarism: (StateAI.Ambition.historical[owner] ?? .standard).militarism)
            invest(owner, account: ledger[owner], trace: trace)
        }
        for owner in claimants {
            declareAmbitionWar(owner, account: ledger[owner])
        }
    }

    private func atWar(_ owner: String) -> Bool {
        state.wars.contains { $0.first == owner || $0.second == owner }
    }

    private mutating func raiseTension(of owner: String) {
        guard let ambition = StateAI.Ambition.historical[owner] else { return }
        let living = Set(state.owners.values)
        for other in ambition.claims.keys.sorted() where living.contains(other) && state.treasuries[other] != nil {
            let pair = CountryPair(owner, other)
            let record = relationRecord(pair)
            guard !state.wars.contains(pair), record.assurance == nil, (record.armisticeUntil ?? 0) < state.day,
                  record.score > -85,
                  StateAI.roll(owner + other, day: state.day, salt: 1) < ambition.aggression else { continue }
            recordRelationChange(pair, id: "rivalry:\(state.day):\(owner)", reason: .rivalry,
                                 delta: -(3 + ambition.aggression / 15))
        }
    }

    // Savaşan veya gergin ülke daha büyük ordu ister. Gelirin karşılayamayacağı alay kurulmaz.
    private mutating func buildArmy(_ owner: String, account: TreasuryDay?, trace: StateAI.TraceSink?) {
        guard let account, state.treasuries[owner] != nil else { return }
        let ambition = StateAI.Ambition.historical[owner] ?? .standard
        let land = held(by: owner)
        guard !land.isEmpty else { return }
        let fighting = atWar(owner)
        let tense = fighting || ambition.claims.keys.contains {
            relationRecord(CountryPair(owner, $0)).score <= -30
        }
        let wanted = 2 + land.count + ambition.militarism / 15 + (tense ? 3 : 0) + (fighting ? 3 : 0)
        let target = min(regimentLimit(owner), wanted)
        var balance = account.centerShare - account.upkeep
        // İkmal merkezi doyurabileceğinden fazla asker, orduyu yürüyemez hale getirir (ArmySupply).
        let ration = state.supplyCenters?[owner].flatMap { theater.territories[$0] }.map { max(20, 4 * $0.income) } ?? 20
        var demand = soldiers(owner) / 100
            + Double((state.regimentTraining ?? []).filter { $0.owner == owner }.reduce(0) { $0 + $1.kind.stats.manpower }) / 100
        let seats = land.sorted { ($0.isCapital ? 0 : 1, $0.id) < ($1.isCapital ? 0 : 1, $1.id) }
        var ordered = 0
        var busy = Set((state.regimentTraining ?? []).map(\.cityID))
        for province in seats {
            for city in theater.cities(in: province.id) where !busy.contains(city.id) {
                let used = recruitmentCapacityUsed(owner)
                guard ordered < (fighting ? 4 : 2), used < target else { return }
                let kind: RegimentKind = [.regular, .redif, .regular, .fieldGun, .cavalry][used % 5]
                let appetite = Double(kind.stats.manpower) / 100
                guard balance - kind.stats.upkeep >= 0.5, demand + appetite <= 0.8 * ration else { return }
                let quote = recruitmentQuote(kind, in: province.id, cityID: city.id, as: owner)
                // Gergin ülke birikimini önce orduya ayırır.
                let reserve = (fighting ? 10 : tense ? 30 : 150) + 2 * account.upkeep
                guard quote.issue == nil,
                      (state.treasuries[owner]?.gold ?? 0) >= Double(quote.gold) + reserve else { continue }
                _ = recruit(kind, province: province.id, cityID: city.id, as: owner)
                guard recruitmentCapacityUsed(owner) > used else { continue }
                busy.insert(city.id)
                balance -= kind.stats.upkeep
                demand += appetite
                ordered += 1
                trace?(.init(owner: owner, kind: .recruit, detail: kind.rawValue, province: province.id))
            }
        }
    }

    // Biriken altın atıl kalmasın: zengin ülke aynı anda birkaç projeye başlar.
    private mutating func invest(_ owner: String, account: TreasuryDay?, trace: StateAI.TraceSink?) {
        guard let account else { return }
        let reserve = 400 + 15 * account.upkeep
        var started = 0
        let pace = min(8, 2 + Int((state.treasuries[owner]?.gold ?? 0) / 2_000))
        for province in held(by: owner) {
            guard started < pace, (state.treasuries[owner]?.gold ?? 0) > reserve else { return }
            guard constructionProjects(in: province.id).count < pace, !constructionIsPaused(in: province.id) else { continue }
            let first = StateAI.roll(owner, day: state.day, salt: province.id) % EconomicBuilding.allCases.count
            for offset in 0..<EconomicBuilding.allCases.count {
                let building = EconomicBuilding.allCases[(first + offset) % EconomicBuilding.allCases.count]
                let city = automaticConstructionCity(building, in: province.id)
                guard constructionIssue(building, in: province.id, cityID: city, as: owner, campaign: nil) == nil,
                      projectAtSite(building, in: province.id, cityID: city) == nil else { continue }
                _ = construct(building, in: province.id, as: owner, campaign: nil)
                guard projectAtSite(building, in: province.id, cityID: city) != nil else { continue }
                started += 1
                trace?(.init(owner: owner, kind: .building, detail: building.rawValue, province: province.id))
                break
            }
        }
    }

    private func soldiers(_ owner: String) -> Double {
        Double(state.armies.values.filter { $0.owner == owner }.reduce(0) { $0 + $1.strength })
    }

    private func recentlyFought(_ owner: String) -> Bool {
        (state.relations ?? [:]).contains { pair, record in
            (pair.first == owner || pair.second == owner)
                && record.warPlan?.endedDay.map { state.day - $0 < StateAI.AmbitionRules.restDays } == true
        }
    }

    private mutating func declareAmbitionWar(_ owner: String, account: TreasuryDay?) {
        guard let ambition = StateAI.Ambition.historical[owner],
              state.wars.count < StateAI.AmbitionRules.maximumWars, !atWar(owner), !recentlyFought(owner) else { return }
        let view = warObservation(for: owner, account: account)
        guard view.canStartWar else { return }
        let living = Set(state.owners.values)
        let hostility = -(75 - ambition.aggression / 2)
        // En gergin rakipten başla.
        let rivals = ambition.claims.keys.sorted()
            .map { ($0, relationRecord(CountryPair(owner, $0)).score) }
            .sorted { ($0.1, $0.0) < ($1.1, $1.0) }
        for (other, score) in rivals {
            let pair = CountryPair(owner, other)
            guard other != owner, living.contains(other), score <= hostility,
                  other != state.player || state.day >= StateAI.AmbitionRules.playerGrace,
                  relationRecord(pair).request == nil,
                  commandIssue(as: owner, declaringAgainst: other, campaign: nil) == nil else { continue }
            // Güç tahmini kesin değildir. Başka cephede savaşan hedef daha zayıf görünür.
            let fronts = state.wars.filter { $0.first == other || $0.second == other }.count
            let guess = 0.8 + Double(StateAI.roll(owner + other, day: state.day, salt: 2)) / 250
            let enemy = soldiers(other) * guess / Double(1 + fronts)
            guard soldiers(owner) >= enemy * (1.4 - Double(ambition.aggression) / 200),
                  StateAI.roll(owner + other, day: state.day, salt: 3) < ambition.aggression else { continue }
            let wanted = (ambition.claims[other] ?? []).compactMap { theater.provinceIDsByKey[$0] }
            let goals = limitedGoals(as: owner, against: other).filter { $0.kind == .capture }
            for province in wanted {
                guard let goal = goals.first(where: { $0.province == province }),
                      // Bir ülkenin son toprağı, yalnız ezici üstünlükle ve oyuncu değilse hedef olur.
                      held(by: other).count > 1 || (other != state.player && soldiers(owner) >= 2 * enemy),
                      marchCandidate(view, to: province, prospectiveEnemy: other, requireSupply: true,
                                     within: StateAI.AmbitionRules.marchDays) != nil else { continue }
                let plan = StateWarPlan(attacker: owner, province: province, objective: .ambition, openedDay: state.day)
                _ = setWar(with: other, declared: true, as: owner, campaign: nil, plan: plan, goal: goal)
                return
            }
        }
    }
}
