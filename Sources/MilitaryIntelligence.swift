import Foundation

enum IntelligenceSource: String, Codable {
    case contact = "Doğrudan temas"
    case scouting = "Keşif"
}

struct ArmyObservation: Codable, Identifiable, Equatable {
    let id: Int
    let owner: String
    let province: Int
    let day: Int
    let strength: Int
    let source: IntelligenceSource
}

struct ProvinceObservation: Codable {
    let day: Int
    let source: IntelligenceSource
}

struct CountryIntelligence: Codable {
    var armies: [Int: ArmyObservation] = [:]
    var provinces: [Int: ProvinceObservation] = [:]
}

struct ScoutOrder: Codable {
    let owner: String
    let origin: Int
    let target: Int
    let due: Int
}

