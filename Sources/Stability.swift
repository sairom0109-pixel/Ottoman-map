import Foundation

/// Vilayet asayişi (0–100). Fetih, yabancı yönetim, farklı inanç, savaş ve ağır vergi düşürür;
/// garnizon, jandarma ve idari ıslahatlar yükseltir. Asayiş 50'nin altında gelir azalır,
/// uzun süre 20'nin altında kalırsa isyan çıkar: gelir kesilir, inşaat ve asker toplama durur.
/// Değer her gün hedefine doğru yavaşça kayar; böylece fethin ardından toparlanmak zaman alır.
struct ProvinceStability: Codable, Equatable {
    var value: Double
    /// Son görülen sahip: el değiştirmeyi (fetih, antlaşma) nereden gelirse gelsin yakalar.
    var owner: String
    var lowDays: Int?
    var revolt: Bool?
    var gendarmerieUntil: Int?
}

enum StabilityRules {
    static let base = 70
    static let taxPerLevel = 3
    static let taxCap = 15
    static let foreignRule = 20
    static let otherFaith = 15
    static let perWar = 7
    static let warCap = 21
    static let garrison = 10
    static let gendarmerie = 25
    static let gendarmerieDays = 30
    static let dailyDrift = 1.5
    /// Fethin hemen ardından asayiş en çok bu değerdedir.
    static let conquestCeiling = 25.0
    /// Gelir bu değerin altında azalmaya başlar (0'da yarıya iner).
    static let incomeThreshold = 50.0
    static let revoltBelow = 20.0
    static let revoltAfterDays = 7
    static let revoltEndsAbove = 35.0
}

struct StabilityFactor: Equatable {
    let title: String
    let points: Int
}

extension MilitaryEngine {
    /// Ülkenin inanç ailesi (1877 hükümdar verisinden): farklı ailedeki fetih toprağı asayişi düşürür.
    static func faithFamily(_ text: String?) -> String? {
        guard let text = text?.lowercased(with: Locale(identifier: "tr_TR")) else { return nil }
        if text.contains("islam") || text.contains("i̇slam") || text.contains("islâm") { return "islam" }
        if ["hristiyan", "katolik", "ortodoks", "protestan", "lutheran", "anglikan"].contains(where: text.contains) { return "christian" }
        if text.contains("budizm") || text.contains("konfüçyüs") || text.contains("şinto") { return "eastern" }
        return "other"
    }

    func faith(of owner: String) -> String? {
        Self.faithFamily(Rulers.ruler(for: owner, era: theater.era)?.religion)
    }

    /// Bir günlük hesap için ortak bilgiler; her vilayette yeniden hesaplanmasın.
    struct StabilityContext {
        let wars: [String: Int]
        let garrisons: Set<Int>
    }

    func stabilityContext() -> StabilityContext {
        var wars: [String: Int] = [:]
        for pair in state.wars {
            wars[pair.first, default: 0] += 1
            wars[pair.second, default: 0] += 1
        }
        var garrisons = Set<Int>()
        for army in state.armies.values where state.owners[army.province] == army.owner && army.movement == nil {
            garrisons.insert(army.province)
        }
        return .init(wars: wars, garrisons: garrisons)
    }

    /// Hedef asayişin gerekçeleri; panelde de aynen gösterilir.
    func stabilityFactors(in province: Int, context: StabilityContext? = nil) -> [StabilityFactor] {
        guard let territory = theater.territories[province], let owner = state.owners[province] else { return [] }
        let context = context ?? stabilityContext()
        var factors = [StabilityFactor(title: "Temel düzen", points: StabilityRules.base)]
        let tax = buildingLevels(in: province)[.tax, default: 0]
        if tax > 0 {
            factors.append(.init(title: "Vergi daireleri (\(tax) seviye)",
                                 points: -min(StabilityRules.taxCap, tax * StabilityRules.taxPerLevel)))
        }
        if territory.owner != owner {
            factors.append(.init(title: "Yabancı yönetim", points: -StabilityRules.foreignRule))
            if let ruling = faith(of: owner), let local = faith(of: territory.owner), ruling != local {
                factors.append(.init(title: "Farklı inanç", points: -StabilityRules.otherFaith))
            }
        }
        let wars = context.wars[owner] ?? 0
        if wars > 0 {
            factors.append(.init(title: wars == 1 ? "Savaş yorgunluğu" : "Savaş yorgunluğu (\(wars) cephe)",
                                 points: -min(StabilityRules.warCap, wars * StabilityRules.perWar)))
        }
        if context.garrisons.contains(province) {
            factors.append(.init(title: "Garnizon", points: StabilityRules.garrison))
        }
        if let until = state.stability?[province]?.gendarmerieUntil, until >= state.day {
            factors.append(.init(title: "Jandarma (\(until - state.day + 1) gün)", points: StabilityRules.gendarmerie))
        }
        let reforms = Int((reformModifier(.stability, for: owner) * 100).rounded())
        if reforms != 0 { factors.append(.init(title: "Islahatlar", points: reforms)) }
        return factors
    }

    func stabilityTarget(in province: Int, context: StabilityContext? = nil) -> Double {
        Double(max(0, min(100, stabilityFactors(in: province, context: context).reduce(0) { $0 + $1.points })))
    }

    /// Bugünkü asayiş; kaydı olmayan vilayet hedefindedir (oyun başı dengede başlar).
    func stability(in province: Int) -> Double {
        state.stability?[province]?.value ?? stabilityTarget(in: province)
    }

    func inRevolt(_ province: Int) -> Bool { state.stability?[province]?.revolt == true }

    /// Vilayetin hazineye giden geliri bu oranla çarpılır.
    func stabilityIncomeFactor(in province: Int) -> Double {
        guard let record = state.stability?[province] else { return 1 }
        if record.revolt == true { return 0 }
        guard record.value < StabilityRules.incomeThreshold else { return 1 }
        return 0.5 + max(0, record.value) / 100
    }

    /// Vilayeti başka bir devletin elindeyken tek tek alınmış (veya antlaşmayla verilmiş) şehir:
    /// vilayetin asayişi yerine, yeni sahibinin bu şehirdeki yabancı yönetim, inanç ve savaş yükü sayılır.
    func occupiedCityTarget(_ city: String, controller: String, context: StabilityContext? = nil) -> Double? {
        guard let province = theater.province(forCity: city), let native = theater.territories[province]?.owner,
              controller != native, controller != state.owners[province] else { return nil }
        let context = context ?? stabilityContext()
        var points = StabilityRules.base - StabilityRules.foreignRule
        if let ruling = faith(of: controller), let local = faith(of: native), ruling != local { points -= StabilityRules.otherFaith }
        points -= min(StabilityRules.warCap, (context.wars[controller] ?? 0) * StabilityRules.perWar)
        points += Int((reformModifier(.stability, for: controller) * 100).rounded())
        return Double(max(0, min(100, points)))
    }

    /// İşgal edilmiş şehrin, yeni sahibine giden gelir oranı.
    func occupiedCityIncomeFactor(_ city: String, controller: String, context: StabilityContext? = nil) -> Double {
        guard let target = occupiedCityTarget(city, controller: controller, context: context),
              target < StabilityRules.incomeThreshold else { return 1 }
        return 0.5 + target / 100
    }

    mutating func advanceStability() {
        let context = stabilityContext()
        var table = state.stability ?? [:]
        for province in theater.territories.keys.sorted() {
            guard let owner = state.owners[province] else { continue }
            let target = stabilityTarget(in: province, context: context)
            var record = table[province] ?? ProvinceStability(value: target, owner: owner)
            if record.owner != owner {
                record = ProvinceStability(value: min(record.value, StabilityRules.conquestCeiling), owner: owner)
            }
            if record.value < target { record.value = min(target, record.value + StabilityRules.dailyDrift) }
            else if record.value > target { record.value = max(target, record.value - StabilityRules.dailyDrift) }
            if let until = record.gendarmerieUntil, until < state.day { record.gendarmerieUntil = nil }
            if record.revolt == true {
                if record.value > StabilityRules.revoltEndsAbove {
                    record.revolt = nil
                    record.lowDays = nil
                }
            } else if record.value < StabilityRules.revoltBelow {
                let days = (record.lowDays ?? 0) + 1
                record.lowDays = days
                if days >= StabilityRules.revoltAfterDays { record.revolt = true }
            } else {
                record.lowDays = nil
            }
            table[province] = record
        }
        state.stability = table
    }

    // MARK: Jandarma

    func gendarmerieCost(in province: Int) -> Int {
        let income = theater.territories[province]?.income ?? 0
        return max(40, Int((income * 10 / 5).rounded()) * 5)
    }

    func gendarmerieIssue(in province: Int, as actor: String? = nil, campaign: CampaignRun? = nil) -> String? {
        let owner = actor ?? state.player
        if let issue = commandIssue(as: owner, spending: true, campaign: campaign) { return issue }
        guard state.owners[province] == owner else { return "Yalnızca kendi vilayetine jandarma gönderebilirsin." }
        if let until = state.stability?[province]?.gendarmerieUntil, until >= state.day {
            return "Jandarma zaten görevde · \(until - state.day + 1) gün."
        }
        guard (state.treasuries[owner]?.gold ?? 0) >= Double(gendarmerieCost(in: province)) else { return "Hazine yetersiz." }
        return nil
    }

    @discardableResult
    mutating func sendGendarmerie(to province: Int, as actor: String? = nil, quotedCost: Int? = nil,
                                  campaign: CampaignRun? = nil) -> String {
        let owner = actor ?? state.player
        if let issue = gendarmerieIssue(in: province, as: owner, campaign: campaign) { return issue }
        let cost = gendarmerieCost(in: province)
        if let quotedCost, quotedCost != cost { return "Jandarma bedeli değişti. Güncel tutarı kontrol et." }
        let name = territoryName(in: province) ?? "Vilayet"
        guard adjustGold(for: owner, by: -Double(cost), title: "\(name) · Jandarma") else { return "Hazine yetersiz." }
        if state.stability == nil { state.stability = [:] }
        var record = state.stability?[province] ?? ProvinceStability(value: stabilityTarget(in: province), owner: owner)
        record.gendarmerieUntil = state.day + StabilityRules.gendarmerieDays - 1
        state.stability?[province] = record
        return "\(name) · Jandarma görevde, \(StabilityRules.gendarmerieDays) gün."
    }

    /// AI: isyandaki veya isyana yaklaşan vilayetine, yedek akçesini bozmadan jandarma gönderir.
    mutating func pacifyIfNeeded(_ owner: String, account: TreasuryDay?) {
        guard owner != state.player, let account, let table = state.stability else { return }
        let reserve = 150 + 10 * account.upkeep
        let troubled = table.filter { $0.value.owner == owner && ($0.value.revolt == true || $0.value.value < 28) }
            .sorted { ($0.value.value, $0.key) < ($1.value.value, $1.key) }
        for (province, _) in troubled.prefix(2) {
            guard (state.treasuries[owner]?.gold ?? 0) >= Double(gendarmerieCost(in: province)) + reserve else { return }
            if gendarmerieIssue(in: province, as: owner) == nil { sendGendarmerie(to: province, as: owner) }
        }
    }
}
