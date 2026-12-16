import Foundation

struct TreasuryDay {
    var localProduction = 0.0
    var centerShare = 0.0
    var regionalMovements: [TreasuryDayReport.Movement] = []
    var regionalDeductions: Double { regionalMovements.reduce(0) { $0 - $1.gold } }
    var customs = 0.0
    var partnerSharePaid = 0.0
    var partnerShareReceived = 0.0
    var upkeep = 0.0
    var interest = 0.0
    var principal = 0.0
    var reserveUsed = 0.0
    var indemnity = 0.0
    var cashChange = 0.0
    var limitAdjustment = 0.0

    var operatingBalance: Double { cashAfterOperations(startingWith: 0) }

    func cashAfterOperations(startingWith cash: Double) -> Double {
        cash + centerShare - regionalDeductions + customs - partnerSharePaid + partnerShareReceived - upkeep
    }
}

struct PeaceTerms: Codable, Equatable {
    let payer: String
    let recipient: String
    let installmentGold: Double
    let installments: Int
    let interval: Int
    let firstDueDay: Int
}

struct CampaignFinanceState: Codable {
    struct Contract: Codable {
        let route: CampaignEconomy.Finance.Route
        let offerID: String
        let firstDay: Int
        let lastDay: Int
        var collectedDays = 0
        var grossCollected = 0.0
        var partnerPaid = 0.0
        var lastInterruption: String?
        var terms: CampaignEconomy.Finance.Route.Terms? { route.terms.first { $0.offerID == offerID } }

        func interruptionDays(asOf day: Int) -> Int {
            max(0, min(day, lastDay) - firstDay + 1 - collectedDays)
        }

        var netRevenue: Double { grossCollected - partnerPaid }
        var netAfterFee: Double { netRevenue - (terms?.openingGold ?? 0) }
    }

    struct Debt: Codable {
        let title: String
        let originalDueDay: Int
        var nextDueDay: Int
        var principal: Double
        var interest: Double
        var outstanding: Double { principal + interest }
    }

    struct Conflict: Codable {
        // Positive balances favor the first power in the sorted pair.
        var captures = 0
        var losses = 0
    }

    struct Settlement: Codable {
        let terms: PeaceTerms
        var nextDueDay: Int
        var remaining: Int
        var paid = 0.0
        var uncollected = 0.0
    }

    struct Posting: Codable {
        enum Kind: String, Codable {
            case contract, advance, debt, indemnity, event, reserve
        }

        let day: Int
        let kind: Kind
        let title: String
        let detail: String
        let cashChange: Double
    }

    let campaignID: String
    let owner: String
    var lastProcessedDay: Int
    var reserve = 0.0
    var contracts: [String: Contract] = [:]
    var debts: [String: Debt] = [:]
    var conflicts: [CountryPair: Conflict] = [:]
    var settlements: [CountryPair: Settlement] = [:]
    var postings: [Posting] = []

    mutating func record(_ kind: Posting.Kind, day: Int, title: String, detail: String, cashChange: Double) {
        postings.append(.init(day: day, kind: kind, title: title, detail: detail, cashChange: cashChange))
        if postings.count > 48 { postings.removeFirst(postings.count - 48) }
    }

    func isValid(day: Int, rules: CampaignEconomy.Finance, owners: Set<String>) -> Bool {
        func validPair(_ pair: CountryPair) -> Bool {
            pair.first < pair.second && owners.contains(pair.first) && owners.contains(pair.second)
                && (pair.first == owner || pair.second == owner)
        }
        guard day == lastProcessedDay, (0...1_000_000).contains(reserve), postings.count <= 48,
              postings.allSatisfy({ (0...day).contains($0.day) && $0.cashChange.isFinite }) else { return false }
        return contracts.allSatisfy { id, contract in
            let route = contract.route
            guard let (source, _) = rules.offer(contract.offerID), route.isValid, contract.terms != nil else { return false }
            return source.id == id && route.id == id && route.owner == source.owner && route.partner == source.partner
                && route.province == source.province && route.partnerProvince == source.partnerProvince
                && (route.firstPaymentOffset...day + route.firstPaymentOffset).contains(contract.firstDay)
                && contract.lastDay == contract.firstDay + route.duration - 1
                && (0...max(0, min(day, contract.lastDay) - contract.firstDay + 1)).contains(contract.collectedDays)
                && (0...Double(route.duration) * (100 + 25 * Double(EconomicBuilding.maximumLevel))).contains(contract.grossCollected)
                && (0...contract.grossCollected).contains(contract.partnerPaid)
        } && debts.allSatisfy { id, debt in
            !id.isEmpty && (1...1_000_000).contains(debt.originalDueDay)
                && (debt.originalDueDay...1_000_100).contains(debt.nextDueDay)
                && (0...1_000_000).contains(debt.principal) && (0...1_000_000).contains(debt.interest)
                && (debt.outstanding == 0 || debt.nextDueDay > day)
        } && conflicts.keys.allSatisfy(validPair)
            && settlements.allSatisfy { pair, settlement in
                let terms = settlement.terms
                let total = terms.installmentGold * Double(terms.installments)
                return validPair(pair) && CountryPair(terms.payer, terms.recipient) == pair
                    && (1...100).contains(terms.installmentGold) && (1...6).contains(terms.installments)
                    && (1...10).contains(terms.interval) && (0...terms.installments).contains(settlement.remaining)
                    && (1...day + 1).contains(terms.firstDueDay)
                    && (0...total).contains(settlement.paid) && (0...total).contains(settlement.uncollected)
                    && abs(settlement.paid + settlement.uncollected
                        - terms.installmentGold * Double(terms.installments - settlement.remaining)) < 0.0001
                    && settlement.nextDueDay == terms.firstDueDay + terms.interval * (terms.installments - settlement.remaining)
                    && (settlement.remaining == 0 || settlement.nextDueDay > day)
            }
    }
}

extension MilitaryEngine {
    var financeRules: CampaignEconomy.Finance? { financeDefinition?.economy?.finance }

    func fiscalGold(for owner: String) -> Double {
        treasuryGold(for: owner) - outstandingDebt(for: owner)
    }

    func treasuryGold(for owner: String) -> Double {
        let cash = state.treasuries[owner]?.gold ?? 0
        return cash + (state.finance?.owner == owner ? state.finance?.reserve ?? 0 : 0)
    }

    func outstandingDebt(for owner: String) -> Double {
        guard let finance = state.finance, finance.owner == owner else { return 0 }
        return finance.debts.keys.sorted().reduce(0) { $0 + (finance.debts[$1]?.outstanding ?? 0) }
    }

    func outstandingIndemnity(for owner: String) -> Double {
        guard let finance = state.finance else { return 0 }
        return finance.settlements.values.filter { $0.terms.payer == owner }.reduce(0) {
            $0 + Double($1.remaining) * $1.terms.installmentGold
        }
    }

    func cashObligations(for owner: String, through lastDay: Int) -> Double {
        let regional = regionalObligations(for: owner, through: lastDay)
        guard let book = state.finance, financeRules != nil else { return regional }
        let debts = owner == book.owner ? book.debts.keys.sorted().reduce(0.0) { total, key in
            guard let debt = book.debts[key], debt.nextDueDay <= lastDay else { return total }
            return total + debt.outstanding
        } : 0
        let installments = book.settlements.keys.sorted { ($0.first, $0.second) < ($1.first, $1.second) }.reduce(0.0) { total, pair in
            guard let settlement = book.settlements[pair], settlement.terms.payer == owner,
                  settlement.nextDueDay <= lastDay, settlement.remaining > 0 else { return total }
            let due = min(settlement.remaining, 1 + (lastDay - settlement.nextDueDay) / settlement.terms.interval)
            return total + Double(due) * settlement.terms.installmentGold
        }
        return max(0, debts - (owner == book.owner ? book.reserve : 0)) + installments + regional
    }

    func tradeStatus(in province: Int) -> String? {
        guard let finance = state.finance, finance.owner == state.player,
              let contract = finance.contracts.values.first(where: { theater.provinceIDsByKey[$0.route.province] == province }),
              let terms = contract.terms else { return nil }
        let next = state.day + 1
        if next > contract.lastDay { return "Vadesi doldu" }
        if next < contract.firstDay { return "Başlangıç bekleniyor" }
        return customsInterruption(contract.route, terms: terms) == nil ? "Tahsilata açık" : "Kesintide"
    }

    struct OfferQuote {
        let route: CampaignEconomy.Finance.Route
        let terms: CampaignEconomy.Finance.Route.Terms
        let firstDay: Int
        let lastDay: Int
        let dailyCenter: Double
        let paybackDay: Int?
        let interruption: String?
    }

    func offerQuote(_ offerID: String) -> OfferQuote? {
        guard let (route, terms) = financeRules?.offer(offerID) else { return nil }
        let first = state.day + route.firstPaymentOffset
        let last = first + route.duration - 1
        let daily = customsAmounts(route, terms: terms)
        let net = daily.gross - daily.partner
        let days = net > 0 ? ceil(terms.openingGold / net) : .infinity
        return OfferQuote(route: route, terms: terms, firstDay: first, lastDay: last, dailyCenter: net,
                          paybackDay: days <= Double(route.duration) ? first + max(0, Int(days) - 1) : nil,
                          interruption: customsInterruption(route, terms: terms))
    }

    private func customsAmounts(_ route: CampaignEconomy.Finance.Route,
                                terms: CampaignEconomy.Finance.Route.Terms) -> (gross: Double, partner: Double) {
        let level = theater.provinceIDsByKey[route.province].map { buildingLevels(in: $0)[route.building] ?? 0 } ?? 0
        let gross = terms.tariff + Double(level) * route.customsPerLevel
        return (gross, gross * Double(terms.partnerPercent) / 100)
    }

    func customsInterruption(_ route: CampaignEconomy.Finance.Route,
                             terms: CampaignEconomy.Finance.Route.Terms) -> String? {
        guard let province = theater.provinceIDsByKey[route.province],
              let partnerProvince = theater.provinceIDsByKey[route.partnerProvince],
              state.owners[province] == route.owner, state.owners[partnerProvince] == route.partner else {
            return "Hat uçlarından biri el değiştirdi."
        }
        if hostile(route.owner, route.partner) { return "Ortaklar savaş hâlinde." }
        if constructionIsPaused(in: province) || constructionIsPaused(in: partnerProvince) {
            return "Hat üzerinde muharebe veya kuşatma var."
        }
        if (relation(between: route.owner, and: route.partner)?.score ?? -100) < terms.minimumRelation {
            return "İlişki puanı \(terms.minimumRelation) eşiğinin altında."
        }
        return nil
    }

    func offerIssue(_ offerID: String) -> String? {
        guard let finance = state.finance, let (route, terms) = financeRules?.offer(offerID),
              route.owner == state.player else { return "Sözleşme koşulları bulunamadı." }
        if finance.contracts[route.id] != nil { return "Bu hat için sözleşme zaten imzalandı." }
        if (state.treasuries[route.owner]?.gold ?? 0) < terms.openingGold { return "Giriş bedeli için harcanabilir altın yetersiz." }
        return nil
    }

    mutating func signOffer(_ offerID: String) -> Bool {
        guard offerIssue(offerID) == nil, let (route, terms) = financeRules?.offer(offerID) else { return false }
        let first = state.day + route.firstPaymentOffset
        financeState?.contracts[route.id] = .init(route: route, offerID: offerID, firstDay: first, lastDay: first + route.duration - 1)
        postCampaignGold(-terms.openingGold, kind: .contract, title: route.title,
                         detail: "\(first)–\(first + route.duration - 1). günler arasında tahsilat.")
        return true
    }

    mutating func postCampaignGold(_ change: Double, kind: CampaignFinanceState.Posting.Kind = .event,
                                   title: String, detail: String = "") {
        let owner = state.player
        let day = state.day
        guard let before = state.treasuries[owner]?.gold, adjustPlayerGold(by: change, title: title), change != 0 else { return }
        let delta = (state.treasuries[owner]?.gold ?? before) - before
        financeState?.record(kind, day: day, title: title, detail: detail, cashChange: delta)
    }

    mutating func registerDebt(id: String, title: String, principal: Double, repayment: Double, due: Int, advance: Bool) {
        guard state.finance != nil, financeState?.debts[id] == nil, due > state.day else { return }
        financeState?.debts[id] = .init(title: title, originalDueDay: due, nextDueDay: due,
                                         principal: principal, interest: repayment - principal)
        if advance {
            postCampaignGold(principal, kind: .advance, title: title,
                             detail: "\(due). gün vade · \(CampaignOpening.amount(repayment)) altın.")
        }
    }

    @discardableResult
    mutating func moveCrisisReserve(by change: Double) -> Bool {
        guard let finance = state.finance, finance.owner == state.player, change.isFinite, change != 0,
              let cash = state.treasuries[finance.owner]?.gold,
              (0...1_000_000).contains(finance.reserve + change), abs(cash - change) <= 1_000_000,
              change < 0 || cash >= change else { return false }
        financeState?.reserve += change
        postCampaignGold(-change, kind: .reserve, title: "Kriz rezervi")
        return true
    }

    func peaceTerms(with other: String, as actor: String? = nil) -> PeaceTerms? {
        let owner = actor ?? state.player
        let pair = CountryPair(owner, other)
        guard hostile(owner, other), let finance = state.finance, let rules = financeRules?.indemnity,
              finance.settlements[pair] == nil, let conflict = finance.conflicts[pair] else { return nil }
        let advantage = conflict.captures == 0 ? conflict.losses : conflict.captures
        guard advantage != 0 else { return nil }
        return PeaceTerms(payer: advantage > 0 ? pair.second : pair.first,
                          recipient: advantage > 0 ? pair.first : pair.second,
                          installmentGold: rules.installmentGold, installments: rules.installments,
                          interval: rules.interval, firstDueDay: state.day + 1)
    }

    mutating func recordConflict(_ first: String, _ second: String, captures: Int = 0, losses: Int = 0) {
        guard let finance = state.finance, (finance.owner == first || finance.owner == second),
              captures != 0 || losses != 0 else { return }
        let pair = CountryPair(first, second)
        let sign = pair.first == first ? 1 : -1
        var conflict = finance.conflicts[pair] ?? .init()
        conflict.captures += captures * sign
        conflict.losses = min(10_000_000, max(-10_000_000, conflict.losses + losses * sign))
        financeState?.conflicts[pair] = conflict
    }

    func treasuryProjection() -> (accounts: [String: TreasuryDay], cash: [String: Double], finance: CampaignFinanceState?) {
        let day = state.day + 1
        var accounts = state.treasuries.mapValues { _ in TreasuryDay() }
        let stabilityContext = stabilityContext()
        for area in theater.territories.values.sorted(by: { $0.id < $1.id }) {
            let owner = state.owners[area.id] ?? area.owner
            let revenue = regionalRevenue(in: area.id)
            let cities = theater.cities(in: area.id)
            // Asayiş düşükse vilayet sahibinin geliri azalır; isyanda kesilir (Stability.swift).
            let order = stabilityIncomeFactor(in: area.id)
            if cities.contains(where: { state.cityOwners?[$0.id] != nil }) {
                let totalBuildings = cities.reduce(0.0) { $0 + cityBuildingIncome($1.id).produced }
                let baseShare = (revenue.produced - totalBuildings) / Double(cities.count)
                for city in cities {
                    guard let controller = cityOwner(city.id) else { continue }
                    let calm = owner == controller ? order
                        : occupiedCityIncomeFactor(city.id, controller: controller, context: stabilityContext)
                    let produced = (baseShare + cityBuildingIncome(city.id).produced) * calm
                    accounts[controller]?.localProduction += produced
                    accounts[controller]?.centerShare += produced * (owner == controller ? treasuryShare(in: area.id) : 1)
                }
            } else {
                accounts[owner]?.localProduction += revenue.produced * order
                accounts[owner]?.centerShare += revenue.treasury * order
            }
            if let item = state.regionalCommitments?[area.id], item.owner == owner, day <= item.due {
                let cut = regionalDeduction(item)
                if cut > 0 {
                    let name = territoryName(in: area.id) ?? area.name
                    accounts[owner]?.regionalMovements.append(.init(title: "\(name) · \(item.kind.title) gelir kesintisi", gold: -cut))
                }
            }
        }
        let armies = Dictionary(grouping: state.armies.values, by: \.owner)
        let land = Dictionary(grouping: theater.territories.values, by: { state.owners[$0.id] ?? $0.owner })
        let barracks = barracksRegimentsByOwner()
        for owner in accounts.keys {
            accounts[owner]?.upkeep = Self.maintenance(armies[owner] ?? [], land: land[owner] ?? [],
                                                       barracks: barracks[owner] ?? 0)
                * (1 + reformModifier(.upkeep, for: owner)) + fleetUpkeep(owner)
        }
        // Islahat ve ferman gelir çarpanı: yalnız ıslahat uygulamış ülkelerde ve oyuncuda (Reforms.swift, Chronicle.swift).
        for owner in Set((state.reforms ?? [:]).keys).union(state.chronicle.map { [$0.owner] } ?? []) {
            let factor = 1 + reformModifier(.income, for: owner)
            guard factor != 1, accounts[owner] != nil else { continue }
            accounts[owner]?.localProduction *= factor
            accounts[owner]?.centerShare *= factor
        }
        var finance = state.finance
        if var book = finance, day > book.lastProcessedDay {
            for id in book.contracts.keys.sorted() {
                guard var contract = book.contracts[id], (contract.firstDay...contract.lastDay).contains(day),
                      let terms = contract.terms else { continue }
                let route = contract.route
                contract.lastInterruption = customsInterruption(route, terms: terms)
                if contract.lastInterruption == nil {
                    let (gross, share) = customsAmounts(route, terms: terms)
                    accounts[route.owner]?.customs += gross
                    accounts[route.owner]?.partnerSharePaid += share
                    accounts[route.partner]?.partnerShareReceived += share
                    contract.collectedDays += 1
                    contract.grossCollected += gross
                    contract.partnerPaid += share
                }
                book.contracts[id] = contract
            }
            finance = book
        }
        var cash = state.treasuries.mapValues(\.gold)
        for (owner, account) in accounts {
            let afterOperations = account.cashAfterOperations(startingWith: cash[owner] ?? 0)
            cash[owner] = min(1_000_000, max(-1_000_000, afterOperations))
            accounts[owner]?.limitAdjustment = (cash[owner] ?? afterOperations) - afterOperations
        }
        if var book = finance, day > book.lastProcessedDay, let rules = financeRules {
            for id in book.debts.keys.sorted() {
                guard var debt = book.debts[id], debt.nextDueDay == day, debt.outstanding > 0 else { continue }
                let available = max(0, cash[book.owner] ?? 0)
                let outstanding = debt.outstanding
                let reserved = min(book.reserve, outstanding)
                let spent = min(available, outstanding - reserved)
                let paidInFull = available >= outstanding - reserved
                let paid = reserved + spent
                let interest = paidInFull ? debt.interest : min(debt.interest, paid)
                let principal = paidInFull ? debt.principal : min(debt.principal, paid - interest)
                cash[book.owner, default: 0] -= spent
                book.reserve -= reserved
                debt.interest -= interest
                debt.principal -= principal
                accounts[book.owner]?.interest += interest
                accounts[book.owner]?.principal += principal
                accounts[book.owner]?.reserveUsed += reserved
                var detail = "Anapara \(CampaignOpening.amount(principal)) · Faiz \(CampaignOpening.amount(interest)) · Rezervden \(CampaignOpening.amount(reserved)) altın."
                if debt.outstanding > 0 {
                    debt.nextDueDay += rules.debtRetryDays
                    detail += " Kalan \(CampaignOpening.amount(debt.outstanding)) altın ek faizsiz \(debt.nextDueDay). güne ertelendi."
                }
                book.record(.debt, day: day, title: debt.title, detail: detail, cashChange: -spent)
                book.debts[id] = debt
            }
            for pair in book.settlements.keys.sorted(by: { ($0.first, $0.second) < ($1.first, $1.second) }) {
                guard var settlement = book.settlements[pair], settlement.nextDueDay == day, settlement.remaining > 0 else { continue }
                let terms = settlement.terms
                let paid = min(terms.installmentGold, max(0, cash[terms.payer] ?? 0),
                               max(0, 1_000_000 - (cash[terms.recipient] ?? 0)))
                cash[terms.payer, default: 0] -= paid
                cash[terms.recipient, default: 0] += paid
                accounts[terms.payer]?.indemnity -= paid
                accounts[terms.recipient]?.indemnity += paid
                let missing = terms.installmentGold - paid
                settlement.paid += paid
                settlement.uncollected += missing
                settlement.remaining -= 1
                settlement.nextDueDay += terms.interval
                book.settlements[pair] = settlement
                book.record(.indemnity, day: day, title: "Barış tazminatı",
                            detail: "\(ownerName(terms.payer)) → \(ownerName(terms.recipient)) · \(CampaignOpening.amount(paid)) altın aktarıldı. Tahsil edilemeyen \(CampaignOpening.amount(missing)) altın.",
                            cashChange: terms.payer == book.owner ? -paid : paid)
            }
            book.lastProcessedDay = day
            finance = book
        }
        for owner in accounts.keys {
            accounts[owner]?.cashChange = (cash[owner] ?? 0) - (state.treasuries[owner]?.gold ?? 0)
        }
        return (accounts, cash, finance)
    }
}
