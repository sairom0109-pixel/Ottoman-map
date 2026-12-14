import Foundation

enum EconomicBuilding: String, CaseIterable, Codable, Identifiable {
    case tax, trade, production

    var id: String { rawValue }
    static let maximumLevel = 3

    func name(in era: MapScenario) -> String {
        switch (self, era) {
        case (.tax, .historical): "Vergi Dairesi"
        case (.trade, .historical): "Ticaret Hanı"
        case (.production, .historical): "Atölye"
        case (.tax, .modern): "Gelir İdaresi"
        case (.trade, .modern): "Ticaret Merkezi"
        case (.production, .modern): "Fabrika"
        }
    }

    var icon: String {
        switch self {
        case .tax: "building.columns"
        case .trade: "cart"
        case .production: "gearshape.2"
        }
    }

    var incomePerLevel: Double {
        switch self {
        case .tax: 2
        case .trade: 3
        case .production: 4.5
        }
    }

    func constructionDays(currentLevel: Int) -> Int {
        let base: Int
        switch self {
        case .tax: base = 8
        case .trade: base = 14
        case .production: base = 24
        }
        return base + base * currentLevel / 2
    }

    func cost(currentLevel: Int) -> Int {
        Self.cost(forDays: constructionDays(currentLevel: currentLevel))
    }

    static func cost(forDays days: Int) -> Int {
        days * 10
    }
}


struct ConstructionProject: Codable, Equatable {
    var remainingDays: Int
    let scheduledDays: Int?

    let paidGold: Int?

    init(remainingDays: Int, scheduledDays: Int? = nil, paidGold: Int? = nil) {
        self.remainingDays = remainingDays
        self.scheduledDays = scheduledDays
        self.paidGold = paidGold
    }
}

struct ConstructionEstimate {
    let duration: Int
    let localDailyGain: Double
    let treasuryDailyGain: Double

    var cost: Int { EconomicBuilding.cost(forDays: duration) }
    var paybackDays: Int? {
        guard treasuryDailyGain > 0 else { return nil }
        // Revenue is collected at the start of a day, before projects complete.
        return duration + Int(ceil(Double(cost) / treasuryDailyGain))
    }
}

extension MilitaryTheater {
    /// Şehir sistemi her iki dönemde de etkin (1877: tarihî şehir bölgeleri, 2026: iller).
    var usesCities: Bool { hasCities }

    func province(forCity id: String) -> Int? {
        guard HistoricalCityAtlas.era(ofCity: id) == era, let city = HistoricalCityAtlas.citiesByID[id],
              let province = provinceIDsByKey[city.province], territories[province] != nil else { return nil }
        return province
    }

    func cities(in province: Int) -> [HistoricalCityAtlas.City] {
        guard territories[province] != nil,
              let key = provinceKeys[province] else { return [] }
        let cities = HistoricalCityAtlas.citiesByProvince[key] ?? []
        return cities.first.map { HistoricalCityAtlas.era(ofCity: $0.id) == era } == true ? cities : []
    }

    func defaultCity(in province: Int) -> String? {
        guard let center = territories[province]?.center else { return nil }
        return cities(in: province).min { left, right in
            let a = left.selectionPoint, b = right.selectionPoint
            return (hypot(a.x - center.x, a.y - center.y), left.id)
                < (hypot(b.x - center.x, b.y - center.y), right.id)
        }?.id
    }
}

struct ConstructionInvestment: Identifiable {
    struct ID: Hashable {
        let province: Int
        let cityID: String?
        let building: EconomicBuilding
    }

    let province: Int
    let cityID: String?
    let building: EconomicBuilding
    let place: String
    let project: ConstructionProject
    let pauseReason: String?

    var id: ID { ID(province: province, cityID: cityID, building: building) }
    var status: String {
        let state = pauseReason.map { "Duraklatıldı · \($0)" } ?? "Yapım sürüyor"
        return "\(state) · \(project.remainingDays) gün kaldı"
    }
}
