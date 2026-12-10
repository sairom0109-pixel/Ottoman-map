import Foundation

struct CampaignDefinition: Decodable {
    static let featuredID = "crisis-1877-complete"
    static let serbiaID = "crisis-1877-serbia"

    struct Start: Decodable {
        let scenario: MapScenario
        let player: String
        let gold: Double
    }

    struct Goal: Decodable {
        let title: String
        let minimumGold: Double
    }

    struct Event: Decodable, Identifiable {
        struct Choice: Decodable, Identifiable {
            struct Payment: Decodable {
                let day: Int
                let goldChange: Double
            }

            struct Goodwill: Decodable {
                let owner: String
                let change: Int
            }

            let id: String
            let title: String
            let goldChange: Double
            let result: String
            let recruitment: CampaignOpening.Preparation?
            let laterPayment: Payment?
            let conditions: Conditions?
            let latestDay: Int?
            let unlocks: [String]?
            let offerID: String?
            let goodwill: Goodwill?
            let nonAggressionUntilDeadline: [String]?
        }

        let id: String
        let day: Int?
        let earliestDay: Int?
        let latestDay: Int?
        let conditions: Conditions?
        let requiresUnlock: Bool?
        let title: String
        let body: String
        let historicalNote: String?
        let sourceIDs: [String]?
        let choices: [Choice]
    }

    struct HistoricalSource: Decodable, Identifiable {
        let id: String
        let title: String
        let url: URL
    }

    struct Results: Decodable {
        let success: String
        let failure: String
    }

    let id: String
    let title: String
    let start: Start
    let goal: Goal
    let deadlineDay: Int
    let opening: CampaignOpening?
    let economy: CampaignEconomy?
    let diplomacy: CampaignDiplomacy?
    let finale: CampaignFinale?
    let secondsPerDay: Double?
    let historicalPrelude: String?
    let historicalSources: [HistoricalSource]?
    let events: [Event]
    let results: Results

    private var isValid: Bool {
        !id.isEmpty && !start.player.isEmpty && (0...1_000_000).contains(start.gold)
            && (0...1_000_000).contains(goal.minimumGold) && (1..<1_000_000).contains(deadlineDay)
            && (opening?.isValid(before: deadlineDay, for: start) ?? true)
            && (economy?.isValid ?? true)
            && (secondsPerDay.map { $0 >= 1 && $0.isFinite } ?? true)
            && (finale?.isValid(events: events, neighbors: diplomacy?.neighbors ?? []) ?? true)
            && (diplomacy.map { diplomacy in
                opening.map { diplomacy.isValid(opening: $0, deadline: deadlineDay, player: start.player) } == true
            } ?? true)
            && validEvents
    }

    static func load(id: String) throws -> Self {
        guard let url = Bundle.module.url(forResource: "campaigns", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let definitions = try JSONDecoder().decode([Self].self, from: Data(contentsOf: url))
        let matches = definitions.filter { $0.id == id }
        guard matches.count == 1, let definition = matches.first, definition.isValid else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return definition
    }
}

struct CampaignProgress: Codable {
    enum Outcome: String, Codable {
        case success, failure
    }

    struct EventState: Codable {
        let openedDay: Int
        var deferredThroughDay: Int?
        var resolvedDay: Int?
    }

    let id: String
    var choices: [String: String] = [:]
    var outcome: Outcome?
    var opening: CampaignOpening.Status?
    var diplomaticDispatches: [String: CampaignDiplomacy.Dispatch]?
    var finalReport: CampaignFinalReport?
    var eventStates: [String: EventState]?
}

struct CampaignRun {
    let definition: CampaignDefinition
    private(set) var progress: CampaignProgress

    init(definition: CampaignDefinition, progress: CampaignProgress? = nil) {
        self.definition = definition
        self.progress = progress ?? CampaignProgress(id: definition.id, opening: definition.opening.map { _ in .pending })
        if self.progress.diplomaticDispatches == nil, case .pending = self.progress.opening,
           let opening = definition.opening {
            self.progress.diplomaticDispatches = definition.diplomacy?.schedule(opening: opening)
        }
    }

    func isConsistent(with engine: MilitaryEngine, turn: Int) -> Bool {
        let day = engine.state.day
        return progress.id == definition.id && engine.theater.era == definition.start.scenario
            && engine.state.player == definition.start.player && turn == day + 1
            && day <= definition.deadlineDay && (day == definition.deadlineDay) == (progress.outcome != nil)
            && (definition.finale == nil || progress.outcome == nil || progress.finalReport?.day == day)
            && (progress.finalReport.map {
                $0.day == day && $0.status.outcome == progress.outcome
                    && $0.status == status(using: engine)
            } ?? true)
            && openingIsConsistent(on: day)
            && diplomacyIsConsistent(on: day)
            && eventsAreConsistent(on: day)
    }

    func needsOpening(on day: Int) -> Bool {
        if case .pending = progress.opening { return day == 0 }
        return false
    }

    var openingDecision: CampaignOpening.Decision? {
        if case let .chosen(decision) = progress.opening { return decision }
        return nil
    }

    private func openingIsConsistent(on day: Int) -> Bool {
        switch progress.opening {
        case .pending: return day == 0 && definition.opening != nil
        case .chosen(let decision):
            return definition.opening?.canRestore(decision, on: day, before: definition.deadlineDay,
                                                  usesDispatches: progress.diplomaticDispatches != nil) == true
        case nil: return true
        }
    }

    mutating func chooseOpening(_ path: CampaignOpening.Path, using engine: inout MilitaryEngine) -> Bool {
        guard needsOpening(on: engine.state.day), let opening = definition.opening,
              let decision = opening.apply(path, using: &engine,
                                           usesDispatches: progress.diplomaticDispatches != nil) else { return false }
        progress.opening = .chosen(decision)
        return true
    }

    func pendingEvent(on day: Int) -> CampaignDefinition.Event? {
        guard progress.outcome == nil else { return nil }
        // Earlier notices first. The scenario array breaks ties on the same day.
        return definition.events.filter { event in
            let state = progress.eventStates?[event.id]
            guard let opened = state?.openedDay ?? event.day else { return false }
            return opened <= day && progress.choices[event.id] == nil && state?.resolvedDay == nil
                && (state?.deferredThroughDay ?? 0) < day && day <= lastDay(of: event)
        }.min { openedDay(of: $0) < openedDay(of: $1) }
    }

    func lastDay(of event: CampaignDefinition.Event) -> Int {
        event.day ?? event.latestDay ?? definition.deadlineDay - 1
    }

    private func openedDay(of event: CampaignDefinition.Event) -> Int {
        progress.eventStates?[event.id]?.openedDay ?? event.firstDay
    }

    mutating func refreshEvents(using engine: MilitaryEngine) {
        guard progress.outcome == nil else { return }
        let day = engine.state.day
        for event in definition.events where event.isConditional {
            guard progress.eventStates?[event.id] == nil, (event.firstDay...lastDay(of: event)).contains(day),
                  event.conditions?.matches(self, using: engine) ?? true else { continue }
            if event.requiresUnlock == true {
                let unlocked = definition.events.contains { source in
                    source.choices.contains { $0.id == progress.choices[source.id] && ($0.unlocks?.contains(event.id) ?? false) }
                }
                guard unlocked else { continue }
            }
            updateEvent(event, openedOn: day) { _ in }
        }
    }

    private mutating func updateEvent(_ event: CampaignDefinition.Event, openedOn day: Int,
                                      update: (inout CampaignProgress.EventState) -> Void) {
        var state = progress.eventStates?[event.id] ?? .init(openedDay: event.day ?? day)
        update(&state)
        if progress.eventStates == nil { progress.eventStates = [:] }
        progress.eventStates?[event.id] = state
    }

    private func eventsAreConsistent(on day: Int) -> Bool {
        let states = progress.eventStates ?? [:]
        let knownIDs = Set(definition.events.map(\.id))
        guard Set(states.keys).isSubset(of: knownIDs), Set(progress.choices.keys).isSubset(of: knownIDs) else { return false }
        return definition.events.allSatisfy { event in
            let choiceID = progress.choices[event.id]
            guard let state = states[event.id] else {
                guard event.firstDay <= day, let fixedDay = event.day else { return choiceID == nil }
                if let choiceID { return event.choices.contains { $0.id == choiceID } }
                return fixedDay == day
            }
            let last = lastDay(of: event)
            guard (event.firstDay...last).contains(state.openedDay), state.openedDay <= day,
                  state.deferredThroughDay.map({ event.isConditional && (state.openedDay..<last).contains($0)
                      && $0 <= day }) ?? true else { return false }
            guard let resolved = state.resolvedDay else { return event.isConditional && choiceID == nil }
            guard (state.openedDay...last).contains(resolved), resolved <= day,
                  resolved > (state.deferredThroughDay ?? 0) else { return false }
            guard let choiceID else { return true }
            return event.choices.contains { $0.id == choiceID && resolved <= ($0.latestDay ?? last) }
        }
    }

    func blocksTime(on day: Int) -> Bool {
        needsOpening(on: day) || progress.outcome != nil || pendingEvent(on: day) != nil || unreadDispatchOwner != nil
    }

    var unreadDispatchOwner: String? {
        definition.diplomacy?.neighbors.first { neighbor in
            progress.diplomaticDispatches?[neighbor.owner]?.reply?.reviewed == false
        }?.owner
    }

    func canAcceptCounterOffer(from owner: String, using engine: MilitaryEngine) -> Bool {
        !engine.hostile(engine.state.player, owner) && engine.state.owners.values.contains(owner)
    }

    func hasStandingAgreement(with owner: String, using engine: MilitaryEngine) -> Bool {
        guard let reply = progress.diplomaticDispatches?[owner]?.reply, reply.reviewed,
              canAcceptCounterOffer(from: owner, using: engine) else { return false }
        return reply.result == .accepted || reply.decision == .accepted
    }

    mutating func reviewDispatch(from owner: String, choice: CampaignDiplomacy.Dispatch.PlayerDecision?,
                                 using engine: inout MilitaryEngine) -> Bool {
        guard unreadDispatchOwner == owner, var reply = progress.diplomaticDispatches?[owner]?.reply else { return false }
        if reply.result == .counterOffer {
            guard let choice, let gold = reply.offerGold else { return false }
            if choice == .accepted {
                guard canAcceptCounterOffer(from: owner, using: engine) else { return false }
                reply.gold = CampaignDiplomacy.grant(gold, using: &engine)
                engine.addGoodwill(8, toward: owner, eventID: "campaign-counteroffer")
            }
            reply.decision = choice
        } else if choice != nil {
            return false
        }
        reply.reviewed = true
        progress.diplomaticDispatches?[owner]?.reply = reply
        refreshEvents(using: engine)
        return true
    }

    func preventsWar(with owner: String, on day: Int) -> Bool {
        day <= definition.deadlineDay && definition.pledgedPartners(in: progress).contains(owner)
    }

    private func diplomacyIsConsistent(on day: Int) -> Bool {
        guard let dispatches = progress.diplomaticDispatches else { return true }
        guard progress.opening != nil, let neighbors = definition.diplomacy?.neighbors,
              Set(dispatches.keys) == Set(neighbors.map(\.owner)) else { return false }
        return dispatches.values.allSatisfy { dispatch in
            guard (1..<definition.deadlineDay).contains(dispatch.dueDay) else { return false }
            guard let reply = dispatch.reply else { return day < dispatch.dueDay }
            guard day >= dispatch.dueDay && (day == dispatch.dueDay || reply.reviewed),
                  (0...1_000_000).contains(reply.gold) else { return false }
            if reply.result == .counterOffer {
                guard let gold = reply.offerGold, (1...1_000_000).contains(gold),
                      reply.reviewed == (reply.decision != nil) else { return false }
                return reply.decision == .accepted ? reply.gold <= Double(gold) : reply.gold == 0
            }
            return reply.decision == nil && reply.offerGold == nil && (reply.result == .accepted || reply.gold == 0)
        }
    }

    var latestChoice: CampaignDefinition.Event.Choice? {
        guard let day = definition.events.compactMap(decisionDay).max(),
              let event = definition.events.last(where: { decisionDay(for: $0) == day }) else { return nil }
        return event.choices.first { $0.id == progress.choices[event.id] }
    }

    private func decisionDay(for event: CampaignDefinition.Event) -> Int? {
        progress.choices[event.id] == nil ? nil : progress.eventStates?[event.id]?.resolvedDay ?? event.day
    }

    private var scheduledPayments: [CampaignDefinition.Event.Choice.Payment] {
        definition.events.compactMap { event in
            event.choices.first { $0.id == progress.choices[event.id] }?.laterPayment
        }
    }

    func restoreFinance(using engine: inout MilitaryEngine) {
        guard engine.state.finance != nil, progress.outcome == nil else { return }
        // Older saves already contain advance cash. Restore only obligations still ahead.
        for event in definition.events {
            guard let choice = event.choices.first(where: { $0.id == progress.choices[event.id] }),
                  let payment = choice.laterPayment, payment.day > engine.state.day else { continue }
            engine.registerDebt(id: "\(event.id)/\(choice.id)", title: choice.title, principal: choice.goldChange,
                                repayment: -payment.goldChange, due: payment.day, advance: false)
        }
    }

    func status(using engine: MilitaryEngine) -> CampaignEndStatus? {
        definition.finale?.status(using: engine, progress: progress, minimumGold: definition.goal.minimumGold)
    }

    func choiceIssue(_ choice: CampaignDefinition.Event.Choice, in event: CampaignDefinition.Event,
                     using engine: MilitaryEngine) -> String? {
        if engine.state.day > (choice.latestDay ?? lastDay(of: event)) { return "Bu seçeneğin süresi doldu." }
        if event.conditions?.matches(self, using: engine) == false
            || choice.conditions?.matches(self, using: engine) == false {
            return "Seçeneğin bölge, erzak veya görüşme koşulları karşılanmıyor."
        }
        if let offerID = choice.offerID, definition.economy?.finance != nil,
           let issue = engine.offerIssue(offerID) { return issue }
        if let rule = definition.finale?.diplomacy, event.id == rule.ratificationEvent, choice.id == rule.ratificationChoice,
           let status = status(using: engine), !(status.standingTrade && status.standingBorder) {
            return "\(engine.ownerName(rule.tradePartner)) ile mutabakat ve \(engine.ownerName(rule.borderPartner)) ile olumlu sınır teması gerekli."
        }
        var cost = -choice.goldChange
        if let recruitment = choice.recruitment {
            guard let province = engine.theater.territory(withKey: recruitment.province) else { return "Alay bölgesi bulunamadı." }
            let quote = engine.recruitmentQuote(recruitment.regiment, in: province.id)
            if let issue = quote.issue { return issue }
            cost += Double(quote.gold)
        }
        let gold = engine.state.treasuries[engine.state.player]?.gold ?? 0
        return cost > 0 && cost > gold ? "Hazine yetersiz. \(CampaignOpening.amount(cost - gold)) altın daha gerekli." : nil
    }

    mutating func choose(_ choiceID: String, for eventID: String, using engine: inout MilitaryEngine) -> Bool {
        let day = engine.state.day
        guard unreadDispatchOwner == nil, !needsOpening(on: day), let event = pendingEvent(on: day), event.id == eventID,
              let choice = event.choices.first(where: { $0.id == choiceID }),
              choiceIssue(choice, in: event, using: engine) == nil,
              engine.state.treasuries[engine.state.player] != nil else { return false }
        if let recruitment = choice.recruitment, let province = engine.theater.territory(withKey: recruitment.province) {
            _ = engine.recruit(recruitment.regiment, province: province.id)
        }
        if let offerID = choice.offerID, engine.state.finance != nil {
            guard engine.signOffer(offerID) else { return false }
        } else if let payment = choice.laterPayment, engine.state.finance != nil {
            engine.registerDebt(id: "\(eventID)/\(choiceID)", title: choice.title, principal: choice.goldChange,
                                repayment: -payment.goldChange, due: payment.day, advance: true)
        } else {
            engine.postCampaignGold(choice.goldChange, title: choice.title)
        }
        if let goodwill = choice.goodwill { engine.addGoodwill(goodwill.change, toward: goodwill.owner, eventID: "campaign-event:\(event.id)") }
        progress.choices[eventID] = choiceID
        for owner in (choice.nonAggressionUntilDeadline ?? []).sorted()
        where engine.hostile(engine.state.player, owner) {
            _ = engine.setWar(with: owner, declared: false, campaign: self)
        }
        updateEvent(event, openedOn: day) { $0.resolvedDay = day }
        refreshEvents(using: engine)
        return true
    }

    mutating func dismissEvent(_ eventID: String, deferToTomorrow: Bool, using engine: MilitaryEngine) -> Bool {
        let day = engine.state.day
        guard unreadDispatchOwner == nil, let event = pendingEvent(on: day), event.id == eventID else { return false }
        if deferToTomorrow {
            guard event.isConditional, day < lastDay(of: event) else { return false }
            updateEvent(event, openedOn: day) { $0.deferredThroughDay = day }
        } else {
            guard event.isConditional || event.choices.allSatisfy({ choiceIssue($0, in: event, using: engine) != nil }) else { return false }
            updateEvent(event, openedOn: day) { $0.resolvedDay = day }
        }
        return true
    }

    mutating func finishDay(using engine: inout MilitaryEngine) {
        defer { engine.closeTreasuryAfterEvents() }
        if engine.state.finance == nil {
            for payment in scheduledPayments where payment.day == engine.state.day {
                _ = engine.adjustPlayerGold(by: payment.goldChange)
            }
        }
        if let opening = definition.opening, var decision = openingDecision, var meeting = decision.meeting,
           meeting.reply == nil,
           engine.state.day >= meeting.replyDay {
            meeting.reply = opening.resolveMeeting(using: &engine)
            decision.meeting = meeting
            progress.opening = .chosen(decision)
        }
        if let diplomacy = definition.diplomacy, let opening = definition.opening, let path = openingDecision?.path,
           progress.diplomaticDispatches != nil {
            for neighbor in diplomacy.neighbors {
                guard let dispatch = progress.diplomaticDispatches?[neighbor.owner], dispatch.reply == nil,
                      engine.state.day >= dispatch.dueDay else { continue }
                let reply = diplomacy.reply(from: neighbor, path: path, opening: opening, using: &engine)
                progress.diplomaticDispatches?[neighbor.owner]?.reply = reply
            }
        }
        refreshEvents(using: engine)
        guard progress.outcome == nil, engine.state.day >= definition.deadlineDay,
              let funds = engine.state.treasuries[engine.state.player] else { return }
        if let status = status(using: engine) {
            progress.outcome = status.outcome
            progress.finalReport = CampaignFinalReport(day: engine.state.day, status: status,
                                                       decisions: reportDecisions(using: engine), finances: .init(using: engine))
        } else {
            progress.outcome = funds.gold >= definition.goal.minimumGold ? .success : .failure
        }
    }

    private func reportDecisions(using engine: MilitaryEngine) -> [CampaignFinalReport.Decision] {
        var decisions: [CampaignFinalReport.Decision] = []
        if let openingDecision, let opening = definition.opening {
            let detail: String
            switch openingDecision.path {
            case .investment:
                let building = opening.investment.building
                let name = building.name(in: engine.theater.era)
                let province = engine.theater.territory(withKey: opening.investment.province)
                if let province, (engine.buildingLevels(in: province.id)[building] ?? 0) > 0,
                   engine.state.owners[province.id] == engine.state.player {
                    let income = engine.treasuryBuildingIncome(building, in: province.id)
                    detail = "\(name) tamamlandı. Hazineye günlük \(CampaignOpening.amount(income)) altın katkı sağlıyor."
                } else {
                    detail = "\(name) inşaatı başlatıldı. Son değerlendirmede hazineye katkı sağlamıyordu."
                }
            case .preparation:
                detail = "\(opening.preparation.regiment.rawValue) alayının kuruluş emri verildi."
            case .diplomacy:
                let response = progress.diplomaticDispatches?[opening.diplomacy.partner]?.reply?.result.title ?? "Cevap bekleniyor"
                detail = "Heyetin muhatabı \(engine.ownerName(opening.diplomacy.partner)). Yanıt · \(response.lowercased(with: Locale(identifier: "tr_TR")))."
            }
            decisions.append(.init(day: 0, title: opening.title(for: openingDecision.path),
                                   consequence: "\(detail) Peşin maliyet \(openingDecision.paidGold) altın."))
        }
        let eventDecisions = definition.events.compactMap { event -> CampaignFinalReport.Decision? in
            guard let day = decisionDay(for: event),
                  let choice = event.choices.first(where: { $0.id == progress.choices[event.id] }) else { return nil }
            return .init(day: day, title: choice.title, consequence: choice.result)
        }
        return decisions + eventDecisions.sorted { $0.day < $1.day }
    }
}
