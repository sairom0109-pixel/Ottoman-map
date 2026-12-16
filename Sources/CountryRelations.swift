import Foundation

struct CountryRelation: Codable {
    var score: Int
    var nextActionDay: Int
    var lastChange: RelationChange?
    var recentChanges: [RelationChange]?
    var request: DiplomaticRequest?
    var assurance: DiplomaticAssurance?
    var campaignTruceUntil: Int?
    var armisticeUntil: Int?
    var supplyHoldDays: [String: Int]?
    var limitedGoals: [String: LimitedWarGoal]?
    var warPlan: StateWarPlan?
    var pastWarPlans: [StateWarPlan]?
    /// Bu savaşta işgal edilen toprak (şehir kimliği veya "p<vilayet>") → savaştan önceki sahibi.
    var occupations: [String: String]?

    static let range = -100...100
    static let actionInterval = 4
    static let requestInterval = 18
    static let historyDays = 36

    static func bounded(_ score: Int) -> Int {
        min(range.upperBound, max(range.lowerBound, score))
    }
}

struct RelationChange: Codable, Equatable {
    enum Reason: String, Codable {
        case goodwill, protest, campaign, acceptedTrade, acceptedAssurance, declined, expired
        case fulfilled, breached, war, battle, peace, rivalry, decision

        var title: String {
            switch self {
            case .goodwill: "Yakınlaşma jesti"
            case .protest: "Diplomatik itiraz"
            case .campaign: "Kampanya görüşmesi"
            case .acceptedTrade: "Ticaret görüşmesi kabul edildi"
            case .acceptedAssurance: "Güvence kabul edildi"
            case .declined: "Diplomatik talep reddedildi"
            case .expired: "Talep yanıtsız kaldı"
            case .fulfilled: "Güvence yerine getirildi"
            case .breached: "Güvence ihlal edildi"
            case .war: "Savaş ilanı"
            case .battle: "Fiilî çatışma"
            case .peace: "Barış yapıldı"
            case .rivalry: "Sınır gerginliği"
            case .decision: "Devlet kararı"
            }
        }
    }

    let id: String
    let day: Int
    let reason: Reason
    let change: Int

    var text: String {
        let sign = change > 0 ? "+" : ""
        return "\(day). gün · \(reason.title) · \(sign)\(change)"
    }
}

struct DiplomaticRequest: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case trade, assurance, peace

        var title: String {
            switch self {
            case .trade: "Ticaret görüşmesi talebi"
            case .assurance: "Güvence talebi"
            case .peace: "Barış teklifi"
            }
        }
    }

    static let responseDays = 6
    static let assuranceDays = 12
    static let assuranceFee = 12
    let sender: String
    let recipient: String
    let day: Int
    let kind: Kind
    let offerID: String?
    var peaceTerms: PeaceTerms? = nil
    var peaceReason: StateWarPlan.Assessment? = nil

    var id: String { "\(day):\(kind.rawValue):\(sender):\(recipient)" }
    var deadline: Int { day + Self.responseDays }
}

struct DiplomaticAssurance: Codable, Equatable {
    let id: String
    let until: Int
    var breached: Bool = false
}

struct RelationReadout: Equatable {
    let score: Int
    let atWar: Bool
    var lastChange: RelationChange? = nil
    var request: DiplomaticRequest? = nil

    var title: String {
        if atWar { return "Savaşta" }
        return switch score {
        case ...(-65): "Düşmanca"
        case ...(-30): "Gergin"
        case ...(-12): "Soğuk"
        case ...11: "Nötr"
        case ...64: "Olumlu"
        default: "Dostane"
        }
    }

    var text: String {
        "\(score > 0 ? "+" : "")\(score) · \(title)"
    }
}

enum DiplomaticGesture: CaseIterable, Identifiable {
    case improve, protest

    var id: Self { self }
    var title: String { self == .improve ? "İlişkiyi geliştir" : "Protesto et" }
    var adjustment: Int { self == .improve ? 12 : -12 }
}

struct DiplomaticQuote {
    let cost: Int
    let adjustment: Int
    let issue: String?
}

enum CountryRelationBaselines {
    private struct Source: Decodable {
        struct Pair: Decodable {
            let first: String
            let second: String
            let score: Int
        }

        let historical: [Pair]
        let modern: [Pair]
        let modernAllies: [String]
        let modernAllyScore: Int
    }

    private static let source: Source? = {
        guard let url = Bundle.module.url(forResource: "country_relations", withExtension: "json") else { return nil }
        return try? JSONDecoder().decode(Source.self, from: Data(contentsOf: url))
    }()

    private static let historical = scores(source?.historical ?? [])
    private static let modern = scores(source?.modern ?? [])
    private static let allies = Set(source?.modernAllies ?? [])

    static func score(for pair: CountryPair, in era: MapScenario) -> Int {
        if era == .historical { return historical[pair] ?? 0 }
        if let value = modern[pair] { return value }
        if allies.contains(pair.first), allies.contains(pair.second) {
            return CountryRelation.bounded(source?.modernAllyScore ?? 0)
        }
        return 0
    }

    private static func scores(_ entries: [Source.Pair]) -> [CountryPair: Int] {
        entries.reduce(into: [:]) { result, entry in
            result[CountryPair(entry.first, entry.second)] = CountryRelation.bounded(entry.score)
        }
    }
}
