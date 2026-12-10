import Foundation

extension CampaignDefinition.Event {
    struct Conditions: Decodable {
        struct PriorChoice: Decodable {
            let event: String
            let choice: String
        }

        struct Ownership: Decodable {
            let province: String
            let owner: String
        }

        struct Diplomacy: Decodable {
            enum Status: String, Decodable {
                case agreement, accepted, refused
            }

            let owner: String
            let status: Status?
            let atWar: Bool?
            let maximumScore: Int?

            func matches(_ run: CampaignRun, using engine: MilitaryEngine) -> Bool {
                guard let relation = engine.relation(between: engine.state.player, and: owner),
                      atWar.map({ $0 == relation.atWar }) ?? true,
                      maximumScore.map({ relation.score <= $0 }) ?? true else { return false }
                guard let status else { return true }
                let reply = run.progress.diplomaticDispatches?[owner]?.reply
                switch status {
                case .agreement:
                    return run.hasStandingAgreement(with: owner, using: engine)
                case .accepted:
                    return reply?.reviewed == true && reply?.result == .accepted
                case .refused:
                    return reply?.reviewed == true && reply?.result == .refused
                }
            }
        }

        let previousChoices: [PriorChoice]?
        let ownership: [Ownership]?
        let diplomacy: [Diplomacy]?

        func matches(_ run: CampaignRun, using engine: MilitaryEngine) -> Bool {
            (previousChoices ?? []).allSatisfy { run.progress.choices[$0.event] == $0.choice }
                && (ownership ?? []).allSatisfy { condition in
                    guard let province = engine.theater.territory(withKey: condition.province) else { return false }
                    return engine.state.owners[province.id] == condition.owner
                }
                && (diplomacy ?? []).allSatisfy { $0.matches(run, using: engine) }
        }
    }

    // A legacy day is a mandatory calendar event. A window is evaluated on simulation days.
    var firstDay: Int { day ?? earliestDay ?? 0 }
    var isConditional: Bool { day == nil }
}

extension CampaignDefinition {
    func validateReferences(in theater: MilitaryTheater) throws {
        let owners = Set(theater.territories.values.map(\.owner))
        func owner(_ key: String) throws {
            guard owners.contains(key) else { throw invalidReference("Taraf · \(key)") }
        }
        func province(_ key: String) throws {
            guard theater.territory(withKey: key) != nil else { throw invalidReference("Bölge · \(key)") }
        }
        func conditions(_ conditions: Event.Conditions?) throws {
            for rule in conditions?.ownership ?? [] {
                try province(rule.province)
                try owner(rule.owner)
            }
            for rule in conditions?.diplomacy ?? [] { try owner(rule.owner) }
        }

        try owner(start.player)
        if let opening {
            try province(opening.investment.province)
            try province(opening.preparation.province)
            try owner(opening.diplomacy.partner)
        }
        for neighbor in diplomacy?.neighbors ?? [] {
            try owner(neighbor.owner)
            try neighbor.watchedProvinces.forEach(province)
        }
        try (finale?.protectedProvinces ?? []).forEach(province)
        for (key, region) in economy?.regions ?? [:] {
            try province(key)
            if let remittance = region.remittance { try owner(remittance.owner) }
        }
        for route in economy?.finance?.routes ?? [] {
            try owner(route.owner)
            try owner(route.partner)
            try province(route.province)
            try province(route.partnerProvince)
            guard theater.territory(withKey: route.province)?.owner == route.owner,
                  theater.territory(withKey: route.partnerProvince)?.owner == route.partner else {
                throw invalidReference(route.title)
            }
        }
        for event in events {
            try conditions(event.conditions)
            for choice in event.choices {
                try conditions(choice.conditions)
                if let recruitment = choice.recruitment { try province(recruitment.province) }
                if let goodwill = choice.goodwill { try owner(goodwill.owner) }
                try (choice.nonAggressionUntilDeadline ?? []).forEach(owner)
            }
        }
    }

    private func invalidReference(_ description: String) -> NSError {
        NSError(domain: "OttomanMap.Campaign", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Geçersiz kampanya başvurusu · \(description)"])
    }

    var validEvents: Bool {
        let ids = events.map(\.id)
        guard Set(ids).count == ids.count else { return false }
        let byID = Dictionary(uniqueKeysWithValues: events.map { ($0.id, $0) })
        let unlockIDs = events.flatMap(\.choices).flatMap { $0.unlocks ?? [] }
        let offers = events.flatMap(\.choices).compactMap(\.offerID)
        guard Set(offers).count == offers.count else { return false }
        let finance = economy?.finance
        if let finance {
            guard start.scenario == .historical, finance.routes.allSatisfy({ $0.owner == start.player }),
                  Set(offers) == Set(finance.routes.flatMap(\.terms).map(\.offerID)) else { return false }
        }
        let neighbors = Set(diplomacy?.neighbors.map(\.owner) ?? [])
        let sourceIDs = Set(historicalSources?.map(\.id) ?? [])
        guard sourceIDs.count == (historicalSources?.count ?? 0),
              (historicalSources ?? []).allSatisfy({ !$0.id.isEmpty && !$0.title.isEmpty
                  && $0.url.scheme == "https" && $0.url.host != nil }) else { return false }

        var dependencies: [String: Set<String>] = [:]
        func valid(_ conditions: Event.Conditions?, for event: Event) -> Bool {
            for prior in conditions?.previousChoices ?? [] {
                guard let source = byID[prior.event], source.firstDay <= (event.day ?? event.latestDay ?? deadlineDay - 1),
                      source.choices.contains(where: { $0.id == prior.choice }) else { return false }
                dependencies[event.id, default: []].insert(prior.event)
            }
            return (conditions?.diplomacy ?? []).allSatisfy { rule in
                rule.owner != start.player && (rule.status == nil || neighbors.contains(rule.owner))
                    && (rule.status != nil || rule.atWar != nil || rule.maximumScore != nil)
                    && (rule.maximumScore.map(CountryRelation.range.contains) ?? true)
            }
        }

        for event in events {
            let lastDay = event.latestDay ?? deadlineDay - 1
            guard !event.id.isEmpty, (1..<deadlineDay).contains(event.firstDay),
                  (event.firstDay..<deadlineDay).contains(lastDay), !event.choices.isEmpty,
                  Set(event.choices.map(\.id)).count == event.choices.count,
                  (event.sourceIDs ?? []).allSatisfy(sourceIDs.contains),
                  valid(event.conditions, for: event),
                  event.isConditional
                    ? event.earliestDay != nil && (event.requiresUnlock != true || unlockIDs.contains(event.id))
                    : event.earliestDay == nil && event.latestDay == nil && event.conditions == nil
                        && event.requiresUnlock != true else { return false }
            for choice in event.choices {
                guard !choice.id.isEmpty, (-1_000_000...1_000_000).contains(choice.goldChange),
                      valid(choice.conditions, for: event),
                      (choice.offerID.map { !$0.isEmpty } ?? true),
                      (finance == nil || choice.offerID == nil || (choice.goldChange == 0 && choice.recruitment == nil
                          && choice.laterPayment == nil)),
                      (choice.latestDay.map { (event.firstDay...(event.isConditional ? lastDay : event.firstDay)).contains($0) } ?? true),
                      (choice.recruitment.map { $0.regiment.era == start.scenario } ?? true),
                      (choice.goodwill.map { $0.owner != start.player && CountryRelation.range.contains($0.change) } ?? true),
                      (choice.nonAggressionUntilDeadline.map {
                          !$0.isEmpty && Set($0).count == $0.count && $0.allSatisfy { $0 != start.player && neighbors.contains($0) }
                      } ?? true),
                      (choice.laterPayment.map {
                          $0.day > (choice.latestDay ?? (event.isConditional ? lastDay : event.firstDay))
                              && $0.day <= (finance == nil ? deadlineDay : 1_000_000)
                              && (-1_000_000...1_000_000).contains($0.goldChange)
                              && (finance == nil || (choice.goldChange > 0 && -$0.goldChange >= choice.goldChange))
                      } ?? true) else { return false }
                for targetID in choice.unlocks ?? [] {
                    guard let target = byID[targetID], target.requiresUnlock == true,
                          event.firstDay <= (target.latestDay ?? deadlineDay - 1) else { return false }
                    dependencies[targetID, default: []].insert(event.id)
                }
            }
        }

        // A cycle can never be satisfied by a first decision.
        var checked: Set<String> = []
        var visiting: Set<String> = []
        func acyclic(_ id: String) -> Bool {
            if checked.contains(id) { return true }
            guard visiting.insert(id).inserted,
                  (dependencies[id] ?? []).allSatisfy(acyclic) else { return false }
            visiting.remove(id)
            checked.insert(id)
            return true
        }
        return ids.allSatisfy(acyclic)
    }
}
