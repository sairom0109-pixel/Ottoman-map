import Foundation

// Serbest oyunun tarihi: seçimli devlet meseleleri (events.json), millî hedef zincirleri
// (national_goals.json), süreli ferman etkileri, prestij ve dönem sonu (zafer ekranı).
// Kampanyalar kendi olaylarını yürütür; bu katman yalnız serbest oyunda çalışır.

/// Kayıtta saklanan tarih akışı. Yalnız oyuncunun devleti için tutulur; oyuncu ülke değiştirirse yeniden başlar.
struct ChronicleState: Codable, Equatable {
    struct Pending: Codable, Equatable {
        let id: String
        let day: Int
        var province: Int?
        var partner: String?
    }

    struct TimedModifier: Codable, Equatable {
        let effect: String
        let percent: Int
        let until: Int
        let source: String
    }

    struct Entry: Codable, Equatable {
        let day: Int
        let title: String
        let detail: String
        let goal: Bool
    }

    enum Outcome: String, Codable { case completed, fallen }

    var owner: String
    /// Dönemin bittiği gün (1877 → 1 Ocak 1900; 2026 → 1 Ocak 2050).
    var endDay: Int
    var fired: [String: Int] = [:]
    var pending: Pending?
    var goals: [String: Int] = [:]
    var modifiers: [TimedModifier] = []
    var prestige = 0
    var entries: [Entry] = []
    var lastEventDay = 0
    var outcome: Outcome?
    /// Oyuncu dönem sonu ekranını gördü ve oynamaya devam etti.
    var concluded = false
}

/// Olay ve hedef koşulları; hepsi aynı anda sağlanmalıdır.
struct ChronicleCondition: Decodable, Equatable {
    struct RelationRule: Decodable, Equatable {
        let owner: String
        let min: Int?
        let max: Int?
    }

    var owners: [String]?
    var minDay: Int?
    var maxDay: Int?
    var atWar: Bool?
    var atWarWith: [String]?
    var provinces: [String]?
    var cities: [String]?
    var notCities: [String]?
    var lostCities: [String]?
    var minGoldDays: Int?
    var maxGoldDays: Int?
    var reforms: [String]?
    var notReforms: [String]?
    var minReforms: Int?
    var branchReforms: [String: Int]?
    var minRegiments: Int?
    var minFleets: Int?
    var buildings: [String: Int]?
    var minStability: Int?
    var unrest: Bool?
    var revolt: Bool?
    var relations: [RelationRule]?
    var minFriends: Int?
    var minCities: Int?
    var conquests: Int?
}

/// Bir kararın ya da hedef ödülünün etkileri.
struct ChronicleEffects: Decodable, Equatable {
    struct Modifier: Decodable, Equatable {
        let effect: Reform.Effect
        let percent: Int
        let days: Int
    }

    var goldDays: Int?
    var stability: Int?
    var stabilityAll: Int?
    var relation: Int?
    var relations: [String: Int]?
    var modifiers: [Modifier]?
    var prestige: Int?
}

extension Reform.Effect: Decodable {}

struct ChronicleEvent: Decodable, Identifiable, Equatable {
    struct Choice: Decodable, Identifiable, Equatable {
        let id: String
        let title: String
        let result: String
        let effects: ChronicleEffects
    }

    let id: String
    let era: MapScenario
    let icon: String
    let title: String
    let body: String
    /// 30 günde çıkma olasılığı (yüzde).
    let chance: Double
    let repeatAfter: Int?
    /// any, unrest, revolt, richest veya key:<vilayet anahtarı>
    let province: String?
    /// enemy, neighbor, rival, friend, holder:<şehir> veya bir devlet anahtarı
    let partner: String?
    let when: ChronicleCondition?
    let choices: [Choice]
}

struct NationalGoal: Decodable, Identifiable, Equatable {
    let id: String
    let owner: String?
    let era: MapScenario
    let icon: String
    let title: String
    let summary: String
    let requires: [String]?
    let when: ChronicleCondition
    let reward: ChronicleEffects

    var prestige: Int { reward.prestige ?? 10 }
}

enum ChronicleCatalog {
    static let events: [ChronicleEvent] = {
        struct File: Decodable { let events: [ChronicleEvent] }
        guard let url = Bundle.module.url(forResource: "events", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.events.filter { !$0.choices.isEmpty && $0.chance > 0 }
    }()

    static let eventsByID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    static let goals: [NationalGoal] = {
        struct File: Decodable { let goals: [NationalGoal] }
        guard let url = Bundle.module.url(forResource: "national_goals", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        let ids = Set(file.goals.map(\.id))
        return file.goals.filter { ($0.requires ?? []).allSatisfy { ids.contains($0) } }
    }()

    static let goalsByID = Dictionary(goals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
}

enum ChronicleRules {
    /// İki devlet meselesi arasında en az bu kadar gün geçer.
    static let eventGap = 25
    static let firstEventDay = 10
    /// Bu kadar gün mesele çıkmazsa olasılıklar artmaya başlar.
    static let quietDays = 30
    /// 1 Ocak 1877 → 1 Ocak 1900.
    static let historicalEndDay = 8_400
    static let modernEndYear = 2050
    static let friendScore = 50

    static func endDay(for era: MapScenario) -> Int {
        guard era == .modern else { return historicalEndDay }
        let calendar = Calendar(identifier: .gregorian)
        let start = era.startDate(calendar: calendar)
        let end = calendar.date(from: DateComponents(year: modernEndYear, month: 1, day: 1)) ?? start
        return max(365, calendar.dateComponents([.day], from: start, to: end).day ?? 8_400)
    }
}

/// Türkçe ek uyumu: "Anadolu" → "Anadolu'da", "Rusya İmparatorluğu" → "Rusya İmparatorluğu'ndan".
enum TurkishSuffix {
    private static let back: Set<Character> = ["a", "ı", "o", "u"]
    private static let vowels: Set<Character> = ["a", "e", "ı", "i", "o", "ö", "u", "ü"]
    private static let hard: Set<Character> = ["f", "s", "t", "k", "ç", "ş", "h", "p"]
    private static let possessiveEndings = ["ği", "ğı", "ğu", "ğü", "eti", "atı", "si", "sı", "su", "sü", "nu", "nü", "leri", "ları"]

    static func apply(_ name: String, _ suffix: String) -> String {
        let lower = name.lowercased(with: Locale(identifier: "tr_TR"))
        guard let last = lower.last, let vowel = lower.last(where: { vowels.contains($0) }) else { return name }
        let isBack = back.contains(vowel)
        let words = lower.split(separator: " ")
        let possessive = words.count > 1 && possessiveEndings.contains { words.last?.hasSuffix($0) == true }
        let endsWithVowel = vowels.contains(last)
        let a = isBack ? "a" : "e"
        let narrow: String = switch vowel {
        case "a", "ı": "ı"
        case "e", "i": "i"
        case "o", "u": "u"
        default: "ü"
        }
        let ending: String
        switch suffix {
        case "de", "den":
            let tail = suffix == "den" ? "n" : ""
            if possessive { ending = "nd" + a + tail }
            else { ending = (hard.contains(last) ? "t" : "d") + a + tail }
        case "e":
            ending = possessive ? "n" + a : (endsWithVowel ? "y" + a : a)
        case "i":
            ending = possessive ? "n" + narrow : (endsWithVowel ? "y" + narrow : narrow)
        case "in":
            ending = endsWithVowel ? "n" + narrow + "n" : narrow + "n"
        default:
            return name
        }
        return name + "’" + ending
    }
}

extension MilitaryEngine {
    // MARK: - Katalog

    var chronicle: ChronicleState? { state.chronicle }

    func chronicleEvent(_ id: String) -> ChronicleEvent? {
        ChronicleCatalog.eventsByID[id].flatMap { $0.era == theater.era ? $0 : nil }
    }

    /// Oyuncunun millî hedef zinciri: devlete özel zincir yoksa dönemin genel zinciri.
    func goalChain(for owner: String) -> [NationalGoal] {
        let era = ChronicleCatalog.goals.filter { $0.era == theater.era }
        let own = era.filter { $0.owner == owner }
        return own.isEmpty ? era.filter { $0.owner == nil } : own
    }

    enum GoalStatus: Equatable {
        case done(day: Int)
        case active
        case locked(missing: [String])
    }

    func goalStatus(_ goal: NationalGoal) -> GoalStatus {
        if let day = state.chronicle?.goals[goal.id] { return .done(day: day) }
        let missing = (goal.requires ?? []).filter { state.chronicle?.goals[$0] == nil }
        return missing.isEmpty ? .active : .locked(missing: missing)
    }

    // MARK: - Ölçümler

    struct ChronicleSnapshot {
        let owner: String
        let provinces: [MilitaryTerritory]
        let cities: [String]
        let conquests: Int
        let revenue: Double
    }

    func chronicleSnapshot(_ owner: String) -> ChronicleSnapshot {
        let provinces = held(by: owner)
        var cities: [String] = []
        var conquests = 0
        for province in theater.territories.keys.sorted() {
            for city in theater.cities(in: province) where cityOwner(city.id) == owner {
                cities.append(city.id)
                if theater.territories[province]?.owner != owner { conquests += 1 }
            }
        }
        return .init(owner: owner, provinces: provinces, cities: cities, conquests: conquests,
                     revenue: provinces.reduce(0) { $0 + regionalRevenue(in: $1.id).treasury })
    }

    /// Olay bedellerinin ölçüsü: günlük hazine geliri (küçük devletler için en az 5).
    func chronicleGold(days: Int, revenue: Double) -> Int {
        let raw = Double(days) * max(5, revenue)
        return Int((raw / 5).rounded()) * 5
    }

    func averageStability(_ snapshot: ChronicleSnapshot) -> Double {
        guard !snapshot.provinces.isEmpty else { return 0 }
        return snapshot.provinces.reduce(0) { $0 + stability(in: $1.id) } / Double(snapshot.provinces.count)
    }

    func buildingLevels(_ snapshot: ChronicleSnapshot, kind: EconomicBuilding?) -> Int {
        let cityLevels = snapshot.cities.reduce(0) { total, city in
            let levels = state.cityBuildings?[city] ?? [:]
            return total + (kind.map { levels[$0] ?? 0 } ?? levels.values.reduce(0, +))
        }
        let provinceLevels = snapshot.provinces.reduce(0) { total, province in
            let levels = state.buildings?[province.id] ?? [:]
            return total + (kind.map { levels[$0] ?? 0 } ?? levels.values.reduce(0, +))
        }
        return cityLevels + provinceLevels
    }

    func friendCount(_ owner: String) -> Int {
        state.treasuries.keys.filter { other in
            guard other != owner, let relation = relation(between: owner, and: other) else { return false }
            return !relation.atWar && relation.score >= ChronicleRules.friendScore
        }.count
    }

    func exists(_ owner: String) -> Bool {
        state.treasuries[owner] != nil && (state.owners.values.contains(owner)
            || (state.cityOwners ?? [:]).values.contains(owner))
    }

    // MARK: - Koşullar

    struct Requirement: Equatable {
        let text: String
        let done: Bool
        var progress: Double? = nil
    }

    /// Koşulun maddeleri: hedef panelindeki işaret listesi ve olayların uygunluğu aynı hesaptan gelir.
    func requirements(_ condition: ChronicleCondition, snapshot: ChronicleSnapshot) -> [Requirement] {
        let owner = snapshot.owner
        let gold = state.treasuries[owner]?.gold ?? 0
        let adopted = adoptedReforms(owner)
        var list: [Requirement] = []
        func ratio(_ value: Double, _ target: Double) -> Double { target <= 0 ? 1 : min(1, max(0, value / target)) }
        func cityName(_ id: String) -> String { HistoricalCityAtlas.citiesByID[id]?.name ?? id }
        func provinceName(_ key: String) -> String {
            theater.provinceIDsByKey[key].flatMap { territoryName(in: $0) } ?? key
        }

        if let owners = condition.owners { list.append(.init(text: "Devlet", done: owners.contains(owner))) }
        if let minDay = condition.minDay {
            let left = minDay - state.day
            list.append(.init(text: left > 0 ? "\(minDay). güne kadar dayan (kalan \(left) gün)" : "Süre doldu",
                              done: left <= 0, progress: ratio(Double(state.day), Double(minDay))))
        }
        if let maxDay = condition.maxDay { list.append(.init(text: "\(maxDay). günden önce", done: state.day <= maxDay)) }
        if let atWar = condition.atWar {
            let war = state.wars.contains { $0.first == owner || $0.second == owner }
            list.append(.init(text: atWar ? "Savaşta ol" : "Barış içinde ol", done: war == atWar))
        }
        for other in condition.atWarWith ?? [] {
            list.append(.init(text: "\(ownerName(other)) ile savaşta", done: hostile(owner, other)))
        }
        for key in condition.provinces ?? [] {
            let id = theater.provinceIDsByKey[key]
            list.append(.init(text: "\(provinceName(key)) elinde", done: id.map { state.owners[$0] == owner } ?? false))
        }
        for city in condition.cities ?? [] {
            list.append(.init(text: "\(cityName(city)) elinde", done: cityOwner(city) == owner))
        }
        for city in condition.notCities ?? [] {
            list.append(.init(text: "\(cityName(city)) başkasının elinde", done: cityOwner(city) != owner))
        }
        for city in condition.lostCities ?? [] {
            let holder = cityOwner(city)
            list.append(.init(text: "\(cityName(city)) düştü", done: holder != nil && holder != owner))
        }
        if let days = condition.minGoldDays {
            let target = Double(chronicleGold(days: days, revenue: snapshot.revenue))
            list.append(.init(text: "Hazinede \(CampaignOpening.amount(target)) altın (\(CampaignOpening.amount(gold)))",
                              done: gold >= target, progress: ratio(gold, target)))
        }
        if let days = condition.maxGoldDays {
            let limit = Double(chronicleGold(days: days, revenue: snapshot.revenue))
            list.append(.init(text: "Hazine dar", done: gold <= limit))
        }
        for id in condition.reforms ?? [] {
            list.append(.init(text: "\(reform(id)?.name ?? id) yürürlükte", done: adopted.contains(id)))
        }
        for id in condition.notReforms ?? [] {
            list.append(.init(text: "\(reform(id)?.name ?? id) yok", done: !adopted.contains(id)))
        }
        if let count = condition.minReforms {
            list.append(.init(text: "\(count) ıslahat (\(adopted.count)/\(count))", done: adopted.count >= count,
                              progress: ratio(Double(adopted.count), Double(count))))
        }
        for (key, count) in (condition.branchReforms ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard let branch = Reform.Branch(rawValue: key) else { continue }
            let have = adopted.filter { reform($0)?.branch == branch }.count
            list.append(.init(text: "\(branch.title) daldan \(count) ıslahat (\(have)/\(count))", done: have >= count,
                              progress: ratio(Double(have), Double(count))))
        }
        if let count = condition.minRegiments {
            let have = regimentCount(owner)
            list.append(.init(text: "\(count) alay (\(have)/\(count))", done: have >= count,
                              progress: ratio(Double(have), Double(count))))
        }
        if let count = condition.minFleets {
            let have = (state.fleets ?? [:]).values.filter { $0.owner == owner }.count
            list.append(.init(text: "\(count) savaş gemisi (\(have)/\(count))", done: have >= count,
                              progress: ratio(Double(have), Double(count))))
        }
        for (key, count) in (condition.buildings ?? [:]).sorted(by: { $0.key < $1.key }) {
            let kind = EconomicBuilding(rawValue: key)
            guard kind != nil || key == "any" else { continue }
            let have = buildingLevels(snapshot, kind: kind)
            let name = kind?.name(in: theater.era) ?? "bina"
            list.append(.init(text: "Toplam \(count) seviye \(name) (\(have)/\(count))", done: have >= count,
                              progress: ratio(Double(have), Double(count))))
        }
        if let target = condition.minStability {
            let average = averageStability(snapshot)
            list.append(.init(text: "Ortalama asayiş \(target) (\(Int(average.rounded())))", done: average >= Double(target),
                              progress: ratio(average, Double(target))))
        }
        if let unrest = condition.unrest {
            let found = snapshot.provinces.contains { stability(in: $0.id) < Double(StabilityRules.incomeThreshold) }
            list.append(.init(text: unrest ? "Huzursuz vilayet var" : "Huzursuz vilayet yok", done: found == unrest))
        }
        if let revolt = condition.revolt {
            let found = snapshot.provinces.contains { inRevolt($0.id) }
            list.append(.init(text: revolt ? "İsyan var" : "Hiçbir vilayette isyan yok", done: found == revolt))
        }
        for rule in condition.relations ?? [] {
            let score = relation(between: owner, and: rule.owner)?.score
            let ok = score.map { value in
                (rule.min.map { value >= $0 } ?? true) && (rule.max.map { value <= $0 } ?? true)
            } ?? false
            let goal = rule.min.map { "+\($0)" } ?? rule.max.map { "en çok \($0)" } ?? ""
            let current = score.map { $0 > 0 ? "+\($0)" : "\($0)" } ?? "—"
            list.append(.init(text: "\(ownerName(rule.owner)) ile ilişki \(goal) (\(current))", done: ok,
                              progress: rule.min.map { ratio(Double(max(0, score ?? 0)), Double(max(1, $0))) }))
        }
        if let count = condition.minFriends {
            let have = friendCount(owner)
            list.append(.init(text: "\(count) devletle ilişki +\(ChronicleRules.friendScore) (\(have)/\(count))", done: have >= count,
                              progress: ratio(Double(have), Double(count))))
        }
        if let count = condition.minCities {
            list.append(.init(text: "\(count) şehir yönet (\(snapshot.cities.count)/\(count))", done: snapshot.cities.count >= count,
                              progress: ratio(Double(snapshot.cities.count), Double(count))))
        }
        if let count = condition.conquests {
            list.append(.init(text: "\(count) şehir fethet (\(snapshot.conquests)/\(count))", done: snapshot.conquests >= count,
                              progress: ratio(Double(snapshot.conquests), Double(count))))
        }
        return list
    }

    func satisfies(_ condition: ChronicleCondition?, snapshot: ChronicleSnapshot) -> Bool {
        guard let condition else { return true }
        return requirements(condition, snapshot: snapshot).allSatisfy(\.done)
    }

    // MARK: - Olay bağlamı

    private func neighbors(of owner: String, snapshot: ChronicleSnapshot) -> [String] {
        var found = Set<String>()
        for province in snapshot.provinces {
            for link in theater.links[province.id] ?? [] {
                if let other = state.owners[link], other != owner { found.insert(other) }
            }
        }
        return found.sorted()
    }

    private func pick<T>(_ items: [T], _ owner: String, salt: Int) -> T? {
        guard !items.isEmpty else { return nil }
        return items[StateAI.roll(owner, day: state.day, salt: salt) % items.count]
    }

    /// Olayın vilayet ve ülke bağlamı; bulunamazsa olay çıkmaz.
    func chronicleBinding(_ event: ChronicleEvent, snapshot: ChronicleSnapshot) -> (province: Int?, partner: String?)? {
        let owner = snapshot.owner
        var province: Int?
        if let rule = event.province {
            let land = snapshot.provinces.map(\.id)
            switch rule {
            case "any": province = pick(land, owner, salt: 31)
            case "unrest":
                province = land.filter { stability(in: $0) < Double(StabilityRules.incomeThreshold) }
                    .min { stability(in: $0) < stability(in: $1) }
            case "revolt": province = land.first { inRevolt($0) }
            case "richest": province = land.max { regionalRevenue(in: $0).treasury < regionalRevenue(in: $1).treasury }
            default:
                if rule.hasPrefix("key:"), let id = theater.provinceIDsByKey[String(rule.dropFirst(4))],
                   state.owners[id] == owner { province = id }
            }
            guard province != nil else { return nil }
        }
        var partner: String?
        if let rule = event.partner {
            let peaceful: (String) -> Bool = { !self.hostile(owner, $0) }
            switch rule {
            case "enemy":
                let enemies = state.wars.compactMap { war -> String? in
                    war.first == owner ? war.second : war.second == owner ? war.first : nil
                }.filter(exists).sorted()
                partner = enemies.max { held(by: $0).count < held(by: $1).count }
            case "neighbor":
                partner = pick(neighbors(of: owner, snapshot: snapshot).filter(peaceful).filter(exists), owner, salt: 37)
            case "rival":
                partner = pick(neighbors(of: owner, snapshot: snapshot).filter(peaceful).filter(exists).filter {
                    (relation(between: owner, and: $0)?.score ?? 0) <= 0
                }, owner, salt: 41)
            case "friend":
                partner = pick(state.treasuries.keys.sorted().filter { other in
                    other != owner && exists(other) && peaceful(other)
                        && (relation(between: owner, and: other)?.score ?? 0) >= 40
                }, owner, salt: 43)
            default:
                if rule.hasPrefix("holder:") {
                    partner = cityOwner(String(rule.dropFirst(7))).flatMap { $0 == owner ? nil : $0 }
                } else if rule != owner, exists(rule) {
                    partner = rule
                }
            }
            guard partner != nil else { return nil }
        }
        return (province, partner)
    }

    /// {vilayet}, {vilayet:de}, {ülke:den} gibi yer tutucuları doldurur.
    func chronicleText(_ text: String, province: Int?, partner: String?) -> String {
        var result = text
        let names: [(String, String?)] = [("vilayet", province.flatMap { territoryName(in: $0) }),
                                          ("ülke", partner.map(ownerName))]
        for (token, name) in names {
            guard let name else { continue }
            for suffix in ["de", "den", "e", "i", "in"] {
                result = result.replacingOccurrences(of: "{\(token):\(suffix)}", with: TurkishSuffix.apply(name, suffix))
            }
            result = result.replacingOccurrences(of: "{\(token)}", with: name)
        }
        return result
    }

    // MARK: - Etkiler

    struct EffectLine: Equatable, Hashable {
        let text: String
        let good: Bool
    }

    func effectLines(_ effects: ChronicleEffects, province: Int?, partner: String?, revenue: Double) -> [EffectLine] {
        var lines: [EffectLine] = []
        if let days = effects.goldDays, days != 0 {
            let amount = chronicleGold(days: days, revenue: revenue)
            lines.append(.init(text: "\(amount > 0 ? "+" : "−")\(CampaignOpening.amount(Double(abs(amount)))) altın", good: amount > 0))
        }
        if let points = effects.stability, points != 0 {
            let name = province.flatMap { territoryName(in: $0) } ?? "Vilayet"
            lines.append(.init(text: "\(name) asayişi \(points > 0 ? "+" : "−")\(abs(points))", good: points > 0))
        }
        if let points = effects.stabilityAll, points != 0 {
            lines.append(.init(text: "Bütün vilayetlerde asayiş \(points > 0 ? "+" : "−")\(abs(points))", good: points > 0))
        }
        if let change = effects.relation, change != 0, let partner {
            lines.append(.init(text: "\(ownerName(partner)) ile ilişki \(change > 0 ? "+" : "−")\(abs(change))", good: change > 0))
        }
        for (other, change) in (effects.relations ?? [:]).sorted(by: { $0.key < $1.key }) where change != 0 && exists(other) {
            lines.append(.init(text: "\(ownerName(other)) ile ilişki \(change > 0 ? "+" : "−")\(abs(change))", good: change > 0))
        }
        for modifier in effects.modifiers ?? [] where modifier.percent != 0 {
            lines.append(.init(text: "\(modifier.effect.format(modifier.percent)) · \(modifier.days) gün",
                               good: modifier.effect.isGood(modifier.percent)))
        }
        if let prestige = effects.prestige, prestige != 0 {
            lines.append(.init(text: "Prestij \(prestige > 0 ? "+" : "−")\(abs(prestige))", good: prestige > 0))
        }
        return lines
    }

    func chronicleChoiceIssue(_ choice: ChronicleEvent.Choice, revenue: Double) -> String? {
        guard let days = choice.effects.goldDays, days < 0 else { return nil }
        let cost = Double(-chronicleGold(days: days, revenue: revenue))
        let gold = state.treasuries[state.player]?.gold ?? 0
        return gold >= cost ? nil : "Hazinede \(CampaignOpening.amount(cost)) altın yok."
    }

    private mutating func shiftStability(_ province: Int, by points: Int, owner: String) {
        guard points != 0, state.owners[province] == owner else { return }
        var record = state.stability?[province] ?? ProvinceStability(value: stability(in: province), owner: owner)
        record.value = min(100, max(0, record.value + Double(points)))
        if state.stability == nil { state.stability = [:] }
        state.stability?[province] = record
    }

    private mutating func apply(_ effects: ChronicleEffects, source: String, province: Int?, partner: String?,
                                revenue: Double, prestige defaultPrestige: Int = 0) {
        guard var chronicle = state.chronicle else { return }
        let owner = chronicle.owner
        if let days = effects.goldDays, days != 0 {
            _ = adjustGold(for: owner, by: Double(chronicleGold(days: days, revenue: revenue)), title: "Devlet kararı")
        }
        if let points = effects.stability, let province { shiftStability(province, by: points, owner: owner) }
        if let points = effects.stabilityAll {
            for province in held(by: owner) { shiftStability(province.id, by: points, owner: owner) }
        }
        var changes = effects.relations ?? [:]
        if let change = effects.relation, let partner { changes[partner, default: 0] += change }
        for (other, change) in changes.sorted(by: { $0.key < $1.key }) where change != 0 && other != owner && exists(other) {
            recordRelationChange(CountryPair(owner, other), id: "chronicle:\(source):\(state.day)", reason: .decision, delta: change)
        }
        for modifier in effects.modifiers ?? [] where modifier.percent != 0 && modifier.days > 0 {
            chronicle.modifiers.append(.init(effect: modifier.effect.rawValue, percent: modifier.percent,
                                             until: state.day + modifier.days, source: source))
        }
        chronicle.prestige += effects.prestige ?? defaultPrestige
        state.chronicle = chronicle
    }

    /// Süreli ferman etkilerinin toplamı (yüzde ya da asayiş puanı); ıslahat çarpanına eklenir.
    func chronicleModifier(_ effect: Reform.Effect, for owner: String) -> Int {
        guard let chronicle = state.chronicle, chronicle.owner == owner else { return 0 }
        return chronicle.modifiers.reduce(0) { total, item in
            item.effect == effect.rawValue && item.until >= state.day ? total + item.percent : total
        }
    }

    // MARK: - Günlük akış

    /// Serbest oyunda her gün: süresi biten etkileri siler, hedefleri tamamlar, dönem sonunu ve yeni meseleyi denetler.
    mutating func advanceChronicle() {
        let player = state.player
        guard state.treasuries[player] != nil else { return }
        if state.chronicle?.owner != player {
            state.chronicle = ChronicleState(owner: player, endDay: ChronicleRules.endDay(for: theater.era))
        }
        guard var chronicle = state.chronicle else { return }
        chronicle.modifiers.removeAll { $0.until < state.day }
        state.chronicle = chronicle
        let snapshot = chronicleSnapshot(player)

        // Hedefler: zincir sırasıyla; aynı gün birden çok hedef tamamlanabilir.
        for goal in goalChain(for: player) where goalStatus(goal) == .active {
            guard satisfies(goal.when, snapshot: snapshot) else { continue }
            let today = state.day
            state.chronicle?.goals[goal.id] = today
            apply(goal.reward, source: goal.id, province: nil, partner: nil, revenue: snapshot.revenue, prestige: 10)
            let reward = effectLines(goal.reward, province: nil, partner: nil, revenue: snapshot.revenue)
                .map(\.text).joined(separator: " · ")
            let entry = ChronicleState.Entry(day: state.day, title: goal.title, detail: reward, goal: true)
            state.chronicle?.entries.append(entry)
        }

        if state.chronicle?.outcome == nil {
            if snapshot.provinces.isEmpty && snapshot.cities.isEmpty {
                state.chronicle?.outcome = .fallen
                state.chronicle?.pending = nil
            } else if state.day >= chronicle.endDay {
                state.chronicle?.outcome = .completed
                state.chronicle?.pending = nil
            }
        }

        guard let current = state.chronicle, current.pending == nil, current.outcome == nil || current.concluded,
              state.day >= ChronicleRules.firstEventDay,
              state.day - current.lastEventDay >= ChronicleRules.eventGap else { return }
        // Uzun sessizlikte olasılık büyür: 30 günden sonra her 20 günde bir kat daha.
        let pressure = 1 + Double(max(0, state.day - current.lastEventDay - ChronicleRules.quietDays)) / 20
        for event in ChronicleCatalog.events where event.era == theater.era {
            if let fired = current.fired[event.id] {
                guard let gap = event.repeatAfter, state.day - fired >= gap else { continue }
            }
            let threshold = event.chance / 30 * 100 * pressure
            guard Double(Self.chronicleRoll(player, day: state.day, event: event.id)) < threshold,
                  satisfies(event.when, snapshot: snapshot),
                  let binding = chronicleBinding(event, snapshot: snapshot) else { continue }
            let today = state.day
            state.chronicle?.pending = .init(id: event.id, day: today, province: binding.province, partner: binding.partner)
            state.chronicle?.fired[event.id] = today
            state.chronicle?.lastEventDay = today
            return
        }
    }

    /// 0…9999 arası belirlenimci zar: aynı kayıt aynı günde aynı olayı üretir.
    static func chronicleRoll(_ owner: String, day: Int, event: String) -> Int {
        let value = (owner + "|\(day)|" + event).utf8.reduce(UInt64(14_695_981_039_346_656_037)) {
            ($0 ^ UInt64($1)) &* 1_099_511_628_211
        }
        return Int((value >> 11) % 10_000)
    }

    /// Bekleyen meseleye karar verir; sonuç metnini döndürür.
    @discardableResult
    mutating func resolveChronicle(choice choiceID: String) -> String? {
        guard let pending = state.chronicle?.pending, let event = chronicleEvent(pending.id),
              let choice = event.choices.first(where: { $0.id == choiceID }) else { return nil }
        let snapshot = chronicleSnapshot(state.player)
        guard chronicleChoiceIssue(choice, revenue: snapshot.revenue) == nil else { return nil }
        state.chronicle?.pending = nil
        apply(choice.effects, source: event.id, province: pending.province, partner: pending.partner, revenue: snapshot.revenue)
        let result = chronicleText(choice.result, province: pending.province, partner: pending.partner)
        let entry = ChronicleState.Entry(day: state.day,
                                         title: chronicleText(event.title, province: pending.province, partner: pending.partner),
                                         detail: "\(choice.title). \(result)", goal: false)
        state.chronicle?.entries.append(entry)
        if let entries = state.chronicle?.entries, entries.count > 80 {
            let kept = Array(entries.suffix(80))
            state.chronicle?.entries = kept
        }
        return result
    }

    mutating func concludeChronicle() {
        guard state.chronicle?.outcome != nil else { return }
        state.chronicle?.concluded = true
    }

    // MARK: - Puan

    struct ChronicleScore: Equatable, Identifiable {
        let owner: String
        let provinces: Int
        let cities: Int
        let reforms: Int
        let buildings: Int
        let regiments: Int
        let gold: Double
        let prestige: Int

        var id: String { owner }
        var treasuryPoints: Int { min(150, Int(gold / 100)) }
        var power: Int { provinces * 10 + cities * 3 + reforms * 6 + buildings * 2 + regiments * 2 + treasuryPoints }
        var total: Int { power + prestige }
    }

    /// Bütün devletlerin puanı tek geçişte; en güçlüden en zayıfa.
    func chronicleStandings() -> [ChronicleScore] {
        var cities: [String: Int] = [:]
        for province in theater.territories.keys {
            for city in theater.cities(in: province) {
                if let owner = cityOwner(city.id) { cities[owner, default: 0] += 1 }
            }
        }
        var buildings: [String: Int] = [:]
        for (city, levels) in state.cityBuildings ?? [:] {
            if let owner = cityOwner(city) { buildings[owner, default: 0] += levels.values.reduce(0, +) }
        }
        for (province, levels) in state.buildings ?? [:] {
            if let owner = state.owners[province] { buildings[owner, default: 0] += levels.values.reduce(0, +) }
        }
        var provinces: [String: Int] = [:]
        for owner in state.owners.values { provinces[owner, default: 0] += 1 }
        var regiments: [String: Int] = [:]
        for army in state.armies.values { regiments[army.owner, default: 0] += army.regiments.count }
        let prestigeOwner = state.chronicle?.owner
        return state.treasuries.keys.compactMap { owner -> ChronicleScore? in
            guard (provinces[owner] ?? 0) + (cities[owner] ?? 0) > 0 else { return nil }
            return ChronicleScore(owner: owner, provinces: provinces[owner] ?? 0, cities: cities[owner] ?? 0,
                                  reforms: adoptedReforms(owner).count, buildings: buildings[owner] ?? 0,
                                  regiments: regiments[owner] ?? 0, gold: state.treasuries[owner]?.gold ?? 0,
                                  prestige: owner == prestigeOwner ? state.chronicle?.prestige ?? 0 : 0)
        }.sorted { ($0.total, $1.owner) > ($1.total, $0.owner) }
    }

    static func chronicleTitle(rank: Int?, fallen: Bool) -> String {
        if fallen { return "Tarihe Karışan Devlet" }
        switch rank ?? .max {
        case 1: return "Cihan Devleti"
        case 2...3: return "Büyük Güç"
        case 4...8: return "Saygın Devlet"
        case 9...20: return "Bölgesel Güç"
        default: return "Ayakta Kalan Devlet"
        }
    }
}
