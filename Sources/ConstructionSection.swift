import SwiftUI

struct ConstructionSection: View {
    @ObservedObject var military: MilitaryController
    let engine: MilitaryEngine
    let clock: StrategyClock
    let focus: (CGPoint) -> Void
    let focusCity: (String) -> Void
    let openInvestment: (Int, String?) -> Void
    @State private var citySearch = ""
    @State private var activeOnly = false
    private let muted = Color(nsColor: Parchment.muted)
    private let brass = Color(nsColor: Parchment.accent)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let province = military.selectedProvince, let region = engine.theater.territories[province],
               let owner = engine.state.owners[province] {
                let cities = engine.theater.cities(in: province)
                let cityID = military.constructionCityID ?? (cities.count == 1 ? cities.first?.id : nil)
                let city = cities.first { $0.id == cityID }
                let name = engine.territoryName(in: province) ?? region.name
                let controller = city.flatMap { engine.cityOwner($0.id) } ?? owner
                let own = controller == military.player
                Text(city?.name ?? name).font(.custom(MapArtwork.atlasDisplayFont, size: 17))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(city == nil ? engine.ownerName(owner) : "\(name) · \(engine.ownerName(controller))")
                    .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                if own {
                    Text("Harcanabilir \(number(engine.state.treasuries[controller]?.gold ?? 0)) altın").foregroundStyle(muted)
                }
                stabilitySection(in: province, own: owner == military.player)
                if let city, let target = engine.occupiedCityTarget(city.id, controller: controller) {
                    let loss = 1 - engine.occupiedCityIncomeFactor(city.id, controller: controller)
                    Text("İşgal altındaki şehir · \(engine.ownerName(controller)) için asayiş \(Int(target))"
                         + (loss > 0 ? " · Şehir geliri %\(Int((loss * 100).rounded())) az" : ""))
                        .foregroundStyle(loss > 0 ? Color(nsColor: Parchment.alarm) : muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let city {
                    if own {
                        Button("Şehirde alay kur") { military.open(province: province, cityID: city.id, recruitment: true) }
                    }
                    if cities.count > 1 {
                        Button("Vilayet yatırımlarını karşılaştır") { military.compareProvinceInvestments() }
                    } else {
                        DisclosureGroup("Vilayet gelir özeti") { provincialEconomy(in: province, owner: owner) }
                    }
                    let fort = engine.cityFortLevel(city.id)
                    if fort == 0 {
                        Text("Şehir kalesi yok · Çöl veya buzul arazisi").foregroundStyle(muted)
                    } else {
                        Text("\(CityFortBalance.levels[fort - 1].title) · Seviye \(fort)").fontWeight(.semibold)
                        if let siege = engine.state.citySieges?[city.id] {
                            Text("Kuşatma · %\(Int(siege.progress))").foregroundStyle(brass)
                        }
                        if own, let project = engine.state.cityFortProjects?[city.id] {
                            Text("Kale yükseltmesi · \(project.remaining) gün kaldı")
                            if let issue = engine.cityWorkPaused(city.id) { Text(issue) }
                        } else if own, fort < 3 {
                            let upgrade = CityFortBalance.levels[fort]
                            let issue = engine.fortUpgradeIssue(city.id, owner: engine.state.player, campaign: military.campaign)
                            Text("\(upgrade.cost) altın · \(upgrade.days) gün · Örnek dayanım \(3 + fort * 3) → \(6 + fort * 3) gün")
                            Button("Kaleyi yükselt") { military.upgradeFort(city.id) }.disabled(issue != nil)
                            if let issue { Text(issue).foregroundStyle(muted) }
                        }
                    }
                    let income = engine.cityBuildingIncome(city.id)
                    Text("Şehir binalarının katkısı · \(yieldText(local: income.produced, treasury: income.treasury))")
                        .foregroundStyle(brass)
                    buildings(in: province, cityID: city.id, own: own)
                } else {
                    provincialEconomy(in: province, owner: owner)
                    if cities.isEmpty {
                        buildings(in: province, cityID: nil, own: own)
                    } else {
                        cityComparison(cities, in: province, own: own)
                    }
                }
            } else {
                Text("Binaları görmek için haritadan bir bölge seç.").foregroundStyle(muted)
                if let player = military.player, let capital = engine.held(by: player).first(where: \.isCapital) {
                    Button("Başkent Bölgesine Git") {
                        focus(capital.center)
                        military.open(province: capital.id, construction: true)
                    }
                }
            }
            if !military.message.isEmpty {
                Text(military.message).font(FirmanStyle.hand(13)).foregroundStyle(brass)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: military.selectedProvince) { _ in
            citySearch = ""
            activeOnly = false
        }
    }

    /// Kıyı yapıları, diğer binalar gibi listede: Liman (ordular denize açılır) ve Tersane (gemi kurulur).
    private func harborRows(_ city: String, in province: Int, own: Bool) -> some View {
        let level = engine.harborLevel(city)
        let player = engine.state.player
        let project = engine.state.harborProjects?[city]
        return VStack(alignment: .leading, spacing: 5) {
            ForEach([1, 2], id: \.self) { target in
                let step = HarborBalance.levels[target - 1]
                if own || level >= target {
                    VStack(alignment: .leading, spacing: 5) {
                        Divider()
                        Label(step.title, systemImage: target == 1 ? "sailboat" : "ferry").fontWeight(.semibold)
                        Text(target == 1
                             ? "Kıyı şehri. Buradaki askerî alaylar gemiyle başka kıyılara sefer eder."
                             : "Liman dahil. Alay Kur ekranında zırhlı firkateyn ve korvet kurulur; gemiler burada hızlı onarılır.")
                            .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                        if level >= target {
                            Text("Kurulu").foregroundStyle(brass)
                            if target == 2 && own {
                                Button("Gemi kur · Alay Kur ekranı") { military.open(province: province, cityID: city, recruitment: true) }
                            }
                        } else if let project, project.level == target {
                            Text("Yapım sürüyor · \(project.remaining) gün kaldı").foregroundStyle(brass)
                            AtlasProgress(completed: max(0, step.days - project.remaining), total: step.days)
                            if let pause = engine.cityWorkPaused(city) { Text(pause).foregroundStyle(muted) }
                        } else if own {
                            let issue = engine.harborIssue(city, owner: player, target: target, campaign: military.campaign)
                            Text("\(step.cost) altın peşin · \(step.days) gün").foregroundStyle(muted)
                            Button("İnşa Et") { military.buildHarbor(city, target: target) }.disabled(issue != nil)
                            if let issue, project == nil || project?.level != target {
                                Text(issue).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            if engine.blockaded(city, for: engine.cityOwner(city) ?? player) {
                Text("Düşman donanması limanı abluka ediyor.").foregroundStyle(Color(nsColor: MapArtwork.combat))
            }
            ForEach(engine.fleetsDocked(at: city)) { fleet in
                HStack {
                    Text("\(fleet.displayName) · Gövde %\(Int(fleet.hull.rounded())) · \(fleet.marines) asker · \(engine.ownerName(fleet.owner))")
                        .foregroundStyle(fleet.owner == player ? brass : muted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if fleet.owner == player { Button("Seç") { military.selectFleet(fleet.id) } }
                }
            }
        }
    }

    private func provincialEconomy(in province: Int, owner: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            regionalIncome(in: province)
            if !engine.theater.cities(in: province).isEmpty {
                legacyBuildings(in: province, showProjects: owner == military.player)
            }
            if owner == military.player {
                if engine.theater.era == .historical {
                    DisclosureGroup("Bölgesel öncelik") { regionalPriorities(in: province, owner: owner) }
                }
                if let trade = engine.tradeStatus(in: province) {
                    Text("Gümrük hattı · \(trade)").foregroundStyle(muted)
                }
            }
        }
    }

    private func buildings(in province: Int, cityID: String?, own: Bool) -> some View {
        let levels = engine.constructionLevels(in: province, cityID: cityID)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(EconomicBuilding.allCases) { building in
                let level = levels[building, default: 0]
                if own || level > 0 {
                    let project = own ? engine.projectAtSite(building, in: province, cityID: cityID) : nil
                    buildingRow(building, level: level, in: province, cityID: cityID, canConstruct: own, project: project)
                }
            }
            if let cityID, engine.isCoastal(cityID) {
                harborRows(cityID, in: province, own: own)
            }
        }
    }

    private func cityComparison(_ cities: [HistoricalCityAtlas.City], in province: Int, own: Bool) -> some View {
        let projects = own ? engine.ongoingInvestments(in: province) : []
        let byCity = Dictionary(grouping: projects, by: \.cityID)
        let rows = Self.filteredCities(cities, query: citySearch,
            active: activeOnly && own ? Set(projects.compactMap(\.cityID)) : nil)
        return VStack(alignment: .leading, spacing: 8) {
            TextField("Şehir adına göre ara", text: $citySearch).textFieldStyle(.roundedBorder)
            if own { Toggle("Yapımı sürenler", isOn: $activeOnly) }
            if rows.isEmpty { Text("Eşleşen şehir yok.").foregroundStyle(muted) }
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(rows) { city in
                    Divider()
                    Text(city.name).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                    if engine.isCoastal(city.id) {
                        let level = engine.harborLevel(city.id)
                        Label(level >= 2 ? "Kıyı şehri · Tersane var" : level == 1 ? "Kıyı şehri · Liman var, tersane kurulabilir"
                              : "Kıyı şehri · Liman ve tersane kurulabilir", systemImage: "ferry")
                            .foregroundStyle(brass)
                    }
                    let revenue = engine.cityBuildingIncome(city.id)
                    Text(yieldText(local: revenue.produced, treasury: revenue.treasury)).foregroundStyle(muted)
                    ForEach(byCity[city.id] ?? []) { item in
                        Text("\(item.building.name(in: engine.theater.era)) · \(item.status)").foregroundStyle(brass)
                    }
                    if own {
                        if let (building, estimate) = availableInvestment(in: province, cityID: city.id) {
                            Text("\(building.name(in: engine.theater.era)) · \(estimate.cost) altın · \(estimate.duration) gün · "
                                 + (building.incomePerLevel > 0 ? "Hazineye +\(number(estimate.treasuryDailyGain))/gün"
                                    : "Alay sınırı +\(EconomicBuilding.regimentsPerBarracks)"))
                        } else if byCity[city.id] == nil {
                            Text("Şu anda uygun yatırım yok.").foregroundStyle(muted)
                        }
                    }
                    HStack {
                        Button("Haritada göster") { focusCity(city.id) }
                        Button(own ? "İnşaatı aç" : "Ekonomiyi aç") { openInvestment(province, city.id) }
                    }
                }
            }
        }
    }

    static func filteredCities(_ cities: [HistoricalCityAtlas.City], query: String, active: Set<String>?) -> [HistoricalCityAtlas.City] {
        let locale = Locale(identifier: "tr_TR")
        func searchKey(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .replacingOccurrences(of: "ı", with: "i")
        }
        let query = searchKey(query.trimmingCharacters(in: .whitespacesAndNewlines))
        return cities.filter { city in
            (active?.contains(city.id) ?? true) && (query.isEmpty || searchKey(city.name).contains(query))
        }.sorted { left, right in
            let order = left.name.compare(right.name, options: [.caseInsensitive], locale: locale)
            return order == .orderedSame ? left.id < right.id : order == .orderedAscending
        }
    }

    private func availableInvestment(in province: Int, cityID: String) -> (EconomicBuilding, ConstructionEstimate)? {
        EconomicBuilding.allCases.compactMap { building -> (EconomicBuilding, ConstructionEstimate)? in
            guard engine.constructionIssue(building, in: province, cityID: cityID, campaign: military.campaign) == nil else { return nil }
            return (building, engine.constructionEstimate(building, in: province, cityID: cityID))
        }.min { ($0.1.cost, $0.0.rawValue) < ($1.1.cost, $1.0.rawValue) }
    }

    @ViewBuilder
    private func regionalIncome(in province: Int) -> some View {
        let revenue = engine.regionalRevenue(in: province)
        let profile = engine.economyProfile(in: province)
        if let profile, let specialty = profile.specialty {
            Text("\(profile.name) · \(specialty.building.name(in: engine.theater.era)) geliri +%\(specialty.incomePercent - 100), yapım süresi kısalır (oyun dengesi).")
                .foregroundStyle(muted)
        }
        Text("Taban gelir · \(number(engine.theater.territories[province]?.income ?? 0)) altın/gün")
        let legacy = engine.legacyBuildingIncome(in: province)
        if legacy > 0 { Text("Eski vilayet yatırımları · +\(number(legacy)) altın/gün") }
        if engine.theater.usesCities {
            Text("Şehir binaları · +\(number(engine.cityBuildingsIncome(in: province))) altın/gün")
        }
        Text("Toplam üretim \(number(revenue.produced)) · Merkeze \(number(revenue.treasury)) altın/gün")
            .foregroundStyle(brass)
        let order = engine.stabilityIncomeFactor(in: province)
        if order < 1 {
            Text(order == 0 ? "İsyan · Merkeze ulaşan 0 altın/gün"
                 : "Düşük asayiş · Merkeze ulaşan \(number(revenue.treasury * order)) altın/gün")
                .foregroundStyle(Color(nsColor: Parchment.alarm))
        }
        if let rule = engine.remittance(in: province) {
            Text("Hidivlik · Merkez payı %\(rule.treasuryPercent) (oyun dengesi).").foregroundStyle(muted)
            Text("Yerelde kalan \(number(revenue.retained)) altın/gün").foregroundStyle(brass)
        } else if profile?.remittance != nil {
            Text("Mevcut sahibin hazinesine \(number(revenue.treasury)) altın/gün").foregroundStyle(brass)
        }
    }

    private func regionalPriorities(in province: Int, owner: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let status = engine.regionalStatus(in: province, observer: owner) {
                Text(status).foregroundStyle(brass)
            }
            ForEach(RegionalPriority.allCases) { kind in
                let option = engine.regionalOption(kind, province: province, owner: owner, campaign: military.campaign)
                if let item = option.quote {
                    Text("Bugün +\(number(item.advance)) · \(RegionalCommitment.duration) gün boyunca günlük −\(number(item.dailyGold)) altın · Vade \(item.due). gün")
                    if kind == .advance {
                        Text("Tam tahsilatta net maliyet \(number(item.dailyGold)) altın. Yeni avans için 24 gün beklenir.")
                            .foregroundStyle(muted)
                    } else if let building = item.building {
                        let place = item.cityID.flatMap { HistoricalCityAtlas.citiesByID[$0]?.name }.map { "\($0) · " } ?? ""
                        Text("\(place)\(building.name(in: engine.theater.era)) vadede \(engine.expectedRegionalWork(item)) gün hızlanır. İş durursa sonuç değişebilir.")
                            .foregroundStyle(muted)
                    }
                    Button(kind.title) { military.commitRegionalPriority(kind) }
                } else if let issue = option.issue, engine.state.regionalCommitments?[province] == nil {
                    Text("\(kind.title) · \(issue)").foregroundStyle(muted)
                }
            }
        }
    }

    private func legacyBuildings(in province: Int, showProjects: Bool) -> some View {
        ForEach(EconomicBuilding.allCases) { building in
            let level = engine.state.buildings?[province]?[building] ?? 0
            let project = showProjects ? engine.projectAtSite(building, in: province, cityID: nil) : nil
            if level > 0 || project != nil {
                let progress = project.map { " · \($0.remainingDays) gün kaldı" } ?? ""
                Text("Eski vilayet yatırımı · \(building.name(in: engine.theater.era)) · Seviye \(level)\(progress)")
                    .foregroundStyle(muted)
            }
        }
    }

    private func buildingRow(_ building: EconomicBuilding, level: Int, in province: Int, cityID: String?,
                             canConstruct: Bool, project: ConstructionProject?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Divider()
            Label(building.name(in: engine.theater.era), systemImage: building.icon).fontWeight(.semibold)
            let estimate = engine.constructionEstimate(building, in: province, cityID: cityID)
            if canConstruct && level < EconomicBuilding.maximumLevel {
                let payment = project == nil ? "peşin" : "ödendi"
                Text("Seviye \(level) → \(level + 1) · \(project?.paidGold ?? estimate.cost) altın \(payment) · \(estimate.duration) gün")
                    .foregroundStyle(muted)
                if building.incomePerLevel > 0 {
                    Text("Tamamlanınca ek katkı · \(yieldText(local: estimate.localDailyGain, treasury: estimate.treasuryDailyGain))")
                        .foregroundStyle(muted)
                }
                if level > 0 {
                    let current = siteIncome(building, level: level, in: province, cityID: cityID)
                    // Ticaretin kuralı aşağıda bir kez yazılır; burada yalnız bugünkü katkı.
                    let perk = building == .trade ? "" : building.perk(level: level, in: engine.theater.era).map { " · \($0)" } ?? ""
                    Text((building.incomePerLevel > 0 ? "Şu an · Hazineye +\(number(current)) altın/gün" : "Şu an") + perk)
                        .foregroundStyle(brass).fixedSize(horizontal: false, vertical: true)
                }
                if building == .trade || level == 0, let perk = building.perk(level: 0, in: engine.theater.era) {
                    Text(perk).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                }
                if building == .trade, let status = tradeStatusLine(in: province, cityID: cityID) {
                    Text(status).foregroundStyle(brass).fixedSize(horizontal: false, vertical: true)
                }
                if let project {
                    let reason = engine.constructionPauseReason(in: province)
                    Text(reason.map { "Duraklatıldı · \($0) · \(project.remainingDays) gün kaldı" }
                         ?? "Yapım sürüyor · \(project.remainingDays) gün kaldı").foregroundStyle(brass)
                    let total = project.scheduledDays ?? estimate.duration
                    AtlasProgress(completed: max(0, total - project.remainingDays), total: total)
                    if reason == nil { Text("Tahmini bitiş · \(finishDate(after: project.remainingDays))").foregroundStyle(muted) }
                } else {
                    let issue = engine.constructionIssue(building, in: province, cityID: cityID, campaign: military.campaign)
                    Button(level == 0 ? "İnşa Et" : "Yükselt") {
                        military.construct(building, in: province, cityID: cityID, quotedCost: estimate.cost)
                    }
                    .disabled(issue != nil)
                    if let issue { Text(issue).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true) }
                }
                if let days = estimate.paybackDays {
                    Text("Geri ödeme · Başlangıçtan itibaren yaklaşık \(days) gün")
                        .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                let current = siteIncome(building, level: level, in: province, cityID: cityID)
                Text(building.incomePerLevel > 0
                     ? "Seviye \(level)/\(EconomicBuilding.maximumLevel) · Hazineye +\(number(current)) altın/gün"
                     : "Seviye \(level)/\(EconomicBuilding.maximumLevel)")
                    .foregroundStyle(muted)
                if level > 0, let perk = building.perk(level: level, in: engine.theater.era) {
                    Text(perk).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                }
                if canConstruct { Text("En yüksek seviyeye ulaşıldı.").foregroundStyle(muted) }
            }
        }
    }

    /// Bir şehirdeki tek binanın bugünkü hazine katkısı (azalan getiri ve ticaret çarpanı dahil).
    private func siteIncome(_ building: EconomicBuilding, level: Int, in province: Int, cityID: String?) -> Double {
        guard level > 0 else { return 0 }
        let owner = cityID.flatMap { engine.cityOwner($0) } ?? engine.state.owners[province]
        return EconomicBuilding.cumulativeYield(level) * engine.buildingIncomePerLevel(building, in: province)
            * (building == .trade ? engine.tradeFactor(for: owner) : 1) * engine.treasuryShare(in: province)
    }

    /// Vilayet asayişi: bugünkü değer, hedef, gerekçeler ve jandarma.
    private func stabilitySection(in province: Int, own: Bool) -> some View {
        let value = engine.stability(in: province)
        let target = engine.stabilityTarget(in: province)
        let revolt = engine.inRevolt(province)
        let factor = engine.stabilityIncomeFactor(in: province)
        let alarm = Color(nsColor: Parchment.alarm)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Label(revolt ? "İsyan · Asayiş \(Int(value.rounded()))" : "Asayiş \(Int(value.rounded()))/100",
                      systemImage: revolt ? "flame" : "checkmark.shield")
                    .fontWeight(.semibold)
                    .foregroundStyle(revolt || value < StabilityRules.revoltBelow ? alarm : Color(nsColor: Parchment.ink))
                if abs(target - value) >= 1 {
                    Text(target > value ? "↗ \(Int(target))" : "↘ \(Int(target))").foregroundStyle(muted)
                        .help("Asayiş her gün \(number(StabilityRules.dailyDrift)) puan hedefe doğru kayar.")
                }
            }
            AtlasProgress(completed: Int(value.rounded()), total: 100,
                          tint: revolt || value < StabilityRules.incomeThreshold ? alarm : Color(nsColor: Parchment.accent), unit: "asayiş")
            if revolt {
                Text("Gelir kesildi; inşaat ve asker toplama durdu. Asayiş \(Int(StabilityRules.revoltEndsAbove)) üstüne çıkınca isyan biter.")
                    .foregroundStyle(alarm).fixedSize(horizontal: false, vertical: true)
            } else if factor < 1 {
                Text("Düşük asayiş · Vilayet geliri %\(Int(((1 - factor) * 100).rounded())) azaldı.")
                    .foregroundStyle(alarm).fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup("Gerekçeler") {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(engine.stabilityFactors(in: province), id: \.title) { item in
                        HStack {
                            Text(item.title)
                            Spacer()
                            Text(item.points > 0 && item.title != "Temel düzen" ? "+\(item.points)" : item.points < 0 ? "−\(-item.points)" : "\(item.points)")
                                .monospacedDigit()
                        }
                        .foregroundStyle(muted)
                    }
                }
            }
            // Jandarma yalnız gerektiğinde önerilir: sakin vilayete altın harcatmayalım.
            let guarded = engine.state.stability?[province]?.gendarmerieUntil.map { $0 >= engine.state.day } ?? false
            if own && (revolt || guarded || value < StabilityRules.incomeThreshold) {
                let cost = engine.gendarmerieCost(in: province)
                let issue = engine.gendarmerieIssue(in: province, campaign: military.campaign)
                Button("Jandarma gönder · \(cost) altın · \(StabilityRules.gendarmerieDays) gün · Asayiş +\(StabilityRules.gendarmerie)") {
                    military.sendGendarmerie(to: province, quotedCost: cost)
                }
                .disabled(issue != nil)
                if let issue { Text(issue).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    /// Ticaretin bugünkü durumu: savaş veya dost komşu sayısı.
    private func tradeStatusLine(in province: Int, cityID: String?) -> String? {
        let owner = cityID.flatMap { engine.cityOwner($0) } ?? engine.state.owners[province]
        let factor = engine.tradeFactor(for: owner)
        if factor < 1 { return "Şu anda savaştasın: ticaret geliri yarıda." }
        if factor > 1 {
            let friends = Int(((factor - 1) / EconomicBuilding.tradeFriendBonus).rounded())
            return "\(friends) dost komşu: ticaret geliri +%\(Int(((factor - 1) * 100).rounded()))."
        }
        return nil
    }

    private func yieldText(local: Double, treasury: Double) -> String {
        if abs(local - treasury) < 0.000001 { return "Hazineye \(number(treasury)) altın/gün" }
        return "Üretim \(number(local)) · Hazineye \(number(treasury)) altın/gün"
    }

    private func finishDate(after days: Int) -> String {
        clock.date(on: engine.state.day + days)
            .formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "tr_TR")))
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "tr_TR")))
    }
}
