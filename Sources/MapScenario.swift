import AppKit

enum MapScenario: String, CaseIterable, Codable {
    case modern, historical

    var title: String { self == .modern ? "Günümüz (2026)" : "1877" }

    func startDate(calendar: Calendar) -> Date {
        let now = calendar.dateComponents([.month, .day], from: Date())
        let components = self == .modern
            ? DateComponents(year: 2026, month: now.month, day: now.day)
            : DateComponents(year: 1877, month: 1, day: 1)
        return calendar.date(from: components) ?? .distantPast
    }
}

struct ScenarioTerritory: Equatable {
    let name: String
    let owner: String
    let color: NSColor
    let economy: EconomyReadout
    let troops: Int?
    let detail: String?
    /// Kartın üstünde hükümdarı ve bayrağı gösterilecek güç (1877'de).
    var ruler: String? = nil
    /// Dünya ekonomileri arasındaki yeri (oyundaki günlük üretime göre).
    var standing: EconomicStanding? = nil
}

struct EconomicStanding: Equatable {
    let daily: Double
    let rank: Int
    let total: Int
    /// En büyük ekonomiye oranı (0…1), çubuk göstergesi için.
    let share: Double
}

struct EconomyReadout: Equatable {
    struct Metric: Equatable {
        let label: String
        let value: String
    }

    let metrics: [Metric]
    let source: String?
}

struct ModernEconomy: Decodable {
    struct Record: Decodable {
        let gdpBillions: Double
        let perCapitaUSD: Double?
    }

    let year: Int
    let source: String
    let economies: [String: Record]

    func record(for region: Region) -> Record? {
        guard let code = region.code, code != "AUS" || region.name == "Australia" else { return nil }
        return economies[code]
    }
}

struct HistoricalMap {
    struct Economy: Decodable {
        let tax: Int
        let trade: Int
        let costs: Int
        let fiscal: String
    }

    struct Power: Decodable {
        let id: String
        let name: String
        let color: String
        let atlasColor: String?
        let capital: String?
        let economy: Economy?
    }

    struct Source: Decodable {
        let powers: [Power]
        let regionalEconomies: [String: Economy]?
    }

    private let powers: [String: Power]
    private let regionalEconomies: [String: Economy]
    private let modern: ModernEconomy?
    private static let turkish = Locale(identifier: "tr_TR")
    static let empty = HistoricalMap(source: .init(powers: [], regionalEconomies: nil))

    func powerName(_ id: String) -> String? { powers[id]?.name }

    init(source: Source, modern: ModernEconomy? = nil) {
        powers = Dictionary(uniqueKeysWithValues: source.powers.map { ($0.id, $0) })
        regionalEconomies = source.regionalEconomies ?? [:]
        self.modern = modern
    }

    func modernTerritory(for region: Region) -> ScenarioTerritory {
        let name = region.labelName ?? region.name
        return ScenarioTerritory(name: name, owner: region.ownerId.map { "#\($0)" } ?? name,
                                 color: MapArtwork.countryColor(region.color, id: region.id),
                                 economy: modernReadout(for: region), troops: nil, detail: nil)
    }

    func historicalTerritory(for area: HistoricalAtlas.Area) -> ScenarioTerritory {
        let power = powers[area.power]
        let detail = area.status.map { "\(area.capital) · \($0)" } ?? "Merkez · \(area.capital)"
        return ScenarioTerritory(name: area.name, owner: power?.name ?? "Tarihsel eşleme yok",
                                 color: MapArtwork.atlasColor(power?.atlasColor).map(MapArtwork.atlasTone) ?? MapArtwork.countryColor(power?.color ?? "#555e60", id: 0),
                                 economy: historicalReadout(for: area, power: power), troops: nil, detail: detail)
    }

    func capital(for power: String) -> String? { powers[power]?.capital }

    private func historicalReadout(for area: HistoricalAtlas.Area, power: Power?) -> EconomyReadout {
        let regional = regionalEconomies[area.id]
        guard let values = regional ?? power?.economy else {
            return EconomyReadout(metrics: [.init(label: "EKONOMİ", value: "Veri yok")], source: nil)
        }
        let net = values.tax + values.trade - values.costs
        let balance = net > 0 ? "+\(net)" : "\(net)"
        return EconomyReadout(metrics: [
            .init(label: "VERGİ", value: "\(values.tax)"),
            .init(label: "TİCARET", value: "\(values.trade)"),
            .init(label: "NET DENGE", value: balance),
            .init(label: "MALİ DURUM", value: values.fiscal),
        ], source: regional == nil ? "Yönetim · Senaryo puanı / tur" : "Bölge · Senaryo puanı / tur")
    }

    private func modernReadout(for region: Region) -> EconomyReadout {
        if let record = modern?.record(for: region) {
            return EconomyReadout(metrics: [
                .init(label: "GSYH", value: Self.dollars(record.gdpBillions * 1_000_000_000)),
                .init(label: "KİŞİ BAŞI GSYH", value: record.perCapitaUSD.map(Self.dollars) ?? "Veri yok"),
            ], source: modern?.source)
        }
        if let value = region.economy, value > 0, let year = region.economyYear {
            return EconomyReadout(metrics: [
                .init(label: "GSYH", value: Self.dollars(value * 1_000_000)),
            ], source: "Son harita verisi · \(year)")
        }
        return EconomyReadout(metrics: [.init(label: "GSYH", value: "Veri yok")], source: nil)
    }

    private static func dollars(_ value: Double) -> String {
        let (factor, suffix): (Double, String)
        switch value {
        case 1_000_000_000_000...: (factor, suffix) = (1_000_000_000_000, " tr $")
        case 1_000_000_000...: (factor, suffix) = (1_000_000_000, " mlr $")
        case 1_000_000...: (factor, suffix) = (1_000_000, " mn $")
        case 1_000...: (factor, suffix) = (1_000, " bin $")
        default: (factor, suffix) = (1, " $")
        }
        return (value / factor).formatted(.number.precision(.fractionLength(0...2)).locale(turkish)) + suffix
    }
}
