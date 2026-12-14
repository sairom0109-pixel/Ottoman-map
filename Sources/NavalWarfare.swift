import CoreGraphics
import Foundation

/// Kıyı yapıları: 1 = Liman (askerler denize açılır), 2 = Liman + Tersane (donanma inşa edilir).
enum HarborBalance {
    struct Level {
        let title: String
        let cost: Int
        let days: Int
    }
    static let levels = [
        Level(title: "Liman", cost: 140, days: 12),
        Level(title: "Tersane", cost: 360, days: 26)
    ]
    /// Nakliye gemilerinin hızı (km/gün). Kara yürüyüşünden belirgin hızlıdır.
    static let transportSpeed = 260.0
    /// Kuşatılan limana inen ordunun, limanı tutan düşman donanmasının ateşinde kaybettiği oran.
    static let contestedLandingLoss = 0.22

    /// 1877'de var olan büyük limanlar ve tersaneler (yeni oyunun başlangıcı).
    static let historical: [String: Int] = [
        "city-0026": 2, // Dersaadet · Tersane-i Âmire
        "city-0140": 2, // Odessa
        "city-0107": 2, // Trieste
        "city-0089": 2, // Londra
        "city-0121": 2, // Marsilya
        "city-0119": 2, // Napoli
        "city-0031": 1, "city-0013": 1, "city-0043": 1, "city-0055": 1, "city-0069": 1, "city-0007": 1,
        "city-0044": 1, "city-0059": 1, "city-0063": 1, "city-0142": 1, "city-0036": 1, "city-0077": 1,
        "city-0033": 1, "city-0019": 1
    ]

    static func voyageDays(_ kilometers: Double, speed: Double) -> Int {
        max(2, Int(ceil(kilometers / speed)) + 1)
    }
}

enum ShipKind: String, Codable, CaseIterable, Identifiable {
    case ironclad, corvette

    var id: Self { self }

    var title: String {
        switch self {
        case .ironclad: "Zırhlı Firkateyn"
        case .corvette: "Buharlı Korvet"
        }
    }

    var summary: String {
        switch self {
        case .ironclad: "Ağır zırh ve toplar. Deniz muharebesinde ve kıyı bombardımanında çok güçlü."
        case .corvette: "Hızlı ve ucuz. Abluka ve kovalamaca için."
        }
    }

    var gold: Int { self == .ironclad ? 620 : 280 }
    var days: Int { self == .ironclad ? 36 : 20 }
    /// Gemiyi işleten mürettebat.
    var crew: Int { self == .ironclad ? 400 : 200 }
    /// Gemideki deniz piyadesi: çıkarma ile karaya iner, ordu olur.
    var marines: Int { self == .ironclad ? 500 : 300 }
    /// İnsan gücü bedeli: mürettebat + deniz piyadesi.
    var manpower: Int { crew + marines }
    var upkeep: Double { self == .ironclad ? 7 : 3.2 }
    /// Günlük ateş gücü (tam gövdeyle).
    var attack: Double { self == .ironclad ? 36 : 15 }
    /// Alınan hasar çarpanı: zırh hasarı azaltır.
    var armor: Double { self == .ironclad ? 0.5 : 0.9 }
    /// Kuşatmaya katılan bombardıman gücü (bir kuşatma topu alayı ≈ 9).
    var bombard: Double { self == .ironclad ? 12 : 4 }
    /// km/gün
    var speed: Double { self == .ironclad ? 240 : 320 }
}

struct MilitaryFleet: Codable, Identifiable, Equatable {
    let id: Int
    let owner: String
    let kind: ShipKind
    /// Gövde sağlamlığı, 0…100.
    var hull: Double
    /// Demirli olduğu (yoldaysa kalktığı) kıyı şehri.
    var port: String
    var voyage: CityMarch?
    /// Gemideki deniz piyadesi (nil: eski kayıt, tam kadro sayılır).
    var troops: Int? = nil

    var displayName: String { "\(kind.title) #\(id)" }
    var docked: Bool { voyage == nil }
    var power: Double { kind.attack * hull / 100 }
    var marines: Int { troops ?? kind.marines }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.owner == rhs.owner && lhs.kind == rhs.kind && lhs.hull == rhs.hull
            && lhs.port == rhs.port && lhs.troops == rhs.troops && lhs.voyage?.target == rhs.voyage?.target && lhs.voyage?.remaining == rhs.voyage?.remaining
    }
}

struct HarborProject: Codable {
    let owner: String
    let level: Int
    var remaining: Int
}

struct ShipOrder: Codable {
    let owner: String
    let kind: ShipKind
    var remaining: Int
}

extension MilitaryEngine {
    // MARK: Kıyı yapıları

    func isCoastal(_ city: String) -> Bool {
        theater.era == .historical && SeaChart.shared?.isCoastal(city) == true
    }

    func harborLevel(_ city: String) -> Int {
        guard isCoastal(city) else { return 0 }
        return state.harbors?[city] ?? HarborBalance.historical[city] ?? 0
    }

    /// `target`: 1 Liman, 2 Tersane (tersane limanı da içerir, doğrudan kurulabilir).
    func harborIssue(_ city: String, owner: String, target: Int? = nil, campaign: CampaignRun? = nil) -> String? {
        if let blocked = commandIssue(as: owner, spending: true, campaign: campaign) { return blocked }
        guard isCoastal(city) else { return "Yalnız deniz kıyısındaki şehirlere yapılabilir." }
        guard cityOwner(city) == owner else { return "Şehri kontrol etmiyorsun." }
        let level = harborLevel(city)
        let goal = target ?? level + 1
        guard (1...HarborBalance.levels.count).contains(goal) else { return "Liman ve tersane tamam." }
        guard goal > level else { return goal == 1 ? "Liman zaten var." : "Tersane zaten var." }
        if let pause = cityWorkPaused(city) { return pause }
        if state.harborProjects?[city] != nil { return "Kıyıda bir yapım zaten sürüyor." }
        return (state.treasuries[owner]?.gold ?? 0) < Double(HarborBalance.levels[goal - 1].cost) ? "Hazine yetersiz." : nil
    }

    mutating func buildHarbor(_ city: String, target: Int? = nil, as actor: String? = nil, campaign: CampaignRun? = nil) -> String {
        let owner = actor ?? state.player
        if let issue = harborIssue(city, owner: owner, target: target, campaign: campaign) { return issue }
        let level = (target ?? harborLevel(city) + 1) - 1
        let step = HarborBalance.levels[level]
        let name = HistoricalCityAtlas.citiesByID[city]?.name ?? city
        adjustGold(for: owner, by: -Double(step.cost), title: "\(name) · \(step.title) inşası")
        if state.harborProjects == nil { state.harborProjects = [:] }
        state.harborProjects?[city] = .init(owner: owner, level: level + 1, remaining: step.days)
        return "\(name) · \(step.title) inşaatı başladı, \(step.days) gün."
    }

    mutating func advanceHarbors() {
        for (city, var project) in (state.harborProjects ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard cityOwner(city) == project.owner else {
                state.harborProjects?.removeValue(forKey: city)
                continue
            }
            guard cityWorkPaused(city) == nil else { continue }
            project.remaining -= 1
            if project.remaining <= 0 {
                if state.harbors == nil { state.harbors = [:] }
                state.harbors?[city] = project.level
                state.harborProjects?.removeValue(forKey: city)
                if project.owner == state.player, let place = HistoricalCityAtlas.citiesByID[city] {
                    let title = HarborBalance.levels[project.level - 1].title
                    trainingNotices.append(.init(day: state.day, title: "\(title) tamamlandı",
                        body: project.level == 1
                            ? "\(place.name) limanı açıldı. Buradaki ordular artık denizden sefere çıkabilir."
                            : "\(place.name) tersanesi hazır. Şehrin Alay Kur ekranından zırhlı firkateyn ve korvet kurabilirsin.",
                        provinceKey: place.province, recipient: project.owner, cityID: city))
                }
            } else {
                state.harborProjects?[city] = project
            }
        }
    }

    // MARK: Gemi inşası

    func shipIssue(_ kind: ShipKind, at city: String, owner: String, campaign: CampaignRun? = nil) -> String? {
        if let blocked = commandIssue(as: owner, spending: true, campaign: campaign) { return blocked }
        guard cityOwner(city) == owner else { return "Şehri kontrol etmiyorsun." }
        guard harborLevel(city) >= 2 else { return "Donanma için bu şehirde tersane gerekli." }
        if let pause = cityWorkPaused(city) { return pause }
        if blockaded(city, for: owner) { return "Liman düşman donanmasının ablukasında." }
        if state.shipOrders?[city] != nil { return "Tersanede bir gemi zaten yapılıyor." }
        guard (state.fleets?.count ?? 0) < 512 else { return "Donanma sınırına ulaşıldı." }
        guard (state.treasuries[owner]?.gold ?? 0) >= Double(kind.gold) else { return "Hazine yetersiz." }
        guard (state.treasuries[owner]?.manpower ?? 0) >= kind.manpower else {
            return "İnsan gücü yetersiz: \(kind.manpower) gerekli (mürettebat ve deniz piyadesi)."
        }
        return nil
    }

    mutating func orderShip(_ kind: ShipKind, at city: String, as actor: String? = nil, campaign: CampaignRun? = nil) -> String {
        let owner = actor ?? state.player
        if let issue = shipIssue(kind, at: city, owner: owner, campaign: campaign) { return issue }
        let name = HistoricalCityAtlas.citiesByID[city]?.name ?? city
        adjustGold(for: owner, by: -Double(kind.gold), title: "\(name) tersanesi · \(kind.title)")
        state.treasuries[owner]?.manpower -= kind.manpower
        if state.shipOrders == nil { state.shipOrders = [:] }
        state.shipOrders?[city] = .init(owner: owner, kind: kind, remaining: kind.days)
        return "\(name) tersanesinde \(kind.title) kızağa kondu, \(kind.days) gün."
    }

    mutating func advanceShipyards() {
        for (city, var order) in (state.shipOrders ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard cityOwner(city) == order.owner, harborLevel(city) >= 2 else {
                state.shipOrders?.removeValue(forKey: city)
                continue
            }
            guard cityWorkPaused(city) == nil, !blockaded(city, for: order.owner) else { continue }
            order.remaining -= 1
            guard order.remaining <= 0 else {
                state.shipOrders?[city] = order
                continue
            }
            state.shipOrders?.removeValue(forKey: city)
            let id = max(state.nextFleet ?? 1, (state.fleets?.keys.max() ?? 0) + 1)
            state.nextFleet = id + 1
            if state.fleets == nil { state.fleets = [:] }
            state.fleets?[id] = MilitaryFleet(id: id, owner: order.owner, kind: order.kind, hull: 100, port: city,
                                              troops: order.kind.marines)
            if order.owner == state.player, let place = HistoricalCityAtlas.citiesByID[city] {
                trainingNotices.append(.init(day: state.day, title: "Donanma denize indi",
                    body: "\(order.kind.title) #\(id), \(order.kind.marines) deniz piyadesiyle \(place.name) tersanesinden denize indirildi. Seçip kıyı şehrine gönder, varınca Çıkarma Yap.",
                    provinceKey: place.province, recipient: order.owner, cityID: city))
            }
        }
    }

    // MARK: Donanmalar

    func fleets(of owner: String) -> [MilitaryFleet] {
        (state.fleets ?? [:]).values.filter { $0.owner == owner }.sorted { $0.id < $1.id }
    }

    func fleetsDocked(at city: String) -> [MilitaryFleet] {
        (state.fleets ?? [:]).values.filter { $0.docked && $0.port == city }.sorted { $0.id < $1.id }
    }

    /// Limanda düşman donanması var ve korumak için kendi donanman yok.
    func blockaded(_ city: String, for owner: String) -> Bool {
        let docked = fleetsDocked(at: city)
        return docked.contains { hostile(owner, $0.owner) } && !docked.contains { $0.owner == owner }
    }

    func fleetUpkeep(_ owner: String) -> Double {
        (state.fleets ?? [:]).values.reduce(0) { $0 + ($1.owner == owner ? $1.kind.upkeep : 0) }
    }

    /// Donanmanın demirleyebileceği yer: kendi limanı, tabi/metbuu limanı veya savaştaki düşmanın kıyısı (abluka).
    private func fleetMayDock(_ owner: String, at city: String) -> Bool {
        guard let holder = cityOwner(city), isCoastal(city) else { return false }
        if hostile(owner, holder) { return true }
        let friendly = holder == owner || state.vassals?[holder] == owner || state.vassals?[owner] == holder
        return friendly && harborLevel(city) >= 1
    }

    func fleetPlan(_ fleet: MilitaryFleet, to city: String) -> CityMarch? {
        guard fleet.port != city || fleet.voyage != nil, fleetMayDock(fleet.owner, at: city),
              let voyage = SeaChart.shared?.voyage(from: fleet.port, to: city) else { return nil }
        let days = HarborBalance.voyageDays(voyage.kilometers, speed: fleet.kind.speed)
        return CityMarch(target: city, route: [], days: days, remaining: days, departurePhase: 0,
                         waypoints: voyage.points, naval: true)
    }

    func fleetIssue(_ fleet: MilitaryFleet, to city: String) -> String {
        let name = HistoricalCityAtlas.citiesByID[city]?.name ?? city
        guard isCoastal(city) else { return "\(name) kıyıda değil. Donanma için bir kıyı şehri seç." }
        guard fleet.port != city else { return "Donanma zaten \(name) limanında." }
        guard SeaChart.shared?.sameSea(fleet.port, city) == true else { return "\(name) başka bir denizde; deniz yolu yok." }
        guard let holder = cityOwner(city) else { return "Hedef bir kıyı şehri olmalı." }
        if holder != fleet.owner && !hostile(fleet.owner, holder) {
            return "\(name), barışta olduğun \(ownerName(holder)) limanı. Donanma ancak kendi limanına veya düşman kıyısına gider."
        }
        return "\(name) şehrinde liman yok. Donanma kendi kıyında yalnız limana demirler."
    }

    mutating func orderFleet(_ id: Int, to city: String, dayProgress: Double = 0,
                             as actor: String? = nil, campaign: CampaignRun? = nil) -> OrderResult {
        guard let fleet = state.fleets?[id], fleet.owner == (actor ?? state.player) else { return .rejected("Önce kendi donanmanı seç.") }
        if let issue = commandIssue(as: fleet.owner, campaign: campaign) { return .rejected(issue) }
        guard fleet.docked else { return .rejected("Donanma yolda; limana varınca yeni emir verebilirsin.") }
        guard var plan = fleetPlan(fleet, to: city) else { return .rejected(fleetIssue(fleet, to: city)) }
        plan = CityMarch(target: plan.target, route: [], days: plan.days, remaining: plan.days,
                         departurePhase: min(1, max(0, dayProgress)), waypoints: plan.waypoints, naval: true)
        state.fleets?[id]?.voyage = plan
        return .accepted(firstLegDays: plan.days)
    }

    /// En yakın kendi limanı (aynı denizde), yoksa nil.
    private func nearestHaven(for fleet: MilitaryFleet) -> String? {
        guard let chart = SeaChart.shared, let here = HistoricalCityAtlas.citiesByID[fleet.port]?.selectionPoint else { return nil }
        return HistoricalCityAtlas.citiesByID.keys.filter { city in
            city != fleet.port && cityOwner(city) == fleet.owner && harborLevel(city) >= 1 && chart.sameSea(fleet.port, city)
                && !blockaded(city, for: fleet.owner)
        }.min { a, b in
            let pa = HistoricalCityAtlas.citiesByID[a]!.selectionPoint, pb = HistoricalCityAtlas.citiesByID[b]!.selectionPoint
            let da = hypot(pa.x - here.x, pa.y - here.y), db = hypot(pb.x - here.x, pb.y - here.y)
            return da == db ? a < b : da < db
        }
    }

    /// Donanmayı en yakın kendi limanına çeker; liman yoksa batar/dağılır. Dönüş: donanma kaldı mı.
    @discardableResult
    private mutating func withdrawFleet(_ id: Int) -> Bool {
        guard var fleet = state.fleets?[id] else { return false }
        guard let haven = nearestHaven(for: fleet), var plan = fleetPlan(fleet, to: haven) else {
            state.fleets?.removeValue(forKey: id)
            return false
        }
        plan = CityMarch(target: plan.target, route: [], days: plan.days, remaining: plan.days, departurePhase: 0,
                         waypoints: plan.waypoints, naval: true)
        fleet.voyage = plan
        state.fleets?[id] = fleet
        return true
    }

    mutating func advanceFleets() {
        for id in (state.fleets ?? [:]).keys.sorted() {
            guard var fleet = state.fleets?[id] else { continue }
            if var voyage = fleet.voyage {
                voyage.remaining -= 1
                if voyage.remaining > 0 {
                    fleet.voyage = voyage
                } else {
                    fleet.voyage = nil
                    fleet.port = voyage.target
                    if fleet.owner == state.player, landingIssue(fleet) == nil, let place = HistoricalCityAtlas.citiesByID[fleet.port] {
                        trainingNotices.append(.init(day: state.day, title: "Donanma düşman kıyısında",
                            body: "\(fleet.displayName), \(place.name) önlerine vardı. Donanmayı seçip Çıkarma Yap ile \(fleet.marines) deniz piyadesini karaya çıkarabilirsin.",
                            provinceKey: place.province, recipient: fleet.owner, cityID: fleet.port))
                    }
                }
                state.fleets?[id] = fleet
                continue
            }
            let holder = cityOwner(fleet.port)
            // Barış yapıldı veya liman el değiştirdi: yabancı limandaki donanma çekilir.
            if holder != fleet.owner, !fleetMayDock(fleet.owner, at: fleet.port) {
                withdrawFleet(id)
                continue
            }
            if holder == fleet.owner, !blockaded(fleet.port, for: fleet.owner) {
                let repair = harborLevel(fleet.port) >= 2 ? 6.0 : harborLevel(fleet.port) >= 1 ? 3.0 : 0
                fleet.hull = min(100, fleet.hull + repair)
                // Kendi limanında boşalan deniz piyadesi kadrosu insan gücünden yavaşça dolar.
                let missing = fleet.kind.marines - fleet.marines
                if missing > 0, harborLevel(fleet.port) >= 1 {
                    let draft = min(missing, 60, state.treasuries[fleet.owner]?.manpower ?? 0)
                    if draft > 0 {
                        state.treasuries[fleet.owner]?.manpower -= draft
                        fleet.troops = fleet.marines + draft
                    }
                }
                state.fleets?[id] = fleet
            }
        }
    }

    /// Aynı limanda karşılaşan düşman donanmaları her gün çarpışır; kıyı kalesi de düşman gemilerini döver.
    mutating func resolveNavalBattles() {
        let docked = (state.fleets ?? [:]).values.filter(\.docked)
        let byPort = Dictionary(grouping: docked, by: \.port)
        for city in byPort.keys.sorted() {
            guard let present = byPort[city], let holder = cityOwner(city) else { continue }
            var damage: [Int: Double] = [:]
            for fleet in present {
                let targets = present.filter { hostile($0.owner, fleet.owner) }
                guard !targets.isEmpty else { continue }
                // Ateş, düşman gemilerine eşit dağılır; zırh hasarı azaltır. Küçük gün oynaması sonucu tekdüze kılmaz.
                for target in targets {
                    let swing = 0.85 + Double((state.day &* 31 &+ fleet.id &* 17 &+ target.id) % 31) / 100
                    damage[target.id, default: 0] += fleet.power * 0.75 * target.kind.armor * swing / Double(targets.count)
                }
            }
            // Kıyı kalesi: düşman gemilerine kale seviyesine göre ateş eder.
            let fort = Double(cityFortLevel(city))
            if fort > 0 {
                for fleet in present where hostile(holder, fleet.owner) {
                    damage[fleet.id, default: 0] += fort * 2.2 * fleet.kind.armor
                }
            }
            guard !damage.isEmpty else { continue }
            let owners = Set(present.map(\.owner))
            for id in damage.keys.sorted() {
                guard var fleet = state.fleets?[id] else { continue }
                fleet.hull = max(0, fleet.hull - (damage[id] ?? 0))
                let place = HistoricalCityAtlas.citiesByID[city]
                if fleet.hull <= 0.5 {
                    state.fleets?.removeValue(forKey: id)
                    for watcher in owners where watcher == state.player {
                        let mine = fleet.owner == watcher
                        trainingNotices.append(.init(day: state.day, title: mine ? "Gemimiz battı" : "Düşman gemisi batırıldı",
                            body: "\(place?.name ?? city) önlerinde \(ownerName(fleet.owner)) \(fleet.displayName) battı.",
                            provinceKey: place?.province, recipient: watcher, cityID: city))
                    }
                    continue
                }
                state.fleets?[id] = fleet
                // Ağır yaralı ve karşısında hâlâ düşman varsa en yakın kendi limanına çekilir.
                let threatened = present.contains { hostile($0.owner, fleet.owner) && state.fleets?[$0.id] != nil }
                    || (fort > 0 && hostile(holder, fleet.owner))
                if fleet.hull < 25, threatened, withdrawFleet(id), fleet.owner == state.player {
                    trainingNotices.append(.init(day: state.day, title: "Donanma geri çekiliyor",
                        body: "\(fleet.displayName) ağır hasarla \(place?.name ?? city) önlerinden çekildi.",
                        provinceKey: place?.province, recipient: fleet.owner, cityID: city))
                }
            }
        }
    }

    /// Kuşatmaya kıyıdan katılan donanma ateşi (kuşatan tarafın demirli gemileri).
    func navalBombardment(at city: String, by attacker: String) -> Double {
        fleetsDocked(at: city).reduce(0) { $0 + ($1.owner == attacker ? $1.kind.bombard * $1.hull / 100 : 0) }
    }

    /// Şehir düştü: eski sahibin oradaki gemileri en yakın limana kaçar, tersane işleri durur.
    mutating func harborCaptured(_ city: String, from holder: String) {
        state.shipOrders?.removeValue(forKey: city)
        state.harborProjects?.removeValue(forKey: city)
        for fleet in fleetsDocked(at: city) where fleet.owner == holder {
            withdrawFleet(fleet.id)
        }
    }

    // MARK: Çıkarma

    func landingIssue(_ fleet: MilitaryFleet) -> String? {
        guard fleet.docked else { return "Donanma yolda; önce bir kıyı şehrine varmalı." }
        guard fleet.marines >= 50 else { return "Gemide çıkarma yapacak asker yok." }
        guard let holder = cityOwner(fleet.port), let province = theater.province(forCity: fleet.port) else {
            return "Burada karaya çıkılamaz."
        }
        guard holder != fleet.owner else { return "Çıkarma için donanmayı savaştığın bir ülkenin kıyı şehrine gönder." }
        guard hostile(fleet.owner, holder) else { return "Barışta olduğun ülkenin kıyısına çıkılamaz." }
        guard state.armies.count < 4000, theater.territories[province] != nil else { return "Şu anda karaya çıkılamaz." }
        return nil
    }

    /// Gemideki deniz piyadesi karaya çıkar ve şehirde bir ordu olur; düşman şehrindeyse kuşatma başlar.
    @discardableResult
    mutating func landTroops(_ id: Int, as actor: String? = nil, campaign: CampaignRun? = nil) -> String {
        guard var fleet = state.fleets?[id], fleet.owner == (actor ?? state.player) else { return "Önce kendi donanmanı seç." }
        if let issue = commandIssue(as: fleet.owner, campaign: campaign) { return issue }
        if let issue = landingIssue(fleet) { return issue }
        guard let province = theater.province(forCity: fleet.port), let holder = cityOwner(fleet.port) else { return "Burada karaya çıkılamaz." }
        var remaining = fleet.marines
        var regiments: [Regiment] = []
        while remaining >= 50 {
            var regiment = Regiment(.regular)
            regiment.strength = min(RegimentKind.regular.stats.manpower, remaining)
            regiment.foundingCityID = fleet.port
            remaining -= regiment.strength
            regiments.append(regiment)
        }
        let armyID = state.nextArmy
        state.nextArmy += 1
        var army = MilitaryArmy(id: armyID, owner: fleet.owner, province: province, regiments: regiments, stationCity: fleet.port)
        let contested = hostile(fleet.owner, holder)
        if contested { landingLoss(&army, at: fleet.port) }
        state.armies[armyID] = army
        fleet.troops = remaining
        state.fleets?[id] = fleet
        let name = HistoricalCityAtlas.citiesByID[fleet.port]?.name ?? fleet.port
        let soldiers = army.strength.formatted(.number.locale(Locale(identifier: "tr_TR")))
        return contested
            ? "Çıkarma! \(soldiers) deniz piyadesi \(name) kıyısına indi, kuşatma başlıyor (Ordu #\(armyID))."
            : "\(soldiers) deniz piyadesi \(name) limanında karaya çıktı (Ordu #\(armyID))."
    }

    // MARK: Denizden asker taşıma

    /// Limanlı kendi şehrinden kıyı şehrine deniz seferi. Ordu kara yolundaki gibi şehirde bekliyor olmalı.
    func seaMarchPlan(_ army: MilitaryArmy, to city: String) -> CityMarch? {
        guard theater.era == .historical, army.movement == nil, army.cityMarch == nil,
              let origin = effectiveStation(army), origin != city, cityOwner(origin) == army.owner,
              harborLevel(origin) >= 1, !blockaded(origin, for: army.owner), isCoastal(city),
              let holder = cityOwner(city), holder == army.owner || hostile(army.owner, holder),
              let voyage = SeaChart.shared?.voyage(from: origin, to: city) else { return nil }
        let days = HarborBalance.voyageDays(voyage.kilometers, speed: HarborBalance.transportSpeed)
        guard (1...365).contains(days) else { return nil }
        return CityMarch(target: city, route: [], days: days, remaining: days, departurePhase: 0,
                         waypoints: voyage.points, naval: true)
    }

    /// Deniz yolunun neden kapalı olduğu (kara yolu da yoksa oyuncuya söylenir).
    func seaMarchHint(_ army: MilitaryArmy, to city: String) -> String? {
        guard theater.era == .historical, isCoastal(city) else { return nil }
        guard let origin = effectiveStation(army), isCoastal(origin) else {
            return "Deniz yolu için ordu önce limanlı bir kıyı şehrine gitmeli."
        }
        if harborLevel(origin) < 1 { return "Denizden gitmek için \(HistoricalCityAtlas.citiesByID[origin]?.name ?? origin) şehrine liman inşa et." }
        if blockaded(origin, for: army.owner) { return "Liman düşman donanmasının ablukasında; denize çıkılamıyor." }
        if SeaChart.shared?.sameSea(origin, city) != true { return "Hedef başka bir denizde; gemiyle ulaşılamıyor." }
        return nil
    }

    /// Deniz çıkarması: hedef liman düşman donanmasının elindeyse inen ordu kayıp verir.
    func landingLoss(_ army: inout MilitaryArmy, at city: String) {
        guard blockaded(city, for: army.owner) else { return }
        for index in army.regiments.indices {
            let lost = Int((Double(army.regiments[index].strength) * HarborBalance.contestedLandingLoss).rounded())
            army.regiments[index].strength = max(1, army.regiments[index].strength - lost)
        }
    }

    static func validNaval(_ state: MilitaryState, theater: MilitaryTheater, owners: Set<String>) -> Bool {
        let cities = HistoricalCityAtlas.citiesByID
        let fleets = state.fleets ?? [:]
        return (state.harbors ?? [:]).allSatisfy { cities[$0.key] != nil && (0...HarborBalance.levels.count).contains($0.value) }
            && (state.harborProjects ?? [:]).allSatisfy { cities[$0.key] != nil && owners.contains($0.value.owner)
                && (1...HarborBalance.levels.count).contains($0.value.level) && (1...365).contains($0.value.remaining) }
            && (state.shipOrders ?? [:]).allSatisfy { cities[$0.key] != nil && owners.contains($0.value.owner)
                && (1...365).contains($0.value.remaining) }
            && fleets.count <= 512 && (state.nextFleet ?? 1) > (fleets.keys.max() ?? 0)
            && fleets.allSatisfy { key, fleet in
                key == fleet.id && owners.contains(fleet.owner) && cities[fleet.port] != nil
                    && fleet.hull.isFinite && (0...100).contains(fleet.hull)
                    && (0...fleet.kind.marines).contains(fleet.marines)
                    && (fleet.voyage.map { voyage in
                        cities[voyage.target] != nil && (1...365).contains(voyage.days)
                            && (1...voyage.days).contains(voyage.remaining) && (voyage.waypoints?.count ?? 0) <= 400
                    } ?? true)
            }
    }
}
