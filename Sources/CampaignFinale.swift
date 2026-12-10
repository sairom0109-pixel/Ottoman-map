import Foundation

struct CampaignFinale: Decodable {
    struct Diplomacy: Decodable {
        let minimumGold: Double
        let tradePartner: String
        let borderPartner: String
        let ratificationEvent: String
        let ratificationChoice: String
    }

    let protectedProvinces: [String]
    let minimumBuildingLevels: Int
    let diplomacy: Diplomacy
    struct Garrison: Decodable {
        let province: String
        let locationName: String
        let minimumRegiments: Int
    }
    let garrison: Garrison?

    var domesticTitle: String { garrison.map { "\($0.locationName) savunması" } ?? "Mali toparlanma" }

    func reasons(for status: CampaignEndStatus, minimumGold: Double) -> [String] {
        if !status.lostProvinces.isEmpty { return ["Kaybedilen hedef bölgeler · " + status.lostProvinces.joined(separator: ", ")] }
        var reasons: [String] = []
        if !status.fiscalSuccess {
            if let garrison, (status.stationedRegiments ?? 0) < garrison.minimumRegiments {
                reasons.append("\(garrison.locationName) garnizonu · \(status.stationedRegiments ?? 0)/\(garrison.minimumRegiments) alay.")
            } else if garrison == nil && status.completedBuildingLevels < minimumBuildingLevels {
                reasons.append("Tamamlanan bina seviyesi · \(status.completedBuildingLevels)/\(minimumBuildingLevels).")
            }
            if status.treasury < minimumGold {
                reasons.append("\(domesticTitle) için \(CampaignOpening.amount(minimumGold - status.treasury)) altın eksik.")
            }
        }
        if !status.diplomaticSuccess {
            if !status.standingTrade { reasons.append("Viyana mutabakatı yürürlükte değil.") }
            if !status.standingBorder { reasons.append("Olumlu sınır teması eksik.") }
            if !status.ratified { reasons.append("Son fermanla mutabakat onaylanmadı.") }
            if status.treasury < diplomacy.minimumGold {
                reasons.append("Diplomatik yol için \(CampaignOpening.amount(diplomacy.minimumGold - status.treasury)) altın eksik.")
            }
        }
        return reasons
    }

    func isValid(events: [CampaignDefinition.Event], neighbors: [CampaignDiplomacy.Neighbor]) -> Bool {
        !protectedProvinces.isEmpty && Set(protectedProvinces).count == protectedProvinces.count
            && (garrison.map { protectedProvinces.contains($0.province) && $0.minimumRegiments > 0 }
                ?? (minimumBuildingLevels > 0)) && (0...1_000_000).contains(diplomacy.minimumGold)
            && diplomacy.tradePartner != diplomacy.borderPartner
            && neighbors.contains { $0.owner == diplomacy.tradePartner }
            && neighbors.contains { $0.owner == diplomacy.borderPartner }
            && events.contains { event in
                event.id == diplomacy.ratificationEvent && event.choices.contains { $0.id == diplomacy.ratificationChoice }
            }
    }

    func status(using engine: MilitaryEngine, progress: CampaignProgress, minimumGold: Double) -> CampaignEndStatus {
        let player = engine.state.player
        let treasury = engine.fiscalGold(for: player)
        let buildingLevels = engine.held(by: player).reduce(0) { sum, province in
            sum + engine.buildingLevels(in: province.id).values.reduce(0, +)
        }
        let lost = protectedProvinces.compactMap { key -> String? in
            guard let region = engine.theater.territory(withKey: key) else { return key }
            return engine.fullyControls(region.id, as: player) ? nil : region.name
        }
        let trade = progress.diplomaticDispatches?[diplomacy.tradePartner]?.reply
        let standingTrade = (trade?.result == .accepted || trade?.decision == .accepted)
            && !engine.hostile(player, diplomacy.tradePartner)
            && engine.state.owners.values.contains(diplomacy.tradePartner)
        let standingBorder = progress.diplomaticDispatches?[diplomacy.borderPartner]?.reply?.result == .accepted
            && !engine.hostile(player, diplomacy.borderPartner)
            && engine.state.owners.values.contains(diplomacy.borderPartner)
        let stationed = garrison.map { requirement in
            let province = engine.theater.territory(withKey: requirement.province)?.id
            return engine.state.armies.values.filter { $0.owner == player && $0.province == province && $0.movement == nil }
                .reduce(0) { $0 + $1.regiments.count }
        }
        let domesticReady = if let garrison { (stationed ?? 0) >= garrison.minimumRegiments }
            else { buildingLevels >= minimumBuildingLevels }
        return CampaignEndStatus(treasury: treasury, completedBuildingLevels: buildingLevels,
                                 lostProvinces: lost, standingTrade: standingTrade, standingBorder: standingBorder,
                                 ratified: progress.choices[diplomacy.ratificationEvent] == diplomacy.ratificationChoice,
                                 fiscalSuccess: lost.isEmpty && treasury >= minimumGold && domesticReady,
                                 diplomaticSuccess: lost.isEmpty && treasury >= diplomacy.minimumGold && standingTrade && standingBorder
                                     && progress.choices[diplomacy.ratificationEvent] == diplomacy.ratificationChoice,
                                 stationedRegiments: stationed)
    }
}

struct CampaignEndStatus: Codable, Equatable {
    let treasury: Double
    let completedBuildingLevels: Int
    let lostProvinces: [String]
    let standingTrade: Bool
    let standingBorder: Bool
    let ratified: Bool
    let fiscalSuccess: Bool
    let diplomaticSuccess: Bool
    let stationedRegiments: Int?

    var outcome: CampaignProgress.Outcome { fiscalSuccess || diplomaticSuccess ? .success : .failure }
}

struct CampaignFinalReport: Codable, Equatable {
    struct Finances: Codable, Equatable {
        let treasury: Double
        let spendable: Double
        let debt: Double
        let indemnityDue: Double
        let tradeIncome: Double
        let tradeNet: Double
        let interruptionDays: Int

        init(using engine: MilitaryEngine) {
            let owner = engine.state.player
            let contracts = engine.state.finance?.contracts.values.filter { $0.route.owner == owner } ?? []
            treasury = engine.treasuryGold(for: owner)
            spendable = engine.state.treasuries[owner]?.gold ?? 0
            debt = engine.outstandingDebt(for: owner)
            indemnityDue = engine.outstandingIndemnity(for: owner)
            tradeIncome = contracts.reduce(0) { $0 + $1.netRevenue }
            tradeNet = contracts.reduce(0) { $0 + $1.netAfterFee }
            interruptionDays = contracts.reduce(0) { $0 + $1.interruptionDays(asOf: engine.state.day) }
        }
    }

    struct Decision: Codable, Equatable {
        let day: Int
        let title: String
        let consequence: String
    }

    let day: Int
    let status: CampaignEndStatus
    let decisions: [Decision]
    let finances: Finances?

    var keyDecisions: [Decision] {
        decisions.count > 2 ? Array(decisions.prefix(1)) + Array(decisions.suffix(1)) : decisions
    }
}
