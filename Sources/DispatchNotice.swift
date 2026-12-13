import Foundation

struct DispatchNotice: Codable, Identifiable, Equatable {
    let id: UUID
    let day: Int
    let title: String
    let body: String
    let provinceKey: String?
    let diplomaticRequestID: String?
    let armyID: Int?
    let recipient: String?
    let cityID: String?

    init(day: Int, title: String, body: String, provinceKey: String? = nil, diplomaticRequestID: String? = nil,
         armyID: Int? = nil, recipient: String? = nil, cityID: String? = nil) {
        id = UUID()
        self.day = day
        self.title = title
        self.body = body
        self.provinceKey = provinceKey
        self.diplomaticRequestID = diplomaticRequestID
        self.armyID = armyID
        self.recipient = recipient
        self.cityID = cityID
    }

    static func diplomatic(_ request: DiplomaticRequest, using engine: MilitaryEngine) -> Self {
        let sender = engine.ownerName(request.sender)
        let cost = engine.requestCost(request)
        let subject: String
        switch request.kind {
        case .assurance:
            subject = "\(sender), kabulden itibaren \(DiplomaticRequest.assuranceDays) gün karşılıklı saldırmazlık ve diplomatik itirazdan kaçınma istiyor. İşlem bedeli \(CampaignOpening.amount(cost)) altın."
        case .peace:
            let reason = request.peaceReason?.title ?? "Savaşın sona ermesi isteniyor"
            let terms = request.peaceTerms.map {
                "\(engine.ownerName($0.payer)), \(engine.ownerName($0.recipient)) hazinesine \($0.interval) günde bir \(CampaignOpening.amount($0.installmentGold)) altın ödeyecek. Taksit sayısı \($0.installments)."
            } ?? "Teklif tazminat içermiyor."
            subject = "\(sender) barış istiyor. \(reason). \(terms) Kabul halinde ateşkes \(DiplomaticRequest.assuranceDays) gün sürecek."
        case .trade:
            if let id = request.offerID, let quote = engine.offerQuote(id) {
                subject = "\(sender), \(quote.route.title) sözleşmesini \(CampaignOpening.amount(cost)) altın peşin bedelle ve \(quote.route.duration) tahsilat günü için öneriyor."
            } else {
                subject = "\(sender) bir ticaret görüşmesi istiyor. Görüşme hazinede bir hareket veya gelir başlatmaz."
            }
        }
        return .init(day: request.day, title: request.kind.title, body: "\(subject) Son yanıt günü \(request.deadline).",
                     diplomaticRequestID: request.id)
    }

    static func warNews(between previous: MilitaryEngine, and current: MilitaryEngine) -> [Self] {
        let player = current.state.player
        return previous.state.wars.symmetricDifference(current.state.wars)
            .filter { $0.first == player || $0.second == player }
            .sorted { ($0.first, $0.second) < ($1.first, $1.second) }
            .map { pair in
                let other = pair.first == player ? pair.second : pair.first
                let name = current.ownerName(other)
                guard current.state.wars.contains(pair) else {
                    let until = current.relationRecord(pair).armisticeUntil
                    let deadline = until.map { " Ateşkes \($0). günün sonuna kadar yürürlükte." } ?? ""
                    return .init(day: current.state.day, title: "Barış haberi", body: "\(name) ile barış yapıldı.\(deadline)")
                }
                let plan = current.relationRecord(pair).warPlan
                let cause: String
                if let plan, let region = current.territoryName(in: plan.province), plan.objective != .defend {
                    cause = switch plan.objective {
                    case .recover: " \(region) üzerinde eski yönetim hakkını gerekçe gösterdi."
                    case .ambition: " \(region) üzerinde toprak iddiasını gerekçe gösterdi."
                    default: " \(region) üzerindeki sınır ihtilafını gerekçe gösterdi."
                    }
                } else {
                    cause = ""
                }
                return .init(day: current.state.day, title: "Savaş ilanı", body: "\(name) savaş ilan etti.\(cause)")
            }
    }

    // Oyuncunun taraf olmadığı savaşlar, barışlar ve el değiştiren topraklar.
    static func worldNews(between previous: MilitaryEngine, and current: MilitaryEngine) -> [Self] {
        let player = current.state.player
        var notices = previous.state.wars.symmetricDifference(current.state.wars)
            .filter { $0.first != player && $0.second != player }
            .sorted { ($0.first, $0.second) < ($1.first, $1.second) }
            .map { pair -> Self in
                guard current.state.wars.contains(pair) else {
                    return .init(day: current.state.day, title: "Dünyadan barış haberi",
                                 body: "\(current.ownerName(pair.first)) ile \(current.ownerName(pair.second)) barış yaptı.")
                }
                let attacker = current.relationRecord(pair).warPlan?.attacker ?? pair.first
                let defender = attacker == pair.first ? pair.second : pair.first
                return .init(day: current.state.day, title: "Dünyadan savaş haberi",
                             body: "\(current.ownerName(attacker)), \(current.ownerName(defender)) üzerine savaş ilan etti.")
            }
        for (province, owner) in current.state.owners.sorted(by: { $0.key < $1.key }) {
            guard let before = previous.state.owners[province], before != owner, before != player, owner != player else { continue }
            let name = current.territoryName(in: province) ?? "Bölge"
            notices.append(.init(day: current.state.day, title: "Dünya haritası değişti",
                                 body: "\(name) artık \(current.ownerName(owner)) yönetiminde."))
        }
        return notices
    }

    static func issued(between previous: MilitaryEngine, and current: MilitaryEngine) -> [Self] {
        let player = current.state.player
        var notices = warNews(between: previous, and: current)
        if current.state.day > previous.state.day {
            notices += current.state.scoutNotices ?? []
            notices += current.trainingNotices.filter { $0.recipient == player }
        }
        func record(_ title: String, _ text: String, provinceKey: String? = nil) {
            notices.append(Self(day: current.state.day, title: title, body: text, provinceKey: provinceKey))
        }
        func key(for province: Int) -> String? {
            current.theater.provinceIDsByKey.first { $0.value == province }?.key
        }
        for outcome in current.state.regionalOutcomes ?? [] where outcome.owner == player && outcome.day > previous.state.day {
            let name = current.territoryName(in: outcome.province) ?? "Vilayet"
            record("Bölgesel taahhüt kapandı", "\(name) · \(outcome.text)", provinceKey: key(for: outcome.province))
        }
        for (province, battle) in current.state.battles.sorted(by: { $0.key < $1.key })
        where battle.attacker == player || battle.defender == player {
            let before = previous.activeBattle(in: province)
            let name = current.territoryName(in: province) ?? "Bölge"
            if battle.winner == nil && before == nil {
                record("Muharebe başladı", "\(name) bölgesinde birliklerin çatışmaya girdi.", provinceKey: key(for: province))
            } else if let winner = battle.winner, before != nil || previous.state.battles[province]?.winner != winner {
                let report = winner == player ? "Birliklerin sahada üstün geldi."
                    : winner.isEmpty ? "İki taraf da sahadan çekildi." : "Birliklerin sahayı terk etti."
                record("Muharebe sona erdi", "\(name) bölgesindeki çatışma sona erdi. \(report)", provinceKey: key(for: province))
            }
        }
        if current.state.day > previous.state.day, current.theater.era == .historical {
            let changes = Set((current.state.cityOwners ?? [:]).keys)
                .union((previous.state.cityOwners ?? [:]).keys)
                .union((current.state.citySieges ?? [:]).keys)
            for cityID in changes.sorted() {
                guard let city = HistoricalCityAtlas.citiesByID[cityID], let owner = current.cityOwner(cityID) else { continue }
                let previousOwner = previous.cityOwner(cityID)
                if previousOwner != owner && (owner == player || previousOwner == player) {
                    let cancelled = previous.state.cityFortProjects?[cityID] != nil ? " Kale projesi kapandı." : ""
                    notices.append(.init(day: current.state.day, title: owner == player ? "Şehir alındı" : "Şehir kaybedildi",
                        body: "\(city.name) artık \(current.ownerName(owner)) yönetiminde.\(cancelled)",
                        provinceKey: city.province, cityID: cityID))
                } else if let siege = current.state.citySieges?[cityID], previous.state.citySieges?[cityID] == nil,
                          owner == player || siege.attacker == player {
                    notices.append(.init(day: current.state.day, title: "Şehir kuşatılıyor",
                        body: "\(city.name) · Kale seviyesi \(current.cityFortLevel(cityID)).",
                        provinceKey: city.province, cityID: cityID))
                }
            }
        }
        for (province, owner) in current.state.owners.sorted(by: { $0.key < $1.key }) {
            let before = previous.state.owners[province]
            if before != owner && (before == player || owner == player) {
                let name = current.territoryName(in: province) ?? "Bölge"
                record(owner == player ? "Bölge ele geçirildi" : "Bölge kaybedildi",
                       "\(name) artık \(current.ownerName(owner)) yönetiminde.", provinceKey: key(for: province))
            }
        }
        for province in (current.state.buildings ?? [:]).keys.sorted()
        where current.state.owners[province] == player {
            let levels = current.state.buildings?[province] ?? [:]
            let oldLevels = previous.state.buildings?[province] ?? [:]
            for building in EconomicBuilding.allCases where (levels[building] ?? 0) > (oldLevels[building] ?? 0) {
                let level = levels[building] ?? 0
                let name = current.territoryName(in: province) ?? "Bölge"
                let income = Double(level) * current.constructionEstimate(building, in: province).treasuryDailyGain
                record("İnşaat tamamlandı", "\(name) bölgesinde \(building.name(in: current.theater.era)) \(level). seviyeye ulaştı. Hazinenin bu binadan günlük geliri \(CampaignOpening.amount(income)) altın.", provinceKey: key(for: province))
            }
        }
        for cityID in (current.state.cityBuildings ?? [:]).keys.sorted() {
            guard let city = HistoricalCityAtlas.citiesByID[cityID],
                  let province = current.theater.province(forCity: cityID),
                  current.state.owners[province] == player else { continue }
            let levels = current.cityBuildingLevels(cityID)
            let previousLevels = previous.cityBuildingLevels(cityID)
            for building in EconomicBuilding.allCases where levels[building, default: 0] > previousLevels[building, default: 0] {
                let level = levels[building, default: 0]
                let income = Double(level) * current.constructionEstimate(building, in: province, cityID: cityID).treasuryDailyGain
                record("İnşaat tamamlandı",
                       "\(city.name) · \(building.name(in: current.theater.era)) \(level). seviyeye ulaştı. Sonraki tahsilattan itibaren hazineye günlük \(CampaignOpening.amount(income)) altın.",
                       provinceKey: key(for: province))
            }
        }
        for posting in current.state.finance?.postings ?? []
        where posting.day == current.state.day && (posting.kind == .debt || posting.kind == .indemnity) {
            record(posting.title, posting.detail)
        }
        let day = current.state.day
        for (key, contract) in (current.state.finance?.contracts ?? [:]).sorted(by: { $0.key < $1.key })
        where contract.route.owner == player && (contract.firstDay...contract.lastDay).contains(day) {
            let route = contract.route
            let prior = previous.state.finance?.contracts[key]
            if let issue = contract.lastInterruption, prior?.lastInterruption == nil {
                record("Ticaret kesintisi", "\(route.title) · \(issue) Bugün gümrük tahsil edilmedi.", provinceKey: route.province)
            } else if contract.lastInterruption == nil, prior?.lastInterruption != nil {
                record("Ticaret yeniden açıldı", "\(route.title) · Gümrük tahsilatı bugün yeniden başladı.", provinceKey: route.province)
            }
            if day == contract.lastDay {
                let net = CampaignOpening.amount(contract.netRevenue)
                record("Ticaret sözleşmesinin vadesi doldu", "\(route.title) · \(contract.collectedDays) tahsilat, \(contract.interruptionDays(asOf: day)) kesinti günü. Merkeze \(net) altın aktarıldı.", provinceKey: route.province)
            }
        }
        return notices
    }
}
