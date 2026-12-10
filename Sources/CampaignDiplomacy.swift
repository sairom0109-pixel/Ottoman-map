import Foundation

struct CampaignDiplomacy: Decodable {
    struct Neighbor: Decodable {
        enum Priority: String, Decodable {
            case borderStability, tradeInfluence

            var title: String {
                switch self {
                case .borderStability: "Sınır istikrarı"
                case .tradeInfluence: "Ticaret yolları ve Balkan nüfuzu"
                }
            }
        }

        let owner: String
        let priority: Priority
        let replyDay: Int?
        let watchedProvinces: [String]
        let counterOfferGold: Int?
        let refusalAtOrBelow: Int?
        let acceptsEnvoyAtOrAbove: Int?
    }

    struct Dispatch: Codable, Equatable {
        enum Result: String, Codable {
            case accepted, counterOffer, refused

            var title: String {
                switch self {
                case .accepted: "Kabul"
                case .counterOffer: "Karşı teklif"
                case .refused: "Ret"
                }
            }
        }

        enum Reason: String, Codable {
            case war, noTerritory, rumeliRecruitment, localRecruitment, borderOrders, investment, envoy, calmBorder, strainedRelations

            var text: String {
                switch self {
                case .war: "Aramızdaki savaş yüzünden görüşme ilerlemedi."
                case .noTerritory: "Muhatabın haritada yönettiği bir bölge kalmadı."
                case .rumeliRecruitment: "Rumeli’de yeni bir alay kurulması sınır görüşmelerini zorlaştırdı."
                case .localRecruitment: "Sınırdaki yeni alay görüşmeleri zorlaştırdı."
                case .borderOrders: "Sınır bölgesindeki birlik hareketliliği görüşmeleri zorlaştırdı."
                case .investment: "Açıkladığınız gelir yatırımı görüşmeler için zemin oluşturdu."
                case .envoy: "Heyetiniz ticaret gündemiyle geldi. Sınır bölgesinde hareketlilik görülmedi."
                case .calmBorder: "Sınırdaki sakinlik görüşmelere alan açtı."
                case .strainedRelations: "İkili ilişkilerdeki gerilim görüşmeleri zorlaştırdı."
                }
            }
        }

        enum PlayerDecision: String, Codable {
            case accepted, declined
        }

        struct Reply: Codable, Equatable {
            let result: Result
            let reason: Reason
            var gold: Double = 0
            var offerGold: Int?
            var decision: PlayerDecision?
            var reviewed = false
        }

        let dueDay: Int
        var reply: Reply?
    }

    let neighbors: [Neighbor]

    func isValid(opening: CampaignOpening, deadline: Int, player: String) -> Bool {
        Set(neighbors.map(\.owner)).count == neighbors.count
            && neighbors.contains { $0.owner == opening.diplomacy.partner }
            && neighbors.allSatisfy { neighbor in
                let day = replyDay(for: neighbor, opening: opening)
                return !neighbor.owner.isEmpty && neighbor.owner != player && (1..<deadline).contains(day)
                    && (neighbor.counterOfferGold.map { (1...1_000_000).contains($0) } ?? true)
                    && (neighbor.refusalAtOrBelow.map(CountryRelation.range.contains) ?? true)
                    && (neighbor.acceptsEnvoyAtOrAbove.map(CountryRelation.range.contains) ?? true)
            }
    }

    private func replyDay(for neighbor: Neighbor, opening: CampaignOpening) -> Int {
        neighbor.owner == opening.diplomacy.partner ? opening.diplomacy.replyDay : neighbor.replyDay ?? 0
    }

    func schedule(opening: CampaignOpening) -> [String: Dispatch] {
        Dictionary(uniqueKeysWithValues: neighbors.map {
            ($0.owner, Dispatch(dueDay: replyDay(for: $0, opening: opening)))
        })
    }

    func reply(from neighbor: Neighbor, path: CampaignOpening.Path, opening: CampaignOpening,
               using engine: inout MilitaryEngine) -> Dispatch.Reply {
        let player = engine.state.player
        if engine.hostile(player, neighbor.owner) { return .init(result: .refused, reason: .war) }
        if !engine.state.owners.values.contains(neighbor.owner) { return .init(result: .refused, reason: .noTerritory) }
        let score = engine.relation(between: player, and: neighbor.owner)?.score ?? 0
        if let limit = neighbor.refusalAtOrBelow, score <= limit {
            return .init(result: .refused, reason: .strainedRelations)
        }

        // The declared preparation path is observable. Private march orders
        // do not influence another power's diplomatic reply.
        let concern: Dispatch.Reason? = if path == .preparation && neighbor.watchedProvinces.contains(opening.preparation.province) {
            opening.preparation.province == "osmanli-rumeli" ? .rumeliRecruitment : .localRecruitment
        } else {
            nil
        }

        switch neighbor.priority {
        case .borderStability:
            if let concern { return .init(result: .refused, reason: concern) }
            engine.addGoodwill(4, toward: neighbor.owner, eventID: "campaign-dispatch")
            return .init(result: .accepted, reason: path == .investment ? .investment : .calmBorder)
        case .tradeInfluence:
            let sentEnvoy = path == .diplomacy && neighbor.owner == opening.diplomacy.partner
            let envoyWelcome = score >= (neighbor.acceptsEnvoyAtOrAbove ?? CountryRelation.range.lowerBound)
            if sentEnvoy && envoyWelcome && concern == nil {
                engine.addGoodwill(6, toward: neighbor.owner, eventID: "campaign-dispatch")
                return .init(result: .accepted, reason: .envoy,
                             gold: Self.grant(opening.diplomacy.tradeGold, using: &engine))
            }
            let reason = concern ?? (sentEnvoy && !envoyWelcome ? .strainedRelations
                : path == .investment ? .investment : .calmBorder)
            if let offer = neighbor.counterOfferGold {
                return .init(result: .counterOffer, reason: reason, offerGold: offer)
            }
            return .init(result: .refused, reason: reason)
        }
    }

    static func grant(_ gold: Int, using engine: inout MilitaryEngine) -> Double {
        let player = engine.state.player
        let before = engine.state.treasuries[player]?.gold ?? 0
        engine.postCampaignGold(Double(gold), title: "Diplomatik ödeme")
        return (engine.state.treasuries[player]?.gold ?? before) - before
    }
}

extension CampaignRun {
    func reservesDiplomacy(_ pair: CountryPair) -> Bool {
        guard definition.start.scenario == .historical else { return false }
        let powers: Set<String> = ["ottoman", "serbia", "russia", "austria-hungary"]
        if powers.contains(pair.first) && powers.contains(pair.second) { return true }
        let player = definition.start.player
        let other = pair.first == player ? pair.second : pair.second == player ? pair.first : nil
        guard let other else { return false }
        return definition.diplomacy?.neighbors.contains { $0.owner == other } == true
            || definition.opening?.diplomacy.partner == other
            || definition.events.contains { event in
                event.conditions?.diplomacy?.contains { $0.owner == other } == true
                    || event.choices.contains { choice in
                        choice.goodwill?.owner == other || choice.conditions?.diplomacy?.contains { $0.owner == other } == true
                    }
            }
    }
}


extension CampaignDefinition {
    func pledgedPartners(in progress: CampaignProgress) -> Set<String> {
        var partners = Set((progress.diplomaticDispatches ?? [:]).compactMap { owner, dispatch in
            dispatch.reply?.decision == .accepted ? owner : nil
        })
        for event in events {
            guard let id = progress.choices[event.id],
                  let choice = event.choices.first(where: { $0.id == id }) else { continue }
            partners.formUnion(choice.nonAggressionUntilDeadline ?? [])
        }
        return partners
    }
}
