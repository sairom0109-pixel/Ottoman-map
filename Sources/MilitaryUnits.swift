import Foundation

enum RegimentRole: String, Codable, CaseIterable {
    case front = "Ön hat", flank = "Kanat", support = "Destek"
}

enum RegimentKind: String, Codable, CaseIterable, Identifiable {
    case regular = "Nizamiye Piyadesi", redif = "Redif Piyadesi", guardInfantry = "Muhafız Piyadesi"
    case cavalry = "Süvari Alayı", scouts = "Hafif Süvari"
    case fieldGun = "Krupp Sahra Topu", siegeGun = "Kuşatma Topu"
    case mechanized = "Mekanize Piyade", infantry = "Motorize Piyade", heavyInfantry = "Ağır Piyade"
    case armor = "Zırhlı Tugay", recon = "Zırhlı Keşif"
    case howitzer = "Obüs Bataryası", heavyArtillery = "Ağır Topçu"

    var id: Self { self }

    var era: MapScenario {
        switch self {
        case .regular, .redif, .guardInfantry, .cavalry, .scouts, .fieldGun, .siegeGun: .historical
        default: .modern
        }
    }

    struct Stats {
        let role: RegimentRole
        let attack: Double
        let defense: Double
        let range: Int
        let siege: Double
        let speed: Double
        let morale: Double
        let manpower: Int
        let gold: Int
        let upkeep: Double
    }

    var stats: Stats {
        func make(_ role: RegimentRole, _ attack: Double, _ defense: Double, _ range: Int, _ siege: Double,
                  _ speed: Double, _ morale: Double, _ manpower: Int, _ gold: Int, _ upkeep: Double) -> Stats {
            Stats(role: role, attack: attack, defense: defense, range: range, siege: siege, speed: speed,
                  morale: morale, manpower: manpower, gold: gold, upkeep: upkeep)
        }
        return switch self {
        case .regular: make(.front, 8, 9, 1, 2, 1, 82, 500, 44, 1.2)
        case .redif: make(.front, 6, 7, 1, 1, 1.05, 72, 500, 31, 0.9)
        case .guardInfantry: make(.front, 10, 13, 1, 2, 0.86, 96, 500, 64, 1.8)
        case .cavalry: make(.flank, 10, 7, 1, 1, 1.42, 86, 420, 58, 1.6)
        case .scouts: make(.flank, 7, 6, 2, 1, 1.65, 76, 360, 49, 1.3)
        case .fieldGun: make(.support, 12, 4, 3, 5, 0.81, 78, 300, 67, 1.9)
        case .siegeGun: make(.support, 11, 4, 4, 9, 0.62, 76, 320, 83, 2.3)
        case .mechanized: make(.front, 12, 14, 2, 3, 1.20, 87, 500, 75, 2.3)
        case .infantry: make(.front, 10, 11, 2, 2, 1.32, 80, 500, 57, 1.7)
        case .heavyInfantry: make(.front, 13, 17, 2, 4, 1.01, 93, 500, 91, 2.8)
        case .armor: make(.flank, 16, 12, 2, 3, 1.56, 88, 420, 96, 3.2)
        case .recon: make(.flank, 10, 8, 2, 1, 1.79, 80, 310, 66, 2)
        case .howitzer: make(.support, 16, 5, 4, 7, 0.98, 83, 290, 92, 2.9)
        case .heavyArtillery: make(.support, 18, 5, 5, 11, 0.80, 83, 340, 114, 3.6)
        }
    }
}

struct MilitaryGeneral: Identifiable, Codable {
    let id: String
    let name: String
    let attack: Double
    let defense: Double
    let siege: Double
    let speed: Double

    static func localCommander(owner: String, city: String, armyID: Int) -> Self {
        let names: [String]
        switch owner {
        case "ottoman": names = ["Mehmed Rıza", "Hasan Rauf", "İsmail Hakkı", "Ali Fuat"]
        case "serbia", "montenegro": names = ["Milan Petrović", "Nikola Jovanović", "Vuk Marković"]
        case "russia": names = ["Aleksandr Sokolov", "Nikolay Morozov", "Pavel Volkov"]
        case "germany", "austria-hungary", "swiss": names = ["Karl Bauer", "Emil Wagner", "Wilhelm Adler"]
        case "britain", "usa": names = ["Edward Hale", "Henry Collins", "Arthur Reed"]
        case "france", "belgium": names = ["Louis Moreau", "Henri Laurent", "Jules Bernard"]
        case "italy": names = ["Carlo Rossi", "Emilio Conti", "Giulio Riva"]
        case "portugal", "brazil": names = ["João Pereira", "Manuel Almeida", "António Costa"]
        case "spain", "argentina", "bolivia", "chile", "colombia", "ecuador", "mexico", "paraguay", "peru", "uruguay", "venezuela":
            names = ["Manuel Herrera", "Rafael Morales", "José Valdés"]
        case "morocco", "tunisia": names = ["Ahmad ibn Salim", "Yusuf al-Mansur", "Ali ibn Umar"]
        case "iran", "afghanistan": names = ["Mirza Karim", "Ali Reza Khan", "Abdul Rahman"]
        case "qing": names = ["Li Ming", "Zhao Wei", "Zhang Rui"]
        case "japan", "ryukyu": names = ["Kensuke Mori", "Saburō Higa", "Masao Uehara"]
        case "joseon": names = ["Kim Mun-su", "Pak Jun-ho", "Yi Seong-min"]
        case "siam": names = ["Thong In", "Bun Mi", "Si Chai"]
        case "greece": names = ["Nikolaos Dimas", "Dimitrios Laskaris", "Georgios Karras"]
        case "romania": names = ["Ion Dumitrescu", "Nicolae Stoica", "Gheorghe Popescu"]
        case "netherlands": names = ["Jan de Vries", "Hendrik van Dijk", "Willem Jansen"]
        case "denmark", "sweden-norway": names = ["Erik Lind", "Johan Berg", "Nils Holm"]
        case "hawaii": names = ["Kimo Keawe", "Keoni Mahi", "Kalei Kanoa"]
        default: names = ["\(city) Sahra Kumandanı"]
        }
        return Self(id: "city-general-\(armyID)", name: "\(names[armyID % names.count]) · \(city) #\(armyID)",
                    attack: 0.05, defense: 0.05, siege: 0.05, speed: 0.04)
    }

    static func roster(for owner: String, era: MapScenario) -> [Self] {
        let names: (String, String)
        switch (era, owner) {
        case (.historical, "ottoman"): names = ("Osman Nuri Paşa", "Ahmed Muhtar Paşa")
        case (.historical, "russia"): names = ("Mihail Skobelev", "İosif Gurko")
        case (.historical, "germany"): names = ("Helmuth von Moltke", "Albrecht von Roon")
        case (.historical, _): names = ("Sahra Kumandanı", "Müstahkem Mevki Kumandanı")
        case (.modern, _): names = ("Manevra Komutanı", "Müşterek Kuvvet Komutanı")
        }
        return [
            Self(id: "maneuver", name: names.0, attack: 0.16, defense: 0.04, siege: 0.05, speed: 0.22),
            Self(id: "field", name: names.1, attack: 0.05, defense: 0.18, siege: 0.24, speed: 0.04),
        ]
    }
}

enum MilitaryTerrain: String, Codable {
    case plains = "Ova", hills = "Engebeli", desert = "Çöl", mountains = "Dağlık"

    var width: Int {
        switch self { case .plains: 8; case .hills, .desert: 6; case .mountains: 4 }
    }
    var defense: Double {
        switch self { case .plains: 1; case .hills: 1.16; case .desert: 1.08; case .mountains: 1.32 }
    }
}

/// Game balance tables for 1877 city recruitment.
enum CityRecruitmentBalance {
    // Infantry, cavalry and artillery, in that order.
    static func adjustments(for role: RegimentRole, terrain: MilitaryTerrain) -> (goldPercent: Int, days: Int) {
        let index = role == .front ? 0 : role == .flank ? 1 : 2
        let row: [(Int, Int)]
        switch terrain {
        case .plains: row = [(0, 0), (0, 0), (0, 0)]
        case .hills: row = [(5, 0), (10, 0), (15, 1)]
        case .mountains: row = [(10, 0), (25, 1), (35, 2)]
        case .desert: row = [(15, 0), (15, 0), (25, 0)]
        }
        return row[index]
    }

    static let trainingDays: [RegimentKind: Int] = [
        .redif: 3, .regular: 5, .guardInfantry: 7, .scouts: 4,
        .cavalry: 6, .fieldGun: 7, .siegeGun: 9
    ]
}

struct RecruitmentQuote {
    let cityID: String?
    let province: Int
    let owner: String?
    let kind: RegimentKind
    let baseGold: Int
    let terrain: MilitaryTerrain?
    let usesCityTerrain: Bool
    let terrainPercent: Int
    let capacityPercent: Int
    let gold: Int
    let manpower: Int
    let trainingDays: Int
    let issue: String?
    let orderToken: Int?
}

struct RegimentTraining: Codable, Equatable {
    let cityID: String
    let owner: String
    let kind: RegimentKind
    var remainingDays: Int
    // Optional for saves made before order identity and receipt tracking.
    var id: Int?
    var province: Int?
    var paidGold: Int?
    var reservedManpower: Int?
    var totalDays: Int?
}

struct TrainingRefund: Equatable {
    let gold: Double
    let manpower: Int
}
