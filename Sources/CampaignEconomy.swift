import Foundation

struct CampaignEconomy: Decodable {
    struct Specialty: Decodable {
        let building: EconomicBuilding
        let constructionPercent: Int
        let incomePercent: Int

        var isValid: Bool { (1...100).contains(constructionPercent) && (100...500).contains(incomePercent) }

        func duration(for baseDays: Int) -> Int {
            (baseDays * constructionPercent + 99) / 100
        }
    }

    struct Remittance: Decodable {
        let owner: String
        let treasuryPercent: Int
        let nameAfterConquest: String?

        var isValid: Bool { !owner.isEmpty && (0..<100).contains(treasuryPercent) }
    }

    struct Region: Decodable {
        let name: String
        let specialty: Specialty?
        let remittance: Remittance?

        var isValid: Bool {
            !name.isEmpty && (specialty?.isValid ?? true) && (remittance?.isValid ?? true)
        }
    }

    let regions: [String: Region]
    let finance: Finance?

    var isValid: Bool {
        regions.allSatisfy { !$0.key.isEmpty && $0.value.isValid } && (finance?.isValid ?? true)
    }

    struct Finance: Decodable {
        // Route terms are gameplay balance values. Signed terms are copied into the save.
        struct Route: Codable {
            struct Terms: Codable {
                let offerID: String
                let openingGold: Double
                let tariff: Double
                let partnerPercent: Int
                let minimumRelation: Int

                var isValid: Bool {
                    !offerID.isEmpty && (0...1_000).contains(openingGold) && (0...100).contains(tariff)
                        && (0...100).contains(partnerPercent) && CountryRelation.range.contains(minimumRelation)
                }
            }

            let id: String
            let title: String
            let province: String
            let partnerProvince: String
            let owner: String
            let partner: String
            let firstPaymentOffset: Int
            let duration: Int
            let building: EconomicBuilding
            let customsPerLevel: Double
            let terms: [Terms]

            var isValid: Bool {
                !id.isEmpty && !title.isEmpty && province != partnerProvince && owner != partner
                    && (1...30).contains(firstPaymentOffset) && (1...90).contains(duration)
                    && (0...25).contains(customsPerLevel) && !terms.isEmpty && terms.allSatisfy(\.isValid)
            }
        }

        struct Indemnity: Decodable {
            let installmentGold: Double
            let installments: Int
            let interval: Int

            var isValid: Bool {
                (1...100).contains(installmentGold) && (1...6).contains(installments) && (1...10).contains(interval)
            }
        }

        let routes: [Route]
        let debtRetryDays: Int
        let indemnity: Indemnity

        func offer(_ id: String) -> (Route, Route.Terms)? {
            for route in routes {
                if let terms = route.terms.first(where: { $0.offerID == id }) { return (route, terms) }
            }
            return nil
        }

        var isValid: Bool {
            let offers = routes.flatMap(\.terms).map(\.offerID)
            return (1...15).contains(debtRetryDays) && indemnity.isValid
                && Set(routes.map(\.id)).count == routes.count && routes.allSatisfy(\.isValid)
                && Set(offers).count == offers.count
        }
    }
}

struct RegionalRevenue {
    let produced: Double
    let treasury: Double

    var retained: Double { produced - treasury }
}
