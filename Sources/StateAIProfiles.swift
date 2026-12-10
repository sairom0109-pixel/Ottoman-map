import Foundation

extension StateAI {
    struct Profile: Decodable, Equatable {
        let building: EconomicBuilding?
        let reserveBonus: Int
        let defenseBonus: Int
        let tradeThreshold: Int
        let warThreshold: Int

        static let standard = Self(building: nil, reserveBonus: 0, defenseBonus: 0,
                                   tradeThreshold: 12, warThreshold: -60)

        // These are gameplay balances. IDs are scoped to the 1877 theater.
        private static let historical: [String: Self] = {
            guard let url = Bundle.module.url(forResource: "ai_profiles_1877", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let values = try? JSONDecoder().decode([String: Self].self, from: data) else { return [:] }
            return values.filter {
                (0...20).contains($0.value.reserveBonus) && (0...20).contains($0.value.defenseBonus)
                    && (0...60).contains($0.value.tradeThreshold) && (-90 ... -40).contains($0.value.warThreshold)
            }
        }()

        static func forOwner(_ owner: String, era: MapScenario) -> Self {
            era == .historical ? historical[owner] ?? standard : standard
        }
    }

    static func scheduled(_ owner: String, day: Int, first: Int, interval: Int, distributed: Bool) -> Bool {
        let phase = distributed
            ? owner.utf8.reduce(0) { ($0 * 31 + Int($1)) % interval }
            : 0
        return day >= first + phase && (day - first - phase).isMultiple(of: interval)
    }
}
