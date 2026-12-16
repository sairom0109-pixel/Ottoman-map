import Foundation
import CoreGraphics

struct CityMarch: Codable {
    let target: String
    let route: [Int]
    let days: Int
    var remaining: Int
    let departurePhase: Double
    /// Deniz seferi: haritada izlenen yol (kalkış şehri → deniz → varış şehri).
    var waypoints: [CGPoint]? = nil
    var naval: Bool? = nil

    func visualProgress(at phase: Double) -> Double {
        let start = remaining == days ? departurePhase : 0
        let fraction = max(0, min(1, (phase - start) / max(0.000001, 1 - start)))
        return (Double(days - remaining) + fraction) / Double(max(1, days))
    }
}

struct CityFortProject: Codable {
    let owner: String
    let level: Int
    var remaining: Int
}

enum CityFortBalance {
    struct Level {
        let title: String
        let cost: Int
        let days: Int
        let defense: Double
    }
    static let levels = [
        Level(title: "Şehir Kalesi", cost: 0, days: 0, defense: 1),
        Level(title: "Tahkim Edilmiş Kale", cost: 80, days: 10, defense: 1.5),
        Level(title: "Müstahkem Kale", cost: 145, days: 16, defense: 2)
    ]

    static func baselineLevel(terrain: MilitaryTerrain, glacial: Bool = false) -> Int {
        terrain == .desert || glacial ? 0 : 1
    }

    static func gain(level: Int, power: Double, coverage: Double) -> Double {
        let base = 5 + power * 1.5
        return base / levels[max(0, min(2, level - 1))].defense * (0.25 + 0.75 * coverage)
    }
}

extension MilitaryEngine {
    func cityOwner(_ city: String) -> String? {
        guard let province = theater.province(forCity: city) else { return nil }
        return state.cityOwners?[city] ?? state.owners[province]
    }

    func cityControl(in province: Int) -> [String: Int] {
        theater.cities(in: province).reduce(into: [:]) { counts, city in
            if let owner = cityOwner(city.id) { counts[owner, default: 0] += 1 }
        }
    }

    func fullyControls(_ province: Int, as owner: String) -> Bool {
        let cities = theater.cities(in: province)
        return cities.isEmpty ? state.owners[province] == owner : cities.allSatisfy { cityOwner($0.id) == owner }
    }

    // Bir iki şehirli vilayet bütün şehirleriyle düşer. Büyük vilayette merkez şehir ve şehirlerin yarısı yeter;
    // geri kalanı teslim olur, ordu her şehri tek tek dolaşmak zorunda kalmaz.
    func provinceFalls(_ province: Int, to owner: String) -> Bool {
        let cities = theater.cities(in: province)
        guard cities.count > 2 else { return fullyControls(province, as: owner) }
        guard let seat = theater.defaultCity(in: province), cityOwner(seat) == owner else { return false }
        return cities.filter { cityOwner($0.id) == owner }.count * 2 >= cities.count
    }

    func cityFortLevel(_ city: String) -> Int {
        guard let record = HistoricalCityAtlas.citiesByID[city], let province = theater.province(forCity: city),
              let terrain = record.terrain ?? theater.territories[province]?.terrain else { return 0 }
        return state.cityForts?[city] ?? CityFortBalance.baselineLevel(terrain: terrain, glacial: record.glacial == true)
    }

    func cityWorkPaused(_ city: String) -> String? {
        if let battle = state.cityBattles?[city], battle.winner == nil { return "Şehirde muharebe" }
        if state.citySieges?[city] != nil { return "Şehir kuşatma altında" }
        return nil
    }

    func fortUpgradeIssue(_ city: String, owner: String, campaign: CampaignRun? = nil) -> String? {
        if let blocked = commandIssue(as: owner, spending: true, campaign: campaign) { return blocked }
        guard cityOwner(city) == owner else { return "Şehri kontrol etmiyorsun." }
        let level = cityFortLevel(city)
        guard level > 0 else { return "Çöl veya buzul arazisinde şehir kalesi yok." }
        guard level < CityFortBalance.levels.count else { return "Kale en yüksek seviyede." }
        if let pause = cityWorkPaused(city) { return pause }
        if state.cityFortProjects?[city] != nil { return "Kale yükseltmesi sürüyor." }
        return (state.treasuries[owner]?.gold ?? 0) < Double(CityFortBalance.levels[level].cost) ? "Hazine yetersiz." : nil
    }

    mutating func upgradeCityFort(_ city: String, campaign: CampaignRun? = nil) -> String {
        let owner = state.player
        if let issue = fortUpgradeIssue(city, owner: owner, campaign: campaign) { return issue }
        let level = cityFortLevel(city)
        let upgrade = CityFortBalance.levels[level]
        adjustGold(for: owner, by: -Double(upgrade.cost), title: "\(HistoricalCityAtlas.citiesByID[city]?.name ?? city) · Kale yükseltmesi")
        if state.cityFortProjects == nil { state.cityFortProjects = [:] }
        state.cityFortProjects?[city] = .init(owner: owner, level: level + 1, remaining: upgrade.days)
        return "Kale yükseltmesi başladı · \(upgrade.days) gün."
    }

    mutating func advanceCityForts() {
        for (city, var project) in (state.cityFortProjects ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard cityOwner(city) == project.owner else {
                state.cityFortProjects?.removeValue(forKey: city)
                continue
            }
            guard cityWorkPaused(city) == nil else { continue }
            project.remaining -= 1
            if project.remaining <= 0 {
                if state.cityForts == nil { state.cityForts = [:] }
                state.cityForts?[city] = project.level
                state.cityFortProjects?.removeValue(forKey: city)
            } else {
                state.cityFortProjects?[city] = project
            }
        }
    }

    func effectiveStation(_ army: MilitaryArmy) -> String? {
        if let city = army.stationCity { return city }
        if let commission = army.commission, commission.atFoundingCity { return commission.cityID }
        return theater.defaultCity(in: army.province)
    }

    /// Ham çokgen verisi yalnız aşağıdaki yollar kurulurken kullanılır, sonra bellekten bırakılır (~75 MB).
    private static func loadWalkingGeometry() -> [String: [[[Double]]]] {
        guard let url = Bundle.module.url(forResource: "historical_shapes_1877", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let geometry = try? JSONDecoder().decode(HistoricalAtlas.Geometry.self, from: data) else { return [:] }
        return geometry.regions.merging(modernWalkingGeometry()) { historical, _ in historical }
    }
    /// 2026 ülkeleri: map_data.json çokgenleri, oyun anahtarıyla (ISO kodu veya "region-<id>").
    private static func modernWalkingGeometry() -> [String: [[[Double]]]] {
        struct Region: Decodable { let id: Int; let code: String?; let name: String; let polygons: [[[[Double]]]] }
        guard let url = Bundle.module.url(forResource: "map_data", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let regions = try? JSONDecoder().decode([Region].self, from: data) else { return [:] }
        var result: [String: [[[Double]]]] = [:]
        for region in regions {
            let code = region.code == "AUS" && region.name != "Australia" ? nil : region.code
            // Dış halkalar kara parçasıdır; delikler (göller) yürüyüşte engel sayılmaz.
            result[code ?? "region-\(region.id)", default: []] += region.polygons.compactMap(\.first)
        }
        return result
    }
    private struct WalkingMap {
        let land: [String: CGPath]
        let pieces: [String: [CGPath]]
        let edges: [String: [SIMD4<Double>]]
    }
    private static let walkingMap: WalkingMap = {
        let geometry = loadWalkingGeometry()
        return WalkingMap(land: geometry.mapValues(HistoricalAtlas.path),
                          pieces: geometry.mapValues { rings in rings.map { HistoricalAtlas.path([$0]) } },
                          edges: geometry.mapValues(walkingEdgeList))
    }()
    private static var walkingLand: [String: CGPath] { walkingMap.land }
    /// Vilayetin ayrı kara parçaları (ana kara, adalar): aynı parçadaki iki şehir arasında yürünebilir.
    private static var walkingPieces: [String: [CGPath]] { walkingMap.pieces }

    /// Vilayet sınırlarının kenarları (x1, y1, x2, y2), düz yolun kıyıyı kesip kesmediğini hızlı bulmak için.
    private static var walkingEdges: [String: [SIMD4<Double>]] { walkingMap.edges }
    private static func walkingEdgeList(_ rings: [[[Double]]]) -> [SIMD4<Double>] {
        rings.flatMap { ring -> [SIMD4<Double>] in
            // Yol yolu (CGPath) ile aynı izdüşüm: noktalar harita koordinatında karşılaştırılır.
            let points = ring.map { coordinate -> SIMD2<Double> in
                let point = MapProjection.point(longitude: coordinate[0], latitude: coordinate[1])
                return SIMD2(Double(point.x), Double(point.y))
            }
            guard points.count > 1 else { return [] }
            return points.indices.map { index in
                let next = points[(index + 1) % points.count]
                return SIMD4(points[index].x, points[index].y, next.x, next.y)
            }
        }
    }
    private static var walkingMemo: [String: CGFloat] = [:]
    private static let walkingMemoLock = NSLock()

    /// Yürüyüş haritasını önceden yükler (ilk emirde oyunun donmaması için arka planda çağrılır).
    static func prepareWalkingGeometry() {
        _ = walkingMap.land.count
    }

    /// Eski örnekleme yönteminin ("düz yolda eşit aralıklı her nokta karada mı?") sonucunu kenar kesişimlerinden
    /// doğrudan hesaplar. Yol sınırları kesip kesmediğine bakar: başlangıç karadaysa her geçişte kara/deniz değişir,
    /// örnek noktalardan biri deniz aralığına düşerse yol düz değildir. Kenara tam dokunma gibi belirsiz bir durumda
    /// nil döner ve eski örnekleme yöntemi kullanılır; böylece sonuç her zaman eskisiyle aynıdır.
    private static func sampledStraightPath(_ origin: CGPoint, _ target: CGPoint, region: String, samples: Int) -> Bool? {
        guard let edges = walkingEdges[region] else { return nil }
        let ax = Double(origin.x), ay = Double(origin.y), bx = Double(target.x), by = Double(target.y)
        let minX = min(ax, bx), maxX = max(ax, bx), minY = min(ay, by), maxY = max(ay, by)
        func side(_ px: Double, _ py: Double, _ qx: Double, _ qy: Double, _ rx: Double, _ ry: Double) -> Double {
            (qx - px) * (ry - py) - (qy - py) * (rx - px)
        }
        var crossings: [Double] = []
        for edge in edges {
            if max(edge.x, edge.z) < minX || min(edge.x, edge.z) > maxX
                || max(edge.y, edge.w) < minY || min(edge.y, edge.w) > maxY { continue }
            let d1 = side(ax, ay, bx, by, edge.x, edge.y), d2 = side(ax, ay, bx, by, edge.z, edge.w)
            let d3 = side(edge.x, edge.y, edge.z, edge.w, ax, ay), d4 = side(edge.x, edge.y, edge.z, edge.w, bx, by)
            if d1 * d2 > 0 || d3 * d4 > 0 { continue }
            // Dokunma, köşeden geçme veya çakışık kenar: belirsiz.
            if d1 == 0 || d2 == 0 || d3 == 0 || d4 == 0 { return nil }
            crossings.append(d3 / (d3 - d4))
        }
        if crossings.isEmpty { return true }
        crossings.sort()
        let count = Double(samples)
        // Bir örnek nokta geçişe çok yakınsa CGPath'in vereceği sonuç belirsiz: örneklemeye bırak.
        for t in crossings {
            let nearest = (t * count).rounded() / count
            if abs(nearest - t) < 1e-7 { return nil }
        }
        var index = 0
        while index < crossings.count {
            let leave = crossings[index]
            let back = index + 1 < crossings.count ? crossings[index + 1] : 1.0 + 1 / count
            let firstSample = (leave * count).rounded(.down) + 1
            if firstSample <= count && firstSample / count < back { return false }
            index += 2
        }
        return true
    }

    /// Aynı vilayetteki iki nokta arası yürüyüş mesafesi: düz yol karadan geçmiyorsa (körfez, göl),
    /// aynı kara parçasındaysa kıyıyı dolaşan daha uzun bir yol sayılır. Farklı adadaysa yol yok.
    /// Sonuç aklında tutulur: aynı iki nokta için tekrar hesaplanmaz.
    private func walkingDistance(from origin: CGPoint, to target: CGPoint, region: String) -> CGFloat? {
        let key = "\(region)|\(origin.x)|\(origin.y)|\(target.x)|\(target.y)"
        Self.walkingMemoLock.lock()
        let remembered = Self.walkingMemo[key]
        Self.walkingMemoLock.unlock()
        if let remembered { return remembered < 0 ? nil : remembered }
        let result = Self.measureWalk(from: origin, to: target, region: region)
        Self.walkingMemoLock.lock()
        if Self.walkingMemo.count > 50_000 { Self.walkingMemo.removeAll() }
        Self.walkingMemo[key] = result ?? -1
        Self.walkingMemoLock.unlock()
        return result
    }

    #if DEBUG
    /// Testler için: hızlı yol (kenar denetimi) ve eski örnekleme yönteminin sonuçları.
    static func baselineWalkComparison(from origin: CGPoint, to target: CGPoint, region: String) -> (fast: CGFloat?, sampled: CGFloat?) {
        (measureWalk(from: origin, to: target, region: region),
         measureWalk(from: origin, to: target, region: region, sampledOnly: true))
    }

    static func baselineFastWalk(from origin: CGPoint, to target: CGPoint, region: String) -> CGFloat? {
        measureWalk(from: origin, to: target, region: region)
    }
    #endif

    private static func measureWalk(from origin: CGPoint, to target: CGPoint, region: String,
                                    sampledOnly: Bool = false) -> CGFloat? {
        let straight = hypot(target.x - origin.x, target.y - origin.y)
        guard let land = walkingLand[region] else { return nil }
        let direct: Bool
        let samples = max(12, Int(ceil(straight * 30)))
        if !land.contains(origin, using: .evenOdd) {
            direct = false
        } else if !sampledOnly, let exact = sampledStraightPath(origin, target, region: region, samples: samples) {
            direct = exact
        } else {
            direct = (0...samples).allSatisfy { step in
                let t = CGFloat(step) / CGFloat(samples)
                return land.contains(CGPoint(x: origin.x + (target.x - origin.x) * t, y: origin.y + (target.y - origin.y) * t),
                                     using: .evenOdd)
            }
        }
        if direct { return straight }
        let pieces = walkingPieces[region] ?? []
        guard pieces.contains(where: { $0.contains(origin) && $0.contains(target) }) else { return nil }
        return straight * 1.45
    }

    mutating func stopLegacyCityOffensives() {
        guard state.cityOwners == nil else { return }
        state.cityOwners = [:]
        for id in state.armies.keys.sorted() {
            guard var army = state.armies[id], army.cityMarch == nil, army.stationCity == nil else { continue }
            let legacyAttack = army.movement?.stops.contains { province in
                !theater.cities(in: province).isEmpty
                    && state.owners[province].map { hostile(army.owner, $0) } == true
            } ?? false
            let legacySiege = !theater.cities(in: army.province).isEmpty
                && state.sieges[army.province]?.attacker == army.owner
            if legacyAttack || legacySiege {
                army.movement = nil
                army.routeAfterOccupation = nil
                army.needsCityTarget = true
                state.armies[id] = army
            }
        }
        state.sieges = state.sieges.filter { theater.cities(in: $0.key).isEmpty }
    }

    func cityMarchPoints(_ army: MilitaryArmy, march: CityMarch) -> [CGPoint] {
        if let waypoints = march.waypoints, waypoints.count > 1 { return waypoints }
        let start = effectiveStation(army).flatMap { HistoricalCityAtlas.citiesByID[$0]?.selectionPoint } ?? armyMapOrigin(army)
        return [start].compactMap { $0 } + march.route.dropLast().compactMap { theater.territories[$0]?.center }
            + [HistoricalCityAtlas.citiesByID[march.target]?.selectionPoint].compactMap { $0 }
    }

    /// Tek emirle en iyi yol: kara yolu varsa o; yoksa ya da deniz belirgin hızlıysa limandan gemiyle.
    func cityMarchPlan(_ army: MilitaryArmy, to city: String) -> CityMarch? {
        let land = landMarchPlan(army, to: city)
        guard let sea = seaMarchPlan(army, to: city) else { return land }
        guard let land else { return sea }
        return Double(sea.days) < Double(land.days) * 0.8 ? sea : land
    }

    func landMarchPlan(_ army: MilitaryArmy, to city: String) -> CityMarch? {
        guard army.stationCity != city, let target = HistoricalCityAtlas.citiesByID[city],
              let province = theater.province(forCity: city), let holder = cityOwner(city),
              holder == army.owner || hostile(army.owner, holder),
              let legs = route(from: army.province, to: province, owner: army.owner) else { return nil }
        let originID = effectiveStation(army)
        let origin = originID.flatMap { HistoricalCityAtlas.citiesByID[$0] }?.selectionPoint ?? armyMapOrigin(army)
        guard let origin, originID != city || army.cityMarch != nil else { return nil }
        let targetPoint = target.selectionPoint
        var days = 0
        if legs.isEmpty {
            guard let distance = walkingDistance(from: origin, to: targetPoint, region: target.province) else { return nil }
            days = max(1, Int(ceil(distance / 4)))
        } else {
            var start = army
            for stop in legs {
                guard let leg = nextMovement(start, route: [stop]) else { return nil }
                days += leg.days
                start.province = stop
            }
        }
        guard (1...365).contains(days) else { return nil }
        return CityMarch(target: city, route: legs, days: days, remaining: days, departurePhase: 0)
    }

    mutating func orderCity(_ id: Int, to city: String, dayProgress: Double = 0,
                            as actor: String? = nil, campaign: CampaignRun? = nil) -> OrderResult {
        guard let army = state.armies[id], army.owner == (actor ?? state.player) else { return .rejected("Önce kendi ordunu seç.") }
        if let issue = commandIssue(as: army.owner, campaign: campaign) { return .rejected(issue) }
        guard !hasScout(id), activeBattle(in: army.province) == nil,
              effectiveStation(army).flatMap({ state.cityBattles?[$0] }).map({ $0.winner != nil }) ?? true else {
            return .rejected("Ordu muharebe veya keşifle meşgul.")
        }
        guard let plan = cityMarchPlan(army, to: city) else { return .rejected(cityMarchIssue(army, to: city)) }
        state.armies[id]?.needsCityTarget = nil
        state.armies[id]?.cityMarch = CityMarch(target: plan.target, route: plan.route, days: plan.days,
            remaining: plan.days, departurePhase: min(1, max(0, dayProgress)), waypoints: plan.waypoints, naval: plan.naval)
        state.armies[id]?.movement = nil
        state.armies[id]?.routeAfterOccupation = nil
        return .accepted(firstLegDays: plan.days)
    }

    /// Şehre neden gidilemediği, oyuncuya anlaşılır biçimde.
    func cityMarchIssue(_ army: MilitaryArmy, to city: String) -> String {
        guard let target = HistoricalCityAtlas.citiesByID[city], let province = theater.province(forCity: city),
              let holder = cityOwner(city) else { return "Hedef bir kara şehri olmalı." }
        if army.stationCity == city { return "Ordu zaten \(target.name) şehrinde." }
        if holder != army.owner && !hostile(army.owner, holder) {
            return "\(target.name), barışta olduğun \(ownerName(holder)) kontrolünde. Önce savaş ilan et."
        }
        if route(from: army.province, to: province, owner: army.owner) == nil {
            // Herkese açık bir yol varsa engel, aradaki tarafsız ülkelerdir.
            var queue = [army.province], previous = [army.province: army.province], index = 0
            while index < queue.count, previous[province] == nil {
                let step = queue[index]; index += 1
                for next in (theater.links[step] ?? []).sorted() where previous[next] == nil {
                    previous[next] = step
                    queue.append(next)
                }
            }
            guard previous[province] != nil else {
                return seaMarchHint(army, to: city) ?? "\(target.name) şehrine kara bağlantısı yok (deniz aşırı)."
            }
            var blockers: [String] = []
            var step = province
            while step != army.province, let prior = previous[step] {
                if let owner = state.owners[step], !mayEnter(step, owner: army.owner), !blockers.contains(owner) {
                    blockers.append(owner)
                }
                step = prior
            }
            let names = blockers.map(ownerName).joined(separator: ", ")
            let sea = seaMarchHint(army, to: city).map { " \($0)" } ?? ""
            return "Yol, barışta olduğun \(names) topraklarından geçiyor. Geçiş için o ülkeyle savaşta olmalısın.\(sea)"
        }
        return seaMarchHint(army, to: city) ?? "\(target.name) şehrine kara yolu bulunamadı (farklı ada)."
    }

    func advanceCityMarch(_ army: inout MilitaryArmy) {
        guard var march = army.cityMarch, let province = theater.province(forCity: march.target),
              let owner = cityOwner(march.target), owner == army.owner || hostile(army.owner, owner),
              march.route.dropLast().allSatisfy({ mayEnter($0, owner: army.owner) }) else {
            army.cityMarch = nil
            return
        }
        march.remaining -= 1
        if march.remaining > 0 { army.cityMarch = march; return }
        army.cityMarch = nil
        if march.naval == true { landingLoss(&army, at: march.target) }
        army.province = province
        army.stationCity = march.target
        army.commission?.atFoundingCity = false
    }

    mutating func resolveCitySieges(coverage: [Int: Double]) {
        let sites = Set(state.armies.values.compactMap(\.stationCity)).union((state.citySieges ?? [:]).keys)
        for city in sites.sorted() {
            guard let holder = cityOwner(city), let province = theater.province(forCity: city),
                  let area = theater.territories[province] else { continue }
            var present = state.armies.values.filter {
                $0.province == province && $0.cityMarch == nil && $0.movement == nil && effectiveStation($0) == city
            }.sorted { $0.id < $1.id }
            let prior = state.cityBattles?[city].flatMap { $0.winner == nil && hostile($0.attacker, $0.defender) ? $0 : nil }
            if let battle = resolveEngagement(present, previous: prior, area: area, holder: holder, arriving: nil, site: city) {
                if state.cityBattles == nil { state.cityBattles = [:] }
                state.cityBattles?[city] = battle
                if battle.winner == nil { continue }
                present = present.compactMap { state.armies[$0.id] }.filter { $0.province == province && effectiveStation($0) == city }
            }
            let attackers = present.filter { hostile(holder, $0.owner) && $0.stationCity == city }
            guard let attacker = attackers.first?.owner else {
                state.citySieges?.removeValue(forKey: city)
                continue
            }
            if present.contains(where: { $0.owner == holder }) { continue }
            var power = 0.0
            var supported = 0.0
            for army in attackers where army.owner == attacker {
                let force = army.regiments.reduce(0.0) { $0 + $1.kind.stats.siege * Double($1.strength) / Double($1.kind.stats.manpower) }
                    * (1 + (general(for: army)?.siege ?? 0))
                power += force
                supported += force * (coverage[army.id] ?? 1)
            }
            // Kuşatanın kıyıdaki gemileri de surları döver.
            let bombardment = navalBombardment(at: city, by: attacker)
            power += bombardment
            supported += bombardment
            let fort = cityFortLevel(city)
            let previous = state.citySieges?[city]
            let progress = (previous?.attacker == attacker ? previous?.progress ?? 0 : 0)
                + CityFortBalance.gain(level: fort, power: power, coverage: power > 0 ? supported / power : 1)
            if fort == 0 || progress >= 100 {
                captureCity(city, in: province, from: holder, by: attacker)
            } else {
                if state.citySieges == nil { state.citySieges = [:] }
                state.citySieges?[city] = .init(attacker: attacker, progress: progress)
            }
        }
    }

    private mutating func captureCity(_ city: String, in province: Int, from holder: String, by attacker: String) {
        if state.cityOwners == nil { state.cityOwners = [:] }
        recordOccupation(city, from: holder, by: attacker)
        state.cityOwners?[city] = attacker
        state.citySieges?.removeValue(forKey: city)
        state.cityFortProjects?.removeValue(forKey: city)
        state.cityConstruction?.removeValue(forKey: city)
        harborCaptured(city, from: holder)
        recordConflict(attacker, holder, captures: 1)
        if provinceFalls(province, to: attacker) {
            for member in theater.cities(in: province) where member.id != city {
                if let previous = cityOwner(member.id), previous != attacker {
                    recordOccupation(member.id, from: previous, by: attacker)
                }
            }
            state.owners[province] = attacker
            for member in theater.cities(in: province) { state.cityOwners?.removeValue(forKey: member.id) }
        }
    }
}
