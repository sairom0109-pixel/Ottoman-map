import Foundation

/// Her binanın kendi kimliği var; seçim stratejiye bağlıdır, tek bir "en iyi sıra" yoktur:
/// - Vergi Dairesi: hızlı ve ucuz gelir.
/// - Ticaret Hanı: barışta ve dost komşularla büyür, savaşta yarıya iner.
/// - Atölye: yüksek gelir; o şehirde kurulan alayları ucuzlatır.
/// - Kışla: gelir getirmez; ülkenin alay sınırını yükseltir.
/// 2. ve 3. seviyeler azalan getirili: yatırımı şehirlere yaymak, tek şehre yığmaktan iyidir.
enum EconomicBuilding: String, CaseIterable, Codable, Identifiable {
    case tax, trade, production, barracks

    var id: String { rawValue }
    static let maximumLevel = 3
    /// Her seviyenin taban gelire oranı (1., 2., 3. seviye).
    static let levelYield: [Double] = [1, 0.85, 0.7]
    /// Kışla seviyesi başına alay sınırı.
    static let regimentsPerBarracks = 2
    /// Atölye seviyesi başına o şehirdeki alay bedeli indirimi (yüzde).
    static let workshopRecruitDiscount = 10
    /// Ticaret Hanı: savaştaki çarpan, dost komşu başına ek ve üst sınır.
    static let tradeWarFactor = 0.5
    static let tradeFriendBonus = 0.10
    static let tradeFriendCap = 3
    static let tradeFriendScore = 30

    func name(in era: MapScenario) -> String {
        switch (self, era) {
        case (.tax, .historical): "Vergi Dairesi"
        case (.trade, .historical): "Ticaret Hanı"
        case (.production, .historical): "Atölye"
        case (.barracks, .historical): "Kışla"
        case (.tax, .modern): "Gelir İdaresi"
        case (.trade, .modern): "Ticaret Merkezi"
        case (.production, .modern): "Fabrika"
        case (.barracks, .modern): "Askerî Üs"
        }
    }

    var icon: String {
        switch self {
        case .tax: "building.columns"
        case .trade: "cart"
        case .production: "gearshape.2"
        case .barracks: "shield.checkered"
        }
    }

    /// 1. seviyenin günlük geliri.
    var incomePerLevel: Double {
        switch self {
        case .tax: 2
        case .trade: 3
        case .production: 4.5
        case .barracks: 0
        }
    }

    /// Bu seviyeye kadar toplam gelir çarpanı (0 → 0; 1 → 1; 2 → 1,85; 3 → 2,55).
    static func cumulativeYield(_ level: Int) -> Double {
        levelYield.prefix(max(0, min(maximumLevel, level))).reduce(0, +)
    }

    /// Bir sonraki seviyenin ek gelir çarpanı.
    static func marginalYield(atLevel level: Int) -> Double {
        (0..<maximumLevel).contains(level) ? levelYield[level] : 0
    }

    /// Bina panelinde gelirin yanında gösterilen özel etki.
    func perk(level: Int, in era: MapScenario) -> String? {
        switch self {
        case .tax: nil
        // "\u{2060}" (kelime birleştirici): "+%10" satır sonunda bölünmesin.
        case .trade: "Savaşta gelir yarıya iner. İlişkisi +\u{2060}\(Self.tradeFriendScore) ve üstü her komşu +\u{2060}%\u{2060}\(Int(Self.tradeFriendBonus * 100)) (en çok +\u{2060}%\u{2060}\(Int(Self.tradeFriendBonus * 100) * Self.tradeFriendCap))."
        case .production: level > 0
            ? "Bu şehirde kurulan alaylar %\(level * Self.workshopRecruitDiscount) ucuz."
            : "Seviye başına bu şehirde kurulan alaylar %\(Self.workshopRecruitDiscount) ucuzlar."
        case .barracks: level > 0
            ? "Alay sınırı +\(level * Self.regimentsPerBarracks). Gelir getirmez."
            : "Seviye başına alay sınırı +\(Self.regimentsPerBarracks). Gelir getirmez."
        }
    }

    func constructionDays(currentLevel: Int) -> Int {
        let base: Int
        switch self {
        case .tax: base = 8
        case .trade: base = 14
        case .production: base = 24
        case .barracks: base = 12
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
