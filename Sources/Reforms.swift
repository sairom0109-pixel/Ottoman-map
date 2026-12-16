import Foundation

/// 1877 ıslahatları: hazinenin birikmiş altınını kalıcı kazanca çeviren karar ağacı.
/// Bedel devletin günlük gelirine göre ölçeklenir; böylece küçük ve büyük devlet aynı kararla karşılaşır.
struct Reform: Decodable, Identifiable, Equatable {
    enum Branch: String, Decodable, CaseIterable {
        case military, economy, administration

        var title: String {
            switch self {
            case .military: "Askerî"
            case .economy: "İktisadi"
            case .administration: "İdari"
            }
        }

        var icon: String {
            switch self {
            case .military: "shield.lefthalf.filled"
            case .economy: "chart.line.uptrend.xyaxis"
            case .administration: "building.columns"
            }
        }
    }

    enum Effect: String, CaseIterable {
        case income, upkeep, recruitGold, constructionDays, attack, defense, stability

        var title: String {
            switch self {
            case .income: "Gelir"
            case .upkeep: "Ordu bakımı"
            case .recruitGold: "Alay bedeli"
            case .constructionDays: "İnşaat süresi"
            case .attack: "Saldırı"
            case .defense: "Savunma"
            case .stability: "Asayiş"
            }
        }

        /// Asayiş puanla, diğerleri yüzdeyle ölçülür.
        func format(_ value: Int) -> String {
            let sign = value > 0 ? "+" : "−"
            return self == .stability ? "\(title) \(sign)\(abs(value))" : "\(title) \(sign)%\(abs(value))"
        }

        /// Oyuncu için iyi yön: gider azalması da iyidir.
        func isGood(_ percent: Int) -> Bool {
            switch self {
            case .income, .attack, .defense, .stability: percent > 0
            case .upkeep, .recruitGold, .constructionDays: percent < 0
            }
        }
    }

    let id: String
    let branch: Branch
    let name: String
    let summary: String
    let requires: [String]
    let costDays: Int
    let minimumGold: Int
    let days: Int
    let effects: [Effect: Int]

    private enum CodingKeys: String, CodingKey {
        case id, branch, name, summary, requires, costDays, minimumGold, days, effects
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        branch = try values.decode(Branch.self, forKey: .branch)
        name = try values.decode(String.self, forKey: .name)
        summary = try values.decode(String.self, forKey: .summary)
        requires = try values.decode([String].self, forKey: .requires)
        costDays = try values.decode(Int.self, forKey: .costDays)
        minimumGold = try values.decode(Int.self, forKey: .minimumGold)
        days = try values.decode(Int.self, forKey: .days)
        let raw = try values.decode([String: Int].self, forKey: .effects)
        effects = raw.reduce(into: [:]) { result, item in
            if let effect = Effect(rawValue: item.key) { result[effect] = item.value }
        }
    }

    /// "Gelir +%5 · Ordu bakımı −%4"
    var effectLine: String {
        Effect.allCases.compactMap { effect in
            effects[effect].map { effect.format($0) }
        }.joined(separator: " · ")
    }

    static let historical: [Reform] = {
        struct File: Decodable { let reforms: [Reform] }
        guard let url = Bundle.module.url(forResource: "reforms_1877", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        let ids = Set(file.reforms.map(\.id))
        // Bilinmeyen önkoşul, sıfır süre veya bedel taşıyan kayıt ağaca girmez.
        return file.reforms.filter { reform in
            reform.days > 0 && reform.costDays > 0 && reform.minimumGold > 0
                && reform.requires.allSatisfy { ids.contains($0) && $0 != reform.id }
        }
    }()

    static let historicalByID = Dictionary(historical.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
}

struct ReformProject: Codable, Equatable {
    let id: String
    var remainingDays: Int
    let paidGold: Int
}

enum ReformStatus: Equatable {
    case adopted
    case inProgress(remainingDays: Int)
    case available
    case locked(missing: [String])
}

extension MilitaryEngine {
    var reformCatalog: [Reform] { theater.era == .historical ? Reform.historical : [] }

    func reform(_ id: String) -> Reform? {
        theater.era == .historical ? Reform.historicalByID[id] : nil
    }

    func adoptedReforms(_ owner: String) -> [String] { state.reforms?[owner] ?? [] }

    func reformProject(_ owner: String) -> ReformProject? { state.reformProjects?[owner] }

    /// Uygulanmış ıslahatların toplam etkisi, oran olarak (+0,05 = %5).
    func reformModifier(_ effect: Reform.Effect, for owner: String) -> Double {
        let adopted = state.reforms?[owner] ?? []
        // Süreli ferman etkileri (Chronicle.swift) ıslahatlarla aynı ölçüde toplanır.
        let percent = adopted.reduce(chronicleModifier(effect, for: owner)) { $0 + (reform($1)?.effects[effect] ?? 0) }
        guard percent != 0 else { return 0 }
        return Double(max(-60, min(100, percent))) / 100
    }

    /// Islahat bedelinin dayandığı günlük hazine geliri (binalar dahil, ıslahat çarpanı hariç).
    func reformRevenue(_ owner: String) -> Double {
        held(by: owner).reduce(0) { $0 + regionalRevenue(in: $1.id).treasury }
    }

    func reformCost(_ reform: Reform, for owner: String) -> Int {
        let scaled = Int((Double(reform.costDays) * reformRevenue(owner) / 10).rounded()) * 10
        return max(reform.minimumGold, scaled)
    }

    func reformStatus(_ reform: Reform, for owner: String) -> ReformStatus {
        let adopted = adoptedReforms(owner)
        if adopted.contains(reform.id) { return .adopted }
        if let project = reformProject(owner), project.id == reform.id { return .inProgress(remainingDays: project.remainingDays) }
        let missing = reform.requires.filter { !adopted.contains($0) }
        return missing.isEmpty ? .available : .locked(missing: missing)
    }

    func reformIssue(_ id: String, as actor: String? = nil, campaign: CampaignRun? = nil) -> String? {
        let owner = actor ?? state.player
        guard let reform = reform(id) else { return "Bu ıslahat bu dönemde yok." }
        if let issue = commandIssue(as: owner, spending: true, campaign: campaign) { return issue }
        switch reformStatus(reform, for: owner) {
        case .adopted: return "Bu ıslahat zaten uygulandı."
        case .inProgress: return "Bu ıslahat sürüyor."
        case .locked(let missing):
            let names = missing.compactMap { self.reform($0)?.name }.joined(separator: ", ")
            return "Önce: \(names)."
        case .available: break
        }
        if let project = reformProject(owner), let current = self.reform(project.id) {
            return "\(current.name) sürüyor. Aynı anda bir ıslahat yürür."
        }
        let cost = reformCost(reform, for: owner)
        guard (state.treasuries[owner]?.gold ?? 0) >= Double(cost) else {
            return "Hazine yetersiz. \(CampaignOpening.amount(Double(cost))) altın gerekir."
        }
        return nil
    }

    @discardableResult
    mutating func startReform(_ id: String, as actor: String? = nil, quotedCost: Int? = nil,
                              campaign: CampaignRun? = nil) -> String {
        let owner = actor ?? state.player
        if let issue = reformIssue(id, as: owner, campaign: campaign) { return issue }
        guard let reform = reform(id) else { return "Bu ıslahat bu dönemde yok." }
        let cost = reformCost(reform, for: owner)
        if let quotedCost, quotedCost != cost { return "Islahat bedeli değişti. Güncel tutarı kontrol et." }
        guard adjustGold(for: owner, by: -Double(cost), title: "\(reform.name) · Islahat gideri") else {
            return "Hazine yetersiz."
        }
        if state.reformProjects == nil { state.reformProjects = [:] }
        state.reformProjects?[owner] = ReformProject(id: reform.id, remainingDays: reform.days, paidGold: cost)
        return "\(reform.name) başladı · \(reform.days) gün."
    }

    /// Günlük ilerleme. Ülkesini kaybeden devletin projesi düşer.
    mutating func advanceReforms() {
        guard let projects = state.reformProjects, !projects.isEmpty else { return }
        let living = Set(state.owners.values)
        for owner in projects.keys.sorted() {
            guard var project = projects[owner], living.contains(owner), reform(project.id) != nil else {
                state.reformProjects?.removeValue(forKey: owner)
                continue
            }
            project.remainingDays -= 1
            if project.remainingDays <= 0 {
                if state.reforms == nil { state.reforms = [:] }
                if !(state.reforms?[owner] ?? []).contains(project.id) {
                    state.reforms?[owner, default: []].append(project.id)
                }
                state.reformProjects?.removeValue(forKey: owner)
            } else {
                state.reformProjects?[owner] = project
            }
        }
        if state.reformProjects?.isEmpty == true { state.reformProjects = nil }
    }

    /// AI: atıl kalan altını, yedek akçeyi bozmadan ıslahata yatırır. Hırslı ülke önce askerî dalı seçer.
    mutating func adoptReformIfRich(_ owner: String, account: TreasuryDay?, militarism: Int) {
        guard owner != state.player, reformProject(owner) == nil, let account,
              let gold = state.treasuries[owner]?.gold else { return }
        let reserve = 600 + 20 * account.upkeep
        let branches: [Reform.Branch] = militarism >= 65
            ? [.military, .economy, .administration]
            : [.economy, .administration, .military]
        let ordered = reformCatalog.sorted {
            (branches.firstIndex(of: $0.branch) ?? 0, $0.costDays, $0.id) < (branches.firstIndex(of: $1.branch) ?? 0, $1.costDays, $1.id)
        }
        // Dallar arasında sırayla ilerle: aynı daldan art arda iki ıslahat almadan önce diğerlerine de bak.
        // Her ülkenin kendi kararlı başlangıç dalı var; dünyadaki devletler aynı yolu izlemez.
        let offset = militarism >= 65 ? 0 : StateAI.roll(owner, day: 0, salt: 7) % branches.count
        let adoptedCount = adoptedReforms(owner).count
        let rotated = Array(ordered.filter { $0.branch == branches[(adoptedCount + offset) % branches.count] }) + ordered
        for reform in rotated where reformStatus(reform, for: owner) == .available {
            let cost = reformCost(reform, for: owner)
            guard gold >= Double(cost) + reserve else { return }
            if reformIssue(reform.id, as: owner) == nil {
                startReform(reform.id, as: owner)
                return
            }
        }
    }
}
