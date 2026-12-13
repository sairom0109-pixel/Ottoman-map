import Foundation
import Combine

final class MilitaryController: ObservableObject {
    @Published private(set) var revision = 0
    private(set) var showsSupply = false
    func toggleSupply() {
        showsSupply.toggle()
        changed()
    }
    @Published var visible = false
    /// Yeni oyun akışında hangi adımdayız: 1 ülke, 2 senaryo.
    @Published var setupStep = 1
    @Published var showingCountryList = false
    /// Ekranda oynayan büyük an (savaş, fetih, barış); sıradakiler `pendingMoments` içinde bekler.
    @Published private(set) var moment: GameMoment?
    private var pendingMoments: [GameMoment] = []
    private var conquestDays: [Int] = []
    @Published private(set) var requestedNoticeID: UUID?
    private(set) var showingConstruction = false
    private(set) var showingRecruitment = false
    private(set) var selectedProvince: Int?
    private(set) var constructionCityID: String?
    private(set) var selectedArmy: Int?
    private(set) var armyChoices: [Int] = []
    private(set) var moving = false
    private(set) var message = ""
    private var selectedEra = MapScenario.modern
    private let aiPolicy: StateAI.Policy?
    private let diplomacyEnabled: Bool
    private let warAIEnabled: Bool
    private let distributedAI: Bool
    private let ambitionsEnabled: Bool
    private let simulationQueue = DispatchQueue(label: "OttomanMap.simulation", qos: .userInitiated)
    private var commandRevision = 0
    var mapCommandRevision: Int { commandRevision }
    private var scenarioRevision = 0
    private var engines: [MapScenario: MilitaryEngine] = [:]
    private(set) var confirmedEras: Set<MapScenario>
    private let restored: [MapScenario: MilitaryState]
    private(set) var campaign: CampaignRun?
    let continuation: CampaignDefinition?
    private(set) var dispatches: [MapScenario: [DispatchNotice]]
    var unreadNotices: [DispatchNotice] {
        (dispatches[selectedEra] ?? []).filter { $0.recipient == nil || $0.recipient == player }
    }
    var onChange: (() -> Void)?

    init(restored: [MapScenario: MilitaryState] = [:], confirmedEras: Set<MapScenario> = [],
         campaign: CampaignRun? = nil, continuation: CampaignDefinition? = nil,
         dispatches: [MapScenario: [DispatchNotice]] = [:], aiPolicy: StateAI.Policy? = nil, diplomacyEnabled: Bool = false, warAIEnabled: Bool = false, distributedAI: Bool = false,
         ambitionsEnabled: Bool = false) {
        self.aiPolicy = aiPolicy
        self.diplomacyEnabled = diplomacyEnabled
        self.warAIEnabled = warAIEnabled
        self.distributedAI = distributedAI
        self.ambitionsEnabled = ambitionsEnabled
        self.restored = restored
        self.confirmedEras = confirmedEras
        self.campaign = campaign
        self.continuation = continuation
        self.dispatches = dispatches
    }

    var choosingCountry: Bool { !confirmedEras.contains(selectedEra) }
    var player: String? { choosingCountry ? nil : engine?.state.player }
    var candidateOwner: String? { selectedProvince.flatMap { engine?.state.owners[$0] } }
    var candidateName: String? { candidateOwner.flatMap { engine?.ownerName($0) } }

    func confirmCountry() -> Bool {
        guard choosingCountry, let owner = candidateOwner else { return false }
        engines[selectedEra]?.switchPlayer(to: owner)
        if selectedEra == .historical { dispatches[selectedEra] = [] }
        confirmedEras.insert(selectedEra)
        refreshDiplomaticNotice()
        changed()
        return true
    }

    func ownArmies(in province: Int) -> [MilitaryArmy] {
        guard let player, let engine else { return [] }
        return engine.state.armies.values.filter { $0.owner == player && $0.province == province }
    }

    var engine: MilitaryEngine? { engines[selectedEra] }
    var saves: [MapScenario: MilitaryState] { engines.mapValues(\.state).merging(restored) { current, _ in current } }
    var day: Int { engine?.state.day ?? 0 }
    var campaignBlocksTime: Bool { campaign?.blocksTime(on: day) ?? false }

    func activate(_ era: MapScenario, makeTheater: () -> MilitaryTheater) {
        if engines[era] == nil {
            let definition = campaign?.definition ?? continuation
            let definitionForEra = definition?.start.scenario == era ? definition : nil
            var engine = MilitaryEngine(theater: makeTheater(), saved: restored[era], campaign: definitionForEra)
            if let start = campaign?.definition.start, start.scenario == era, restored[era] == nil {
                engine.switchPlayer(to: start.player)
                if engine.state.player == start.player, let gold = engine.state.treasuries[start.player]?.gold {
                    _ = engine.adjustPlayerGold(by: start.gold - gold, title: nil)
                }
            }
            if definitionForEra != nil, restored[era]?.finance == nil {
                campaign?.restoreFinance(using: &engine)
            }
            engines[era] = engine
        }
        scenarioRevision += 1
        pendingMoments = []
        conquestDays = []
        moment = nil
        selectedEra = era
        visible = false
        showingRecruitment = false
        selectedProvince = nil
        constructionCityID = nil
        selectedArmy = nil
        armyChoices = []
        moving = false
        message = ""
        requestedNoticeID = nil
        refreshDiplomaticNotice()
        changed()
    }

    private func changed() {
        revision += 1
        onChange?()
    }

    func advanceDay(while canCommit: @escaping () -> Bool, completion: @escaping (Bool) -> Void) {
        guard !choosingCountry, !campaignBlocksTime, canCommit(), let snapshot = engine else {
            completion(false)
            return
        }
        let eraRevision = scenarioRevision
        let inputs = commandRevision
        let campaignAtOpening = campaign
        let policy = aiPolicy
        let diplomacy = diplomacyEnabled
        let warAI = warAIEnabled
        let distributed = distributedAI
        let ambitions = ambitionsEnabled
        simulationQueue.async { [weak self] in
            var simulated = snapshot
            simulated.advanceDay(campaign: campaignAtOpening, aiPolicy: policy, diplomacy: diplomacy, warAI: warAI, distributedAI: distributed, ambitions: ambitions)
            let result = simulated
            DispatchQueue.main.async { [weak self] in
                guard let self, scenarioRevision == eraRevision, engine?.state.day == snapshot.state.day,
                      !campaignBlocksTime, canCommit() else {
                    completion(false)
                    return
                }
                // Re-run against the newest state if an order arrived during this day.
                guard commandRevision == inputs else {
                    advanceDay(while: canCommit, completion: completion)
                    return
                }
                var dayResult = result
                campaign?.finishDay(using: &dayResult)
                enqueue(DispatchNotice.issued(between: snapshot, and: dayResult))
                present(GameMoment.between(snapshot, and: dayResult))
                if ambitions && campaignAtOpening == nil {
                    enqueue(DispatchNotice.worldNews(between: snapshot, and: dayResult))
                }
                engines[selectedEra] = dayResult
                if showingRecruitment, let city = constructionCityID,
                   dayResult.cityOwner(city) != dayResult.state.player {
                    showingRecruitment = false
                }
                refreshDiplomaticNotice()
                if let selectedArmy {
                    if let army = dayResult.state.armies[selectedArmy] {
                        selectedProvince = army.province
                    } else {
                        self.selectedArmy = nil
                        moving = false
                    }
                }
                completion(true)
                changed()
            }
        }
    }

    func announce(_ title: String, _ body: String) {
        enqueue([DispatchNotice(day: day, title: title, body: body)])
        changed()
    }

    func acknowledgeNotice(_ id: UUID) {
        guard unreadNotices.first(where: { $0.id == id })?.diplomaticRequestID == nil else { return }
        dispatches[selectedEra]?.removeAll { $0.id == id }
        changed()
    }

    /// Yeni anları sıraya koyar. Art arda fetihler tek gösteride birleşir ve "fetih serisi" sayacını büyütür;
    /// sıra en çok üç gösteri tutar, böylece hızlı akışta ekran tıkanmaz.
    private func present(_ moments: [GameMoment]) {
        for var item in moments {
            if item.kind == .conquest {
                conquestDays = conquestDays.filter { day - $0 < GameMoment.streakWindow } + [day]
                item.streak = conquestDays.count
                if let index = pendingMoments.lastIndex(where: { $0.kind == .conquest }) {
                    pendingMoments[index] = item
                    continue
                }
            }
            pendingMoments.append(item)
        }
        if pendingMoments.count > 3 {
            pendingMoments = Array(pendingMoments.filter { $0.kind == .war }.prefix(1)
                + pendingMoments.filter { $0.kind != .war }.suffix(2))
        }
        if moment == nil { showNextMoment() }
    }

    /// Ekrandaki gösteri bitince çağrılır.
    func finishMoment(_ id: UUID) {
        guard moment?.id == id else { return }
        moment = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.showNextMoment() }
    }

    private func showNextMoment() {
        guard moment == nil, !pendingMoments.isEmpty else { return }
        moment = pendingMoments.removeFirst()
    }

    private func enqueue(_ notices: [DispatchNotice]) {
        guard !notices.isEmpty else { return }
        let requests = unreadNotices.filter { $0.diplomaticRequestID != nil }
        let ordinary = unreadNotices.filter { $0.diplomaticRequestID == nil } + notices
        dispatches[selectedEra] = requests + ordinary.suffix(max(0, 64 - requests.count))
    }

    private func refreshDiplomaticNotice() {
        var notices = unreadNotices.filter { $0.diplomaticRequestID == nil }
        if let engine, let request = engine.playerRequest {
            let current = unreadNotices.first { $0.diplomaticRequestID == request.id }
            notices.insert(current ?? .diplomatic(request, using: engine), at: 0)
        }
        if notices != unreadNotices { dispatches[selectedEra] = Array(notices.prefix(64)) }
    }

    func openDiplomacyFirman(from owner: String) -> Bool {
        guard let request = engine?.playerRequest, request.sender == owner,
              let id = unreadNotices.first(where: { $0.diplomaticRequestID == request.id })?.id else { return false }
        requestedNoticeID = id
        return true
    }

    func clearRequestedNotice() { requestedNoticeID = nil }

    @discardableResult
    func replyToDiplomacy(_ id: String, accepted: Bool) -> Bool {
        guard !choosingCountry, let before = engine, let request = before.playerRequest, request.id == id else { return false }
        var engine = before
        guard engine.resolveRequest(request, accepted: accepted, as: engine.state.player, campaign: campaign) else { return false }
        commandRevision += 1
        engines[selectedEra] = engine
        enqueue(DispatchNotice.warNews(between: before, and: engine))
        present(GameMoment.between(before, and: engine))
        campaign?.refreshEvents(using: engine)
        refreshDiplomaticNotice()
        changed()
        return true
    }

    func chooseCampaignOption(_ choiceID: String, for eventID: String) {
        guard let before = engine else { return }
        let previous = before.state.finance?.contracts ?? [:]
        guard var run = campaign, var engine,
              run.choose(choiceID, for: eventID, using: &engine) else { return }
        for (key, contract) in (engine.state.finance?.contracts ?? [:]).sorted(by: { $0.key < $1.key })
        where previous[key] == nil {
            enqueue([DispatchNotice(day: day, title: "Ticaret kararı kaydedildi",
                                    body: "\(contract.route.title) · Tahsilat \(contract.firstDay)–\(contract.lastDay). günler.",
                                    provinceKey: contract.route.province)])
        }
        commandRevision += 1
        engines[selectedEra] = engine
        campaign = run
        enqueue(DispatchNotice.warNews(between: before, and: engine))
        present(GameMoment.between(before, and: engine))
        refreshDiplomaticNotice()
        changed()
    }

    func chooseCampaignOpening(_ path: CampaignOpening.Path) {
        guard var run = campaign, var engine, run.chooseOpening(path, using: &engine) else { return }
        commandRevision += 1
        engines[selectedEra] = engine
        campaign = run
        changed()
    }

    func dismissCampaignEvent(_ id: String, deferToTomorrow: Bool = false) {
        guard let engine, campaign?.dismissEvent(id, deferToTomorrow: deferToTomorrow, using: engine) == true else { return }
        commandRevision += 1
        changed()
    }

    func reviewDiplomaticDispatch(from owner: String, choice: CampaignDiplomacy.Dispatch.PlayerDecision? = nil) {
        guard var run = campaign, var engine,
              run.reviewDispatch(from: owner, choice: choice, using: &engine) else { return }
        commandRevision += 1
        engines[selectedEra] = engine
        campaign = run
        changed()
    }

    func observeProvince(_ province: Int?, cityID: String? = nil) {
        if showingRecruitment && (cityID == nil || cityID.flatMap { engine?.cityOwner($0) } != player) {
            showingRecruitment = false
            visible = false
        }
        selectedProvince = province
        constructionCityID = cityID
        selectedArmy = nil
        armyChoices = []
        moving = false
        message = ""
        changed()
    }

    func open(province: Int?, army: Int? = nil, construction: Bool = false, cityID: String? = nil, recruitment: Bool = false) {
        guard !choosingCountry else { return }
        if let cityID, engine?.theater.province(forCity: cityID) != province { return }
        if recruitment && (cityID == nil || cityID.flatMap { engine?.cityOwner($0) } != player) { return }
        armyChoices = []
        showingConstruction = construction
        showingRecruitment = recruitment
        selectedProvince = province
        constructionCityID = cityID
        selectedArmy = army.flatMap { id in engine?.state.armies[id]?.owner == player ? id : nil }
        moving = false
        visible = true
        message = ""
        changed()
    }

    func noticeArmy(_ notice: DispatchNotice) -> Int? {
        guard let player, notice.recipient == player, let id = notice.armyID,
              engine?.state.armies[id]?.owner == player else { return nil }
        return id
    }

    func chooseArmy(_ id: Int) {
        guard let army = engine?.state.armies[id] else { return }
        open(province: army.province, army: id)
    }

    func selectMapArmy(_ id: Int) {
        guard let player, let army = engine?.state.armies[id], army.owner == player else { return }
        if selectedEra == .historical {
            open(province: army.province, army: id)
            return
        }
        if !(moving && selectedArmy == id) {
            selectedProvince = army.province
            selectedArmy = id
            armMovement()
        } else {
            open(province: army.province, army: id)
        }
    }

    func chooseFromMapArmies(_ ids: [Int], preferred: Int) {
        guard let player, let engine, let army = engine.state.armies[preferred], army.owner == player else { return }
        let choices = ids.filter { engine.state.armies[$0]?.owner == player }
        guard choices.count > 1 else { selectMapArmy(preferred); return }
        open(province: army.province)
        armyChoices = choices
        changed()
    }

    func armMovement() {
        guard let id = selectedArmy, engine?.state.armies[id]?.owner == engine?.state.player else { return }
        moving = true
        visible = false
        message = selectedEra == .historical ? "Hedef bölgeye tıkla." : "Hedef bölgeye sağ tıkla."
        changed()
    }

    func restoreMapArmy(_ id: Int) {
        guard let player, let army = engine?.state.armies[id], army.owner == player else { return }
        selectedProvince = army.province
        selectedArmy = id
        changed()
    }

    func mapOrderReadout(in province: Int) -> String? {
        guard selectedEra == .historical, let engine, let player else { return nil }
        let intelligence = engine.intelligenceSummary(for: player, in: province)
        guard let selectedArmy, let army = engine.state.armies[selectedArmy], army.owner == player,
              army.province != province else { return intelligence }
        if let issue = engine.marchReadinessIssue(army, to: province, campaign: campaign) {
            return "\(issue)\n\(intelligence)"
        }
        guard let days = engine.militaryTravelDays(army, to: province) else {
            return "Yürüyüş yolu kapalı\n\(intelligence)"
        }
        let projected = engine.supply(for: player, moving: selectedArmy, to: province)
        guard let report = projected[selectedArmy] else { return intelligence }
        var line = String(format: "%d gün · İkmal tahmini %.1f / %.1f", days, report.received, report.demand)
        if report.route.isEmpty {
            line += " · Hat kopuk"
        } else {
            let current = engine.supply(for: player)
            let delta = projected.keys.sorted().reduce(0.0) { total, id in
                guard id != selectedArmy else { return total }
                return total + (projected[id]?.received ?? 0) - (current[id]?.received ?? 0)
            }
            if abs(delta) >= 0.05 { line += String(format: " · Diğer ordular %+.1f", delta) }
        }
        return "\(line)\n\(intelligence)"
    }

    func send(toCity city: String, dayProgress: Double) -> MilitaryEngine.OrderResult {
        guard let id = selectedArmy else { return .rejected("Önce kendi ordunu seç.") }
        guard canIssueOrders() else { return .rejected(message) }
        let result = engines[selectedEra]?.orderCity(id, to: city, dayProgress: dayProgress, campaign: campaign)
            ?? .rejected("Ordu bulunamadı.")
        if case .accepted = result { commandRevision += 1 }
        message = result.message
        changed()
        return result
    }

    func upgradeFort(_ city: String) {
        guard city == constructionCityID, canSpend() else { return }
        commandRevision += 1
        message = engines[selectedEra]?.upgradeCityFort(city, campaign: campaign) ?? ""
        changed()
    }

    func send(to province: Int?, dayProgress: Double) -> MilitaryEngine.OrderResult {
        guard let id = selectedArmy else { return .rejected("Önce kendi ordunu seç.") }
        guard canIssueOrders() else { return .rejected(message) }
        guard let province else { return .rejected("Hedef bir kara bölgesi olmalı.") }
        let result = engines[selectedEra]?.order(id, to: province, dayProgress: dayProgress, campaign: campaign) ?? .rejected("Ordu bulunamadı.")
        if case .accepted = result { commandRevision += 1 }
        message = result.message
        changed()
        return result
    }

    func war(with owner: String, declared: Bool, acceptedTerms: PeaceTerms? = nil, goal: LimitedWarGoal? = nil) {
        guard canIssueOrders() else { return }
        if declared, let restriction = warRestriction(with: owner) {
            message = restriction
            changed()
            return
        }
        commandRevision += 1
        let previous = engine
        let before = engine.map { $0.hostile($0.state.player, owner) }
        message = engines[selectedEra]?.setWar(with: owner, declared: declared, acceptedTerms: acceptedTerms, campaign: campaign, goal: goal) ?? ""
        if let before, let previous, let engine, before != engine.hostile(engine.state.player, owner) {
            enqueue([DispatchNotice(day: day, title: declared ? "Savaş ilanı" : "Barış haberi", body: message)])
            present(GameMoment.between(previous, and: engine))
            campaign?.refreshEvents(using: engine)
            refreshDiplomaticNotice()
        }
        changed()
    }

    func chooseWarGoal(_ goal: LimitedWarGoal, against other: String) {
        guard canIssueOrders(), let player, engines[selectedEra]?.chooseLimitedGoal(goal, as: player, against: other) == true else { return }
        commandRevision += 1
        changed()
    }

    func negotiatePeace(with other: String) {
        guard canIssueOrders(), let before = engine else { return }
        message = engines[selectedEra]?.negotiatePeace(with: other, campaign: campaign) ?? ""
        commandRevision += 1
        if let engine {
            enqueue(DispatchNotice.warNews(between: before, and: engine))
            present(GameMoment.between(before, and: engine))
            campaign?.refreshEvents(using: engine)
        }
        refreshDiplomaticNotice()
        changed()
    }

    func moveCrisisReserve(by change: Double) {
        guard canSpend(), engines[selectedEra]?.moveCrisisReserve(by: change) == true else { return }
        commandRevision += 1
        changed()
    }

    func warRestriction(with owner: String) -> String? {
        guard let engine else { return nil }
        return engine.warRestriction(as: engine.state.player, against: owner, campaign: campaign)
    }

    func changeRelation(with owner: String, gesture: DiplomaticGesture) {
        guard !choosingCountry, let selectedProvince, engine?.state.owners[selectedProvince] == owner,
              canIssueOrders() else { return }
        if gesture == .improve && !canSpend() { return }
        commandRevision += 1
        message = engines[selectedEra]?.perform(gesture, toward: owner, campaign: campaign) ?? ""
        if let engine { campaign?.refreshEvents(using: engine) }
        changed()
    }

    func compareProvinceInvestments() {
        guard showingConstruction, selectedProvince != nil else { return }
        constructionCityID = nil
        message = ""
        changed()
    }

    func construct(_ building: EconomicBuilding, in quotedProvince: Int? = nil, cityID: String? = nil, quotedCost: Int? = nil) {
        guard !choosingCountry, let selectedProvince, canSpend() else { return }
        let cities = engine?.theater.cities(in: selectedProvince) ?? []
        let activeCity = constructionCityID ?? (cities.count == 1 ? cities.first?.id : nil)
        let currentCity = quotedProvince == nil ? constructionCityID : activeCity
        if let quotedProvince {
            guard visible, showingConstruction, quotedProvince == selectedProvince, cityID == currentCity else { return }
        }
        if let quotedCost, engine?.constructionEstimate(building, in: selectedProvince, cityID: currentCity).cost != quotedCost {
            message = "İnşaat bedeli değişti. Güncel tutarı kontrol et."
            changed()
            return
        }
        commandRevision += 1
        message = engines[selectedEra]?.construct(building, in: selectedProvince, cityID: currentCity, campaign: campaign) ?? ""
        changed()
    }

    func commitRegionalPriority(_ kind: RegionalPriority) {
        guard let province = selectedProvince, let owner = player, canSpend(), let engine else { return }
        let valid = engine.regionalOption(kind, province: province, owner: owner, campaign: campaign).quote != nil
        message = engines[selectedEra]?.commitRegionalPriority(kind, province: province, as: owner, campaign: campaign) ?? ""
        if valid {
            commandRevision += 1
            let key = engine.theater.provinceIDsByKey.first { $0.value == province }?.key
            enqueue([DispatchNotice(day: day, title: "Bölgesel taahhüt kaydedildi", body: message, provinceKey: key)])
        }
        changed()
    }

    func recruit(_ kind: RegimentKind, displayed: RecruitmentQuote? = nil) {
        guard let selectedProvince, canSpend() else { return }
        if let displayed, displayed.owner != player || displayed.province != selectedProvince || displayed.kind != kind
            || displayed.cityID != (constructionCityID ?? engine?.recruitmentCity(in: selectedProvince)) { return }
        commandRevision += 1
        message = engines[selectedEra]?.recruit(kind, province: selectedProvince, cityID: constructionCityID,
                                                 quotedGold: displayed?.gold, orderToken: displayed?.orderToken, campaign: campaign) ?? ""
        changed()
    }

    func cancelTraining(_ id: Int, refund: TrainingRefund) {
        guard let owner = player else { return }
        if engines[selectedEra]?.cancelTraining(id, as: owner, expected: refund) == true {
            commandRevision += 1
            message = "Eğitim iptal edildi · +\(CampaignOpening.amount(refund.gold)) altın · +\(refund.manpower) insan gücü."
        } else {
            message = "Emir veya iade değişti. Güncel tutarı kontrol et."
        }
        changed()
    }

    func scout(_ army: Int, target: Int) {
        guard canIssueOrders() else { return }
        if engines[selectedEra]?.orderScout(army: army, target: target, campaign: campaign) == true {
            commandRevision += 1
            message = "Keşif başladı · Rapor \(day + MilitaryEngine.scoutDays). gün."
        } else {
            message = "Bu ordu şu anda hedefe keşif gönderemiyor."
        }
        changed()
    }

    func reinforce(_ army: Int) {
        guard canSpend() else { return }
        commandRevision += 1
        message = engines[selectedEra]?.reinforce(army, campaign: campaign) ?? ""
        changed()
    }

    func appoint(_ general: String?, to army: Int) {
        guard canIssueOrders() else { return }
        commandRevision += 1
        message = engines[selectedEra]?.appoint(general, to: army) ?? ""
        changed()
    }

    private func canSpend() -> Bool { acceptsPlayerCommand(spending: true) }

    private func canIssueOrders() -> Bool { acceptsPlayerCommand(spending: false) }

    private func acceptsPlayerCommand(spending: Bool) -> Bool {
        guard let engine else { return false }
        guard let issue = engine.commandIssue(as: engine.state.player, spending: spending, campaign: campaign) else { return true }
        message = issue
        changed()
        return false
    }
}
