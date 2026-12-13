import Foundation

extension CountryRelation {
    func validDiplomacy(for pair: CountryPair, on day: Int) -> Bool {
        func valid(_ change: RelationChange) -> Bool {
            !change.id.isEmpty && change.id.count <= 300 && (0...day).contains(change.day) && (-200...200).contains(change.change)
        }
        let events = recentChanges ?? []
        return events.count <= 12 && Set(events.map(\.id)).count == events.count && events.allSatisfy(valid)
            && (lastChange.map(valid) ?? true)
            && (request.map {
                $0.sender != $0.recipient && CountryPair($0.sender, $0.recipient) == pair
                    && (0...day).contains($0.day) && $0.deadline >= day
                    && ($0.offerID.map { !$0.isEmpty && $0.count <= 160 } ?? true)
                    && ($0.kind == .trade || $0.offerID == nil)
                    && ($0.kind == .peace ? $0.peaceReason != nil : $0.peaceTerms == nil && $0.peaceReason == nil)
                    && ($0.peaceTerms.map { terms in
                        CountryPair(terms.payer, terms.recipient) == pair && terms.payer != terms.recipient
                            && (1...100).contains(terms.installmentGold) && (1...6).contains(terms.installments)
                            && (1...10).contains(terms.interval) && terms.firstDueDay <= day + 1
                    } ?? true)
            } ?? true)
            && (assurance.map { !$0.id.isEmpty && $0.id.count <= 300 && (day...day + DiplomaticRequest.assuranceDays).contains($0.until) } ?? true)
            && (campaignTruceUntil.map { (0...1_000_000).contains($0) } ?? true)
            && (armisticeUntil.map { (0...day + max(DiplomaticRequest.assuranceDays, PeaceTreaty.truceChoices.max() ?? 0)).contains($0) } ?? true)
    }
}

extension MilitaryEngine {
    mutating func recordRelationChange(_ pair: CountryPair, id: String, reason: RelationChange.Reason,
                                       delta: Int, publicBefore: Int? = nil) {
        var record = relationRecord(pair)
        var recent = record.recentChanges ?? []
        guard !recent.contains(where: { $0.id == id }) else { return }
        let war = state.wars.contains(pair)
        let before = publicBefore ?? (war ? min(-80, record.score) : record.score)
        record.score = CountryRelation.bounded(record.score + delta)
        let after = war ? min(-80, record.score) : record.score
        let event = RelationChange(id: id, day: state.day, reason: reason, change: after - before)
        recent.append(event)
        record.recentChanges = Array(recent.filter { state.day - $0.day <= CountryRelation.historyDays }.suffix(12))
        record.lastChange = event
        setRelation(record, for: pair)
    }

    var playerRequest: DiplomaticRequest? {
        state.relations?.values.compactMap(\.request)
            .filter { $0.recipient == state.player && state.day <= $0.deadline }
            .min { ($0.day, $0.id) < ($1.day, $1.id) }
    }

    private func availableTradeOffer(between sender: String, and recipient: String) -> String? {
        // Only the existing campaign finance owner can sign its route.
        guard state.finance?.owner == recipient, recipient == state.player else { return nil }
        for route in (financeRules?.routes ?? []).sorted(by: { $0.id < $1.id })
        where route.owner == recipient && route.partner == sender && state.finance?.contracts[route.id] == nil {
            if let offer = route.terms.first(where: { customsInterruption(route, terms: $0) == nil }) {
                return offer.offerID
            }
        }
        return nil
    }

    func requestCost(_ request: DiplomaticRequest) -> Double {
        if request.kind == .assurance { return Double(DiplomaticRequest.assuranceFee) }
        guard let id = request.offerID, let (_, terms) = financeRules?.offer(id) else { return 0 }
        return terms.openingGold
    }

    func requestIssue(_ request: DiplomaticRequest, as recipient: String, campaign: CampaignRun?) -> String? {
        let pair = CountryPair(request.sender, recipient)
        guard request.recipient == recipient, relationRecord(pair).request == request, state.day <= request.deadline else {
            return "Talebin yanıt süresi doldu."
        }
        if request.kind == .peace {
            guard state.wars.contains(pair) else { return "Muhatapla savaş sona erdi." }
            if request.peaceTerms != nil && peaceTermsForSigning(request) == nil {
                return "Tazminat şartları değişti. Yeni teklif gerekli."
            }
            return commandIssue(as: recipient, campaign: campaign, settlingPeace: true)
        }
        guard !state.wars.contains(pair), state.owners.values.contains(request.sender),
              state.owners.values.contains(recipient) else {
            return "Muhatapla görüşme artık yapılamıyor."
        }
        if let issue = commandIssue(as: recipient, spending: requestCost(request) > 0, campaign: campaign) { return issue }
        if let id = request.offerID {
            guard let (route, terms) = financeRules?.offer(id), route.owner == recipient, route.partner == request.sender else {
                return "Ticaret şartları artık geçerli değil."
            }
            return offerIssue(id) ?? customsInterruption(route, terms: terms)
        }
        if (state.treasuries[recipient]?.gold ?? 0) < requestCost(request) { return "Harcanabilir altın yetersiz." }
        return nil
    }

    @discardableResult
    mutating func resolveRequest(_ request: DiplomaticRequest, accepted: Bool, as recipient: String,
                                 campaign: CampaignRun?) -> Bool {
        let pair = CountryPair(request.sender, recipient)
        var relation = relationRecord(pair)
        guard request.recipient == recipient, relation.request == request, state.day <= request.deadline else { return false }
        if accepted {
            guard requestIssue(request, as: recipient, campaign: campaign) == nil else { return false }
            if request.kind == .peace { return acceptPeace(request, campaign: campaign) }
            if let id = request.offerID {
                guard signOffer(id) else { return false }
            } else if request.kind == .assurance {
                guard adjustGold(for: recipient, by: -requestCost(request), title: "Diplomatik güvence") else { return false }
                relation.assurance = .init(id: request.id, until: state.day + DiplomaticRequest.assuranceDays)
            }
        }
        relation.request = nil
        let interval = accepted && request.kind == .assurance ? CountryRelation.actionInterval : CountryRelation.requestInterval
        relation.nextActionDay = state.day + interval
        setRelation(relation, for: pair)
        let reason: RelationChange.Reason = accepted ? (request.kind == .trade ? .acceptedTrade : .acceptedAssurance) : .declined
        recordRelationChange(pair, id: "reply:\(request.id)", reason: reason, delta: accepted ? 8 : -7)
        return true
    }

    private func peaceTermsForSigning(_ request: DiplomaticRequest) -> PeaceTerms? {
        guard let quoted = request.peaceTerms, let current = peaceTerms(with: request.sender, as: request.recipient),
              quoted.payer == current.payer, quoted.recipient == current.recipient,
              quoted.installmentGold == current.installmentGold, quoted.installments == current.installments,
              quoted.interval == current.interval else { return nil }
        return current
    }

    mutating func proposePeace(from sender: String, to recipient: String, reason: StateWarPlan.Assessment) -> DiplomaticRequest? {
        let pair = CountryPair(sender, recipient)
        var record = relationRecord(pair)
        guard state.wars.contains(pair), record.request == nil, record.nextActionDay <= state.day,
              recipient != state.player || playerRequest == nil else { return nil }
        let request = DiplomaticRequest(sender: sender, recipient: recipient, day: state.day, kind: .peace, offerID: nil,
                                        peaceTerms: peaceTerms(with: recipient, as: sender), peaceReason: reason)
        record.request = request
        setRelation(record, for: pair)
        return request
    }

    private mutating func acceptPeace(_ request: DiplomaticRequest, campaign: CampaignRun?) -> Bool {
        let pair = CountryPair(request.sender, request.recipient)
        let terms = peaceTermsForSigning(request)
        guard request.peaceTerms == nil || terms != nil else { return false }
        _ = setWar(with: request.sender, declared: false, acceptedTerms: terms, as: request.recipient, campaign: campaign)
        guard !state.wars.contains(pair) else { return false }
        var relation = relationRecord(pair)
        relation.armisticeUntil = state.day + DiplomaticRequest.assuranceDays
        setRelation(relation, for: pair)
        return true
    }

    mutating func cancelRequest(_ pair: CountryPair) {
        guard var record = state.relations?[pair], record.request != nil else { return }
        record.request = nil
        record.nextActionDay = state.day + CountryRelation.requestInterval
        setRelation(record, for: pair)
    }

    private mutating func finishDiplomaticTerms() {
        for pair in (state.relations?.keys.sorted { ($0.first, $0.second) < ($1.first, $1.second) } ?? []) {
            var record = relationRecord(pair)
            let expired = record.request.flatMap { $0.deadline < state.day ? $0 : nil }
            let fulfilled = record.assurance.flatMap { $0.until < state.day ? $0 : nil }
            let history = record.recentChanges?.filter { state.day - $0.day <= CountryRelation.historyDays }
            guard expired != nil || fulfilled != nil || history?.count != record.recentChanges?.count else { continue }
            record.recentChanges = history
            if expired != nil {
                record.request = nil
                record.nextActionDay = state.day + CountryRelation.requestInterval
            }
            if fulfilled != nil {
                record.assurance = nil
                record.nextActionDay = max(record.nextActionDay, state.day + CountryRelation.actionInterval)
            }
            setRelation(record, for: pair)
            if let expired {
                recordRelationChange(pair, id: "reply:\(expired.id)", reason: .expired, delta: -4)
            }
            if let fulfilled, !fulfilled.breached, !state.wars.contains(pair),
               state.owners.values.contains(pair.first), state.owners.values.contains(pair.second) {
                recordRelationChange(pair, id: "fulfilled:\(fulfilled.id)", reason: .fulfilled, delta: 4)
            }
        }
    }

    mutating func advanceDiplomacy(campaign: CampaignRun?, proposes: Bool, distributed: Bool = false, rivalries: Bool = false) {
        finishDiplomaticTerms()
        guard proposes, state.day >= 3 else { return }
        let land = Dictionary(grouping: state.owners.keys.sorted(), by: { state.owners[$0] ?? "" })
        var acted: Set<CountryPair> = []
        for owner in land.keys.sorted() where owner != state.player
            && StateAI.scheduled(owner, day: state.day, first: 3, interval: 6, distributed: distributed) {
            let profile = StateAI.Profile.forOwner(owner, era: theater.era)
            let neighbors = Set((land[owner] ?? []).flatMap { theater.links[$0] ?? [] }.compactMap { state.owners[$0] })
            for other in neighbors.sorted() where owner != other {
                let pair = CountryPair(owner, other)
                let record = relationRecord(pair)
                guard !acted.contains(pair), !state.wars.contains(pair), record.request == nil, record.assurance == nil,
                      record.nextActionDay <= state.day, campaign?.reservesDiplomacy(pair) != true else { continue }
                let score = record.score
                // Rakipler arasında yalnız itiraz mümkün; aksi halde gerginlik sürekli silinir.
                if rivalries, StateAI.rivals(owner, other), !(-65 ... -40).contains(score) { continue }
                let contract = availableTradeOffer(between: owner, and: other)
                let kind: DiplomaticRequest.Kind? = if rivalries && StateAI.rivals(owner, other) { nil }
                    else if contract != nil || (profile.tradeThreshold...60).contains(score) { .trade }
                    else if (-39 ... -15).contains(score) { .assurance }
                    else { nil }
                if let kind {
                    guard other != state.player || playerRequest == nil else { continue }
                    let request = DiplomaticRequest(sender: owner, recipient: other, day: state.day, kind: kind, offerID: contract)
                    var next = record
                    next.request = request
                    setRelation(next, for: pair)
                    if other != state.player {
                        let willing = (kind == .trade || score >= -34)
                            && (state.treasuries[other]?.gold ?? 0) >= requestCost(request) + (kind == .assurance ? 35 : 0)
                            && requestIssue(request, as: other, campaign: campaign) == nil
                        resolveRequest(request, accepted: willing, as: other, campaign: campaign)
                    }
                } else {
                    let gesture: DiplomaticGesture
                    if (-65 ... -40).contains(score) { gesture = .protest }
                    else if (-14...11).contains(score) { gesture = .improve }
                    else { continue }
                    guard (record.lastChange?.day ?? -CountryRelation.historyDays) <= state.day - CountryRelation.historyDays,
                          let quote = diplomaticQuote(gesture, toward: other, as: owner, campaign: campaign),
                          quote.issue == nil,
                          quote.cost == 0 || (state.treasuries[owner]?.gold ?? 0) >= Double(quote.cost) + 45 else { continue }
                    _ = perform(gesture, toward: other, as: owner, campaign: campaign)
                }
                acted.insert(pair)
                break
            }
        }
    }
}
