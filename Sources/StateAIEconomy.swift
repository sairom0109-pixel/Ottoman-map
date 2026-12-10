import Foundation

extension StateAI.Policy {
    // Balance values for both eras. The engine supplies local construction and
    // force costs. Every review may commit one order and starts with a save option.
    static let economy = Self(interval: 7, usesFullObservation: false) { view in
        let profile = StateAI.Profile.forOwner(view.owner, era: view.era)
        let budget = view.budget
        let provinceCount = view.ownProvinces.count
        let threatened = !view.contacts.isEmpty || view.wars.contains { $0.first == view.owner || $0.second == view.owner }
        let permanentBalance = budget.centerShare - budget.upkeep
        let sustainableBalance = min(permanentBalance, budget.operatingBalance)
        let minimumReserve = min(120, 18 + 6 * Double(provinceCount) + Double(profile.reserveBonus))
        let horizon = Double(budget.reviewInterval)
        let cashFloor = minimumReserve + horizon * max(budget.upkeep, -sustainableBalance) + budget.nearTermObligations
        let available = view.treasury.gold - cashFloor
        var candidates: [StateAI.Candidate] = [.init(score: 0, order: .save)]
        guard available > 0 else { return candidates }

        let ongoingProjects = view.localEconomies.values.reduce(0) { $0 + $1.activeProjects }
        if ongoingProjects < max(1, provinceCount / 4) {
            for province in view.ownProvinces {
                guard let local = view.localEconomies[province], !local.workPaused, local.activeProjects == 0 else { continue }
                for building in EconomicBuilding.allCases {
                    guard (local.completedBuildings[building] ?? 0) < EconomicBuilding.maximumLevel,
                          let estimate = local.estimates[building], let payback = estimate.paybackDays else { continue }
                    // A cash-negative country needs enough runway up to the first collection.
                    let extraRunway = Double(max(0, estimate.duration + 1 - budget.reviewInterval)) * max(0, -sustainableBalance)
                    guard Double(estimate.cost) + extraRunway <= available,
                          sustainableBalance + estimate.treasuryDailyGain > 0 else { continue }
                    let gainWeight = available >= 2.5 * Double(estimate.cost) + 300 ? 19.0 : 10.0
                    let preference = profile.building == building ? 8 : 0
                    let score = 50 + Int(gainWeight * estimate.treasuryDailyGain) - estimate.duration
                        - payback / 2 - estimate.cost / 20 + preference
                    if score > 0 { candidates.append(.init(score: score, order: .construct(building, province: province))) }
                }
            }
        }

        // Recurring regional revenue has to cover the army, even after a trade
        // concession expires. Reinforcement uses the current regiment footprint.
        guard sustainableBalance >= 0 else { return candidates }
        let minimumReinforcement = threatened ? max(40, 75 - 4 * profile.defenseBonus) : 75
        for quote in budget.reinforcements {
            guard quote.gold <= available, quote.soldiers >= minimumReinforcement,
                  let army = view.armies.first(where: { $0.id == quote.army }),
                  view.localEconomies[army.province]?.workPaused == false else { continue }
            let score = (threatened ? 130 + profile.defenseBonus : 16) + min(20, quote.soldiers / 20)
            candidates.append(.init(score: score, order: .reinforce(army: quote.army)))
        }

        let regimentCount = budget.regimentCapacityUsed
        let target = min(budget.regimentLimit, 1 + (provinceCount + 2) / 3 + (threatened ? 1 : 0))
        let kind = budget.recruitKind
        let extraUpkeep = kind.stats.upkeep
        if regimentCount < target, sustainableBalance >= extraUpkeep + 0.5 {
            if view.era == .historical {
                guard budget.trainingCount == 0 else { return candidates }
                let hasReachableFront = !budget.recruitmentTravel.isEmpty
                for quote in budget.cityRecruitment where quote.issue == nil {
                    guard Double(quote.gold) + horizon * extraUpkeep <= available else { continue }
                    let travel = budget.recruitmentTravel[quote.province]
                    if hasReachableFront && travel == nil { continue }
                    let readiness = quote.trainingDays + (travel ?? 0)
                    let score = threatened ? 140 + profile.defenseBonus - 4 * readiness - quote.gold / 5
                        : 36 - readiness - quote.gold / 3
                    candidates.append(.init(score: score, order: .recruit(kind, province: quote.province, cityID: quote.cityID)))
                }
                return candidates
            }
            for province in view.ownProvinces where view.localEconomies[province]?.workPaused == false {
                guard let quote = budget.recruitment[province], quote.issue == nil,
                      Double(quote.gold) + horizon * extraUpkeep <= available else { continue }
                let garrison = view.armies.contains { $0.province == province && $0.movement == nil }
                let score = (threatened ? 100 + profile.defenseBonus : 12) + (garrison ? 1 : 0)
                candidates.append(.init(score: score, order: .recruit(kind, province: province)))
            }
        }
        return candidates
    }
}
