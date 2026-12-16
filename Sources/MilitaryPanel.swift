import SwiftUI

struct MilitaryPanel: View {
    @ObservedObject var military: MilitaryController
    @ObservedObject var clock: StrategyClock
    let focus: (CGPoint) -> Void
    var focusCity: (String) -> Void = { _ in }
    var openInvestment: ((Int, String?) -> Void)? = nil
    var openRecruitment: ((String) -> Void)? = nil
    private struct Cancellation {
        let id: Int
        let refund: TrainingRefund
        let reservedManpower: Int
    }

    @State private var pendingCancellation: Cancellation?
    @State private var comparingCities = false
    @State private var compareCountry = false
    @State private var chosenKind: RegimentKind?
    @State private var chosenGoal: LimitedWarGoal?
    @State private var pendingDecision: DiplomaticDecision?
    private let accent = Color(nsColor: Parchment.accent)
    private let muted = Color(nsColor: Parchment.muted)
    private let ink = Color(nsColor: Parchment.ink)

    private struct DiplomaticDecision {
        let era: MapScenario
        let player: String
        let target: String
        let province: Int
        let declaresWar: Bool

        var title: String { declaresWar ? "Savaş İlan Et" : "Barış Yap" }

        func isCurrent(in engine: MilitaryEngine, province selected: Int?) -> Bool {
            (selected ?? -1) == province && engine.theater.era == era && engine.state.player == player
                && (!declaresWar || engine.state.owners[province] == target)
                && engine.hostile(player, target) != declaresWar
        }
    }

    var body: some View {
        let decision = military.engine.flatMap { engine in
            pendingDecision.flatMap { $0.isCurrent(in: engine, province: military.selectedProvince) ? $0 : nil }
        }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(decision != nil ? "Diplomatik Ferman" : military.showingConstruction ? "İnşaat ve ekonomi" : military.showingRecruitment ? "Alay Kur" : "Askerî Komuta",
                      systemImage: decision != nil ? "scroll" : military.showingConstruction ? "building.columns" : "flag")
                    .font(.custom(AtlasTheme.titleFont, size: 14))
                    .foregroundStyle(accent)
                Spacer()
                Button {
                    pendingDecision = nil
                    military.visible = false
                } label: {
                    Image(systemName: "xmark").frame(width: 23, height: 23)
                }.accessibilityLabel("Paneli kapat")
            }
            .buttonStyle(ParchmentButtonStyle())
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            Divider()
            ScrollViewReader { scroll in
                ScrollView {
                    if let engine = military.engine {
                        Group {
                            if let decision {
                                confirmation(decision, engine: engine)
                            } else if military.showingConstruction {
                                ConstructionSection(military: military, engine: engine, clock: clock, focus: focus,
                                    focusCity: focusCity, openInvestment: openInvestment ?? { province, cityID in
                                        military.open(province: province, construction: true, cityID: cityID)
                                    })
                            } else if !military.armyChoices.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("Ordu seç").font(.custom(AtlasTheme.titleFont, size: 14))
                                        Spacer()
                                        selectAllButton(military.armyChoices)
                                    }
                                    ForEach(military.armyChoices, id: \.self) { id in
                                        if let army = engine.state.armies[id], army.owner == military.player {
                                            Button { military.chooseArmy(id) } label: {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    if army.needsCityTarget == true { Text("Eski emir için yeniden hedef şehir seç.").foregroundStyle(accent) }
            Text(army.displayName).fontWeight(.semibold)
                                                    Text("\(engine.general(for: army)?.name ?? "Komutan atanmadı") · \(army.strength) asker")
                                                }
                                                .fixedSize(horizontal: false, vertical: true)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            }
                                        }
                                    }
                                }
                            } else if military.showingRecruitment,
                                      let id = military.constructionCityID,
                                      let city = HistoricalCityAtlas.citiesByID[id],
                                      let province = military.selectedProvince,
                                      engine.cityOwner(id) == military.player {
                                cityRecruitment(city, in: province, engine: engine)
                            } else if military.groupArmies.count > 1 {
                                groupInfo(engine: engine)
                            } else if let id = military.selectedArmy, let army = engine.state.armies[id],
                                      army.commission != nil, army.owner == military.player {
                                VStack(alignment: .leading, spacing: 8) {
                                    armyInfo(army, engine: engine)
                                    if !military.message.isEmpty {
                                        Text(military.message).foregroundStyle(accent)
                                    }
                                }
                            } else {
                                content(engine)
                            }
                        }
                        .padding(14)
                        .id("panelContent")
                    }
                }
                .onChange(of: military.constructionCityID) { _, _ in
                    pendingCancellation = nil
                    if military.showingConstruction || military.showingRecruitment {
                        scroll.scrollTo("panelContent", anchor: .top)
                    }
                }
                .onChange(of: comparingCities) { _, _ in
                    scroll.scrollTo("panelContent", anchor: .top)
                }
                .onChange(of: military.showingRecruitment) { _, _ in
                    comparingCities = false
                    compareCountry = false
                    pendingDecision = nil
                    scroll.scrollTo("panelContent", anchor: .top)
                }
                .onChange(of: military.selectedArmy) { _ in
                    scroll.scrollTo("panelContent", anchor: .top)
                }
                .onChange(of: military.selectedProvince) { _ in
                    if military.showingConstruction { scroll.scrollTo("panelContent", anchor: .top) }
                }
                .onChange(of: military.showingConstruction) { _ in
                    scroll.scrollTo("panelContent", anchor: .top)
                }
            }
        }
        .font(.system(size: 11))
        .monospacedDigit()
        .tint(accent)
        .foregroundStyle(ink)
        .buttonStyle(ParchmentButtonStyle())
        .parchmentPanel()
        .alert("Alay eğitimi iptal edilsin mi?", isPresented: Binding(
            get: { pendingCancellation != nil }, set: { if !$0 { pendingCancellation = nil } }
        ), presenting: pendingCancellation) { item in
            Button("Vazgeç", role: .cancel) {}
            Button("Eğitimi iptal et", role: .destructive) { military.cancelTraining(item.id, refund: item.refund) }
        } message: { item in
            let cap = item.refund.manpower < item.reservedManpower ? " İnsan gücü tavanı iadeyi sınırlıyor." : ""
            Text("İade \(CampaignOpening.amount(item.refund.gold)) altın ve \(item.refund.manpower) insan gücü.\(cap)")
        }
        .onChange(of: military.visible) { if !$0 { pendingDecision = nil } }
        .onChange(of: military.selectedProvince) { _ in pendingDecision = nil }
        .onChange(of: military.showingConstruction) { _ in pendingDecision = nil }
    }

    private func confirmation(_ decision: DiplomaticDecision, engine: MilitaryEngine) -> some View {
        let targetName = engine.ownerName(decision.target)
        let historical = engine.theater.era == .historical
        let terms = decision.declaresWar ? nil : engine.peaceTerms(with: decision.target)
        let goals = engine.limitedGoals(as: decision.player, against: decision.target)
        func confirm(_ terms: PeaceTerms?) {
            guard let current = military.engine,
                  decision.isCurrent(in: current, province: military.selectedProvince) else {
                pendingDecision = nil
                return
            }
            pendingDecision = nil
            if historical && !decision.declaresWar {
                military.negotiatePeace(with: decision.target)
            } else {
                military.war(with: decision.target, declared: decision.declaresWar, acceptedTerms: terms, goal: chosenGoal)
            }
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text(decision.title)
                .font(FirmanStyle.hand(23))
                .foregroundStyle(accent)
            Text(targetName).font(.custom(AtlasTheme.titleFont, size: 15))
            Text(decision.declaresWar
                 ? "\(targetName) ile savaş başlatılacak."
                 : "\(targetName) ile savaş sona erecek.")
                .font(FirmanStyle.hand(15))
                .foregroundStyle(muted)
                .fixedSize(horizontal: false, vertical: true)
            if historical && decision.declaresWar {
                if !goals.isEmpty { Text("İlerleme için vilayet üç gün senin kontrolünde ve çatışma dışında kalmalı.") }
                if goals.isEmpty { Text("Bu cephede geçerli sınır hedefi yok.") }
                else {
                    Picker("Savaş hedefi", selection: $chosenGoal) {
                        Text("Hedef seç").tag(nil as LimitedWarGoal?)
                        ForEach(goals) { goal in
                            Text(goalLabel(goal, engine: engine)).tag(Optional(goal))
                        }
                    }
                }
            }
            if historical && !decision.declaresWar {
                let reasons = military.negotiationReasons(as: decision.player, against: decision.target)
                    ?? engine.negotiationReasons(as: decision.player, against: decision.target)
                Text(reasons.1)
                Text(reasons.2)
                Text("Yedi günlük ordu bakımı · \(number(engine.weeklyWarUpkeep(as: decision.player))) altın")
                Text("Barış sağlanırsa mevcut vilayet kontrolü korunur ve 12 günlük ateşkes başlar.")
                if let issue = engine.peaceProposalIssue(with: decision.target, campaign: military.campaign) { Text(issue) }
                if let terms {
                    Text("Teklifte tazminat · \(engine.ownerName(terms.payer)) → \(engine.ownerName(terms.recipient)) · \(terms.installments) × \(number(terms.installmentGold)) altın")
                }
            } else if let terms {
                Text("Karşı tarafın kabul ettiği tazminat")
                    .fontWeight(.semibold)
                Text("\(engine.ownerName(terms.payer)) → \(engine.ownerName(terms.recipient))")
                Text("\(terms.installments) × \(number(terms.installmentGold)) altın. İlk taksit \(terms.firstDueDay). gün, sonrası \(terms.interval) günde bir.")
                Button("Tazminatlı barışı kabul et") { confirm(terms) }
                    .buttonStyle(ParchmentButtonStyle(prominent: true))
            }
            Divider()
            HStack(spacing: 8) {
                Button("Vazgeç") { pendingDecision = nil }
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: 4)
                Button(historical && !decision.declaresWar ? "Barış teklif et" : terms == nil ? "Onayla" : "Tazminatsız barış yap") { confirm(nil) }
                .disabled(historical && (decision.declaresWar
                    ? !goals.isEmpty && !goals.contains(where: { $0 == chosenGoal })
                    : engine.peaceProposalIssue(with: decision.target, campaign: military.campaign) != nil))
                .buttonStyle(ParchmentButtonStyle(prominent: true))
                .accessibilityLabel("\(decision.title) kararını onayla")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Oyuncunun donanmaları: seçilen donanma sağ tıkla kıyı şehrine gönderilir.
    private func fleetList(_ engine: MilitaryEngine) -> some View {
        DisclosureGroup("Donanma (\(engine.fleets(of: engine.state.player).count))") {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(engine.fleets(of: engine.state.player)) { fleet in
                    let place = HistoricalCityAtlas.citiesByID[fleet.voyage?.target ?? fleet.port]?.name ?? fleet.port
                    let status = fleet.voyage.map { "\(place) yolunda · \($0.remaining) gün" } ?? "\(place) limanında"
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(fleet.displayName).fontWeight(military.selectedFleet == fleet.id ? .bold : .regular)
                            Text("\(status) · Gövde %\(Int(fleet.hull.rounded())) · \(fleet.marines) asker").font(.caption).foregroundStyle(muted)
                        }
                        Spacer(minLength: 4)
                        if engine.landingIssue(fleet) == nil {
                            Button("Çıkarma") { military.landTroops(fleet.id) }
                        }
                        Button(military.selectedFleet == fleet.id ? "Seçili" : "Seç") { military.selectFleet(fleet.id) }
                            .disabled(military.selectedFleet == fleet.id)
                    }
                }
            }
        }
    }

    private func content(_ engine: MilitaryEngine) -> some View {
        // Tembel yığın: kaydırma alanında yalnız görünen bölümler ölçülür. Ordu/vilayet değiştirince bütün
        // uzun panelin (asker alımı, binalar, savaş durumu) yeniden ölçülmesi kareleri düşürüyordu.
        LazyVStack(alignment: .leading, spacing: 11) {
            let player = engine.state.player
            Text(engine.ownerName(player)).font(.custom(AtlasTheme.titleFont, size: 15))
            if let treasury = engine.state.treasuries[player] {
                Text("Harcanabilir altın \(number(treasury.gold)) · Güç \(treasury.manpower)/\(engine.manpowerCapacity(player))")
                    .foregroundStyle(muted)
                Text("Alay \(engine.recruitmentCapacityUsed(player))/\(engine.regimentLimit(player)) · Bakım \(number(engine.upkeep(player)))/gün")
                    .foregroundStyle(muted)
            }
            if engine.theater.era == .historical, !engine.fleets(of: player).isEmpty {
                fleetList(engine)
            }
            if engine.theater.era == .historical {
                ForEach(engine.state.wars.compactMap { pair -> String? in
                    pair.first == player ? pair.second : pair.second == player ? pair.first : nil
                }.sorted(), id: \.self) { other in
                    warStatus(against: other, engine: engine)
                }
            }
            if engine.state.finance?.owner == player {
                TreasurySection(military: military, engine: engine)
            }
            if let province = military.selectedProvince, let area = engine.theater.territories[province],
               let owner = engine.state.owners[province] {
                Divider()
                Text(engine.territoryName(in: province) ?? area.name).font(.custom(AtlasTheme.titleFont, size: 14))
                Text("\(engine.ownerName(owner)) · \(area.terrain.rawValue) · Kale \(area.fort)").foregroundStyle(muted)
                if owner != player {
                    Text("Askerî güç bilinmiyor").foregroundStyle(muted)
                    RelationControls(military: military, engine: engine, owner: owner)
                    let restriction = engine.hostile(player, owner) ? nil : military.warRestriction(with: owner)
                    if engine.hostile(player, owner) {
                        negotiationButton(with: owner)
                    } else {
                    Button("Savaş İlan Et") {
                        chosenGoal = nil
                        pendingDecision = DiplomaticDecision(era: engine.theater.era, player: player, target: owner,
                                                             province: province, declaresWar: !engine.hostile(player, owner))
                    }
                    .buttonStyle(ParchmentButtonStyle(prominent: !engine.hostile(player, owner)))
                    .disabled(restriction != nil)
                    if let restriction { Text(restriction).foregroundStyle(muted) }
                    }
                }
                if let battle = engine.state.battles[province],
                   battle.attacker == player || battle.defender == player {
                    battleInfo(battle, engine: engine, area: area)
                }
                if engine.theater.era == .historical {
                    Text(engine.intelligenceSummary(for: player, in: province))
                    ForEach(engine.observations(for: player, in: province)) { report in
                        let status = report.day == engine.state.day ? "Doğrulandı" : "Son görüldü"
                        Text("\(status) · \(report.day). gün · \(report.source.rawValue) · \(engine.ownerName(report.owner)) · ≈\(report.strength) asker")
                            .foregroundStyle(muted)
                    }
                }
                if let siege = engine.state.sieges[province],
                   engine.theater.era == .modern || siege.attacker == player || owner == player {
                    Text("Kuşatma · \(engine.ownerName(siege.attacker)) · %\(Int(siege.progress))")
                        .foregroundStyle(accent)
                    ProgressView(value: siege.progress, total: 100).tint(accent)
                }
                if owner == player {
                    Button("Binalar") { military.open(province: province, construction: true) }
                    recruitment(engine, province: province)
                }
                if military.ownArmies(in: province).count > 1 {
                    selectAllButton(military.ownArmies(in: province).map(\.id))
                }
                ForEach(military.ownArmies(in: province).sorted { $0.id < $1.id }) { army in
                    Button {
                        military.chooseArmy(army.id)
                    } label: {
                        Label("\(army.displayName) · \(army.strength) asker", systemImage: "flag")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(ParchmentButtonStyle())
                }
            } else {
                Text("Ordu kurmak veya diplomasi için haritada bir bölge seç.").foregroundStyle(muted)
                if let capital = engine.held(by: player).first(where: \.isCapital) ?? engine.held(by: player).first {
                    Button("Başkent Bölgesine Git") {
                        focus(capital.center)
                        military.open(province: capital.id)
                    }
                }
            }
            if military.groupArmies.count > 1 {
                groupInfo(engine: engine)
            } else if let id = military.selectedArmy, let army = engine.state.armies[id], army.owner == player {
                armyInfo(army, engine: engine)
            }
            if !military.message.isEmpty {
                Text(military.message).font(FirmanStyle.hand(13)).foregroundStyle(accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func goalLabel(_ goal: LimitedWarGoal, engine: MilitaryEngine) -> String {
        "\(engine.territoryName(in: goal.province) ?? "Vilayet") · \(goal.condition)"
    }

    private func warStatus(against other: String, engine: MilitaryEngine) -> some View {
        let player = engine.state.player
        let goals = engine.limitedGoals(as: player, against: other)
        let reasons = military.negotiationReasons(as: player, against: other)
            ?? engine.negotiationReasons(as: player, against: other)
        let current = engine.limitedGoal(as: player, against: other)
        let key = [other, String(describing: goals), String(describing: current), reasons.1, reasons.2,
                   military.negotiationIssue(with: other) ?? "-"].joined(separator: "|")
        // Cephe bilgisi yalnız gösterdiği değerler değişince yeniden kurulur (menü ve düğme AppKit denetimidir).
        return Memo(key: key) {
            warFront(against: other, engine: engine, goals: goals, reasons: reasons)
        }
        .equatable()
    }

    private func warFront(against other: String, engine: MilitaryEngine, goals: [LimitedWarGoal],
                          reasons: (StateWarPlan.Assessment?, String, String)) -> some View {
        let player = engine.state.player
        return VStack(alignment: .leading, spacing: 5) {
            Divider()
            Text("\(engine.ownerName(other)) cephesi").fontWeight(.semibold)
            if let goal = engine.limitedGoal(as: player, against: other) {
                Text(goalLabel(goal, engine: engine))
                Text("İlerleme · \(goal.heldDays)/\(LimitedWarGoal.duration) gün")
            } else if !goals.isEmpty {
                Menu("Savaş hedefi seç") {
                    ForEach(goals) { goal in
                        Button(goalLabel(goal, engine: engine)) { military.chooseWarGoal(goal, against: other) }
                    }
                }
            }
            Text(reasons.1)
            Text(reasons.2)
            negotiationButton(with: other)
        }
    }

    private func recruitment(_ engine: MilitaryEngine, province: Int) -> some View {
        let kinds = RegimentKind.allCases.filter { $0.era == engine.theater.era }
        let kind = kinds.first { $0 == chosenKind } ?? kinds[0]
        let stats = kind.stats
        let quote = engine.recruitmentQuote(kind, in: province, cityID: military.constructionCityID, campaign: military.campaign)
        return VStack(alignment: .leading, spacing: 5) {
            // Seçim kutusu (AppKit) pahalı: gösterdiği bilgi değişmedikçe yeniden kurulmaz.
            Memo(key: "\(kind.rawValue)|\(kinds.count)|\(String(describing: quote))") {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Birlik Kur").fontWeight(.semibold)
                    Picker("Alay", selection: Binding(get: { kind }, set: { chosenKind = $0 })) {
                        ForEach(kinds) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    Text("\(stats.role.rawValue) · Saldırı \(Int(stats.attack)) · Savunma \(Int(stats.defense)) · Menzil \(stats.range)")
                    Text("Kuşatma \(Int(stats.siege)) · Hız \(number(stats.speed)) · Moral \(Int(stats.morale))")
                    if let id = quote.cityID, let name = HistoricalCityAtlas.citiesByID[id]?.name, let terrain = quote.terrain {
                        Text("\(name) · \(quote.usesCityTerrain ? "Şehir arazisi" : "Vilayet arazisi") · \(terrain.rawValue)")
                        Text("Temel \(quote.baseGold) altın · Arazi +%\(quote.terrainPercent) · Kapasite +%\(quote.capacityPercent)")
                        Text("Eğitim \(quote.trainingDays) gün")
                    }
                }
            }
            .equatable()
            trainingQueue(engine, province: province, cityID: military.constructionCityID)
            Button("Alay Kur · \(quote.gold) altın / \(quote.manpower) güç") {
                military.recruit(kind, displayed: quote)
            }
            .disabled(quote.issue != nil)
            if let issue = quote.issue { Text(issue).foregroundStyle(muted) }
        }
    }

    private func cityRecruitment(_ city: HistoricalCityAtlas.City, in province: Int, engine: MilitaryEngine) -> some View {
        let kind = chosenKind.flatMap { $0.era == .historical ? $0 : nil } ?? .redif
        let quote = engine.recruitmentQuote(kind, cityID: city.id, campaign: military.campaign)
        return VStack(alignment: .leading, spacing: 10) {
            Text(city.name)
                .font(.custom(MapArtwork.atlasDisplayFont, size: 17))
                .padding(.leading, 8)
                .overlay(alignment: .leading) { Rectangle().fill(Color(nsColor: MapArtwork.atlasSelection)).frame(width: 2) }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("\(engine.territoryName(in: province) ?? "Vilayet") · \(quote.usesCityTerrain ? "Şehir arazisi" : "Vilayet arazisi") \(quote.terrain?.rawValue ?? "—")")
                .foregroundStyle(muted)
                .fixedSize(horizontal: false, vertical: true)
            trainingQueue(engine, province: province, cityID: city.id)
            if !military.message.isEmpty {
                Text(military.message).foregroundStyle(accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(comparingCities ? "Alay tekliflerine dön" : "Şehirleri karşılaştır") {
                comparingCities.toggle()
            }
            if comparingCities {
                cityComparison(kind, province: province, engine: engine)
            } else {
                ForEach(RegimentRole.allCases, id: \.self) { role in
                    Text(role == .front ? "Piyade" : role == .flank ? "Süvari" : "Topçu")
                        .fontWeight(.semibold)
                    ForEach(RegimentKind.allCases.filter { $0.era == .historical && $0.stats.role == role }) { item in
                        let row = item == kind ? quote : engine.recruitmentQuote(item, cityID: city.id, campaign: military.campaign)
                        Button { chosenKind = item } label: {
                            HStack(alignment: .top) {
                                Image(systemName: item == kind ? "largecircle.fill.circle" : "circle")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.rawValue).fontWeight(.medium)
                                    Text(recruitmentTerms(row)).foregroundStyle(muted)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(ParchmentButtonStyle(prominent: item == kind))
                        .accessibilityAddTraits(item == kind ? .isSelected : [])
                        if item == kind { recruitmentDetails(quote, day: engine.state.day) }
                    }
                }
                if engine.isCoastal(city.id) { shipRecruitment(city, in: province, engine: engine) }
            }
        }
    }

    /// Tersaneli kıyı şehrinde gemi kurulur: içinde deniz piyadesi taşır, çıkarma yapar.
    private func shipRecruitment(_ city: HistoricalCityAtlas.City, in province: Int, engine: MilitaryEngine) -> some View {
        let player = engine.state.player
        return VStack(alignment: .leading, spacing: 6) {
            Divider()
            Label("Donanma", systemImage: "ferry").fontWeight(.semibold)
            if engine.harborLevel(city.id) < 2 {
                Text("Gemi kurmak için bu şehre tersane gerekli. İnşa et ve ekonomi ekranından kurabilirsin.")
                    .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                Button("Tersane kur") { military.open(province: province, construction: true, cityID: city.id) }
            } else if let order = engine.state.shipOrders?[city.id] {
                Text("Tersanede: \(order.kind.title) · \(order.remaining) gün kaldı").foregroundStyle(accent)
                ProgressView(value: Double(order.kind.days - order.remaining), total: Double(order.kind.days)).tint(accent)
            } else {
                ForEach(ShipKind.allCases) { kind in
                    let issue = engine.shipIssue(kind, at: city.id, owner: player, campaign: military.campaign)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(kind.title).fontWeight(.medium)
                        Text(kind.summary).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                        Text("Ateş \(Int(kind.attack)) · Bombardıman \(Int(kind.bombard)) · \(Int(kind.speed)) km/gün · Yapım \(kind.days) gün")
                            .foregroundStyle(muted)
                        Text("İçinde \(kind.marines) deniz piyadesi (çıkarma yapar) · \(kind.crew) mürettebat · Bakım \(number(kind.upkeep))/gün")
                            .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                        Button("Gemi Kur · \(kind.gold) altın / \(kind.manpower) güç") { military.orderShip(kind, at: city.id) }
                            .buttonStyle(ParchmentButtonStyle(prominent: true))
                            .disabled(issue != nil)
                        if let issue { Text(issue).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true) }
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    private func recruitmentDetails(_ quote: RecruitmentQuote, day: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Temel \(quote.baseGold) altın · Arazi +%\(quote.terrainPercent) · Ulusal kapasite +%\(quote.capacityPercent)")
            Text("Temel bakım · \(number(quote.kind.stats.upkeep)) altın/gün")
            if let issue = quote.issue {
                Text(issue).foregroundStyle(accent)
            } else {
                Text("Tahmini hazır olma · \(trainingDate(day + quote.trainingDays))")
                Text("Eğitim kesintisiz sürerse. Cepheye yürüyüş süresi ayrıca hesaplanır.").foregroundStyle(muted)
            }
            Button("Alay Kur · \(quote.gold) altın") { military.recruit(quote.kind, displayed: quote) }
                .disabled(quote.issue != nil)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func recruitmentTerms(_ quote: RecruitmentQuote) -> String {
        "\(quote.gold) altın · \(quote.manpower) insan gücü · \(quote.trainingDays) gün"
    }

    private func trainingDate(_ day: Int) -> String {
        clock.date(on: day).formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "tr_TR")))
    }

    private func cityComparison(_ kind: RegimentKind, province: Int, engine: MilitaryEngine) -> some View {
        let cities = engine.recruitmentCities(in: compareCountry ? nil : province)
        let occupied = Set((engine.state.regimentTraining ?? []).filter { $0.owner == engine.state.player }.map(\.cityID))
        return VStack(alignment: .leading, spacing: 6) {
            Text(kind.rawValue).fontWeight(.semibold)
            Picker("Kapsam", selection: $compareCountry) {
                Text("Bu vilayet").tag(false)
                Text("Tüm ülke").tag(true)
            }.pickerStyle(.segmented)
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(cities, id: \.id) { city in
                    let quote = engine.recruitmentQuote(kind, cityID: city.id, campaign: military.campaign)
                    Button {
                        comparingCities = false
                        if let openRecruitment { openRecruitment(city.id) }
                        else { military.open(province: quote.province, cityID: city.id, recruitment: true) }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(city.name).fontWeight(.semibold)
                            if compareCountry, let name = engine.territoryName(in: quote.province) {
                                Text(name).foregroundStyle(muted)
                            }
                            Text(recruitmentTerms(quote))
                            Text(occupied.contains(city.id) ? "Eğitim yeri dolu" : "Eğitim yeri boş")
                                .foregroundStyle(occupied.contains(city.id) ? accent : muted)
                            if let issue = quote.issue, !occupied.contains(city.id) {
                                Text(issue).foregroundStyle(muted)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func trainingQueue(_ engine: MilitaryEngine, province: Int, cityID: String?) -> some View {
        ForEach((engine.state.regimentTraining ?? []).filter {
            $0.province == province && $0.owner == engine.state.player && (cityID == nil || $0.cityID == cityID)
        }, id: \.id) { order in
            VStack(alignment: .leading, spacing: 5) {
                Divider()
                Text(order.kind.rawValue).fontWeight(.semibold)
                Text("Kuruluş şehri · \(HistoricalCityAtlas.citiesByID[order.cityID]?.name ?? order.cityID)")
                Text("Konuşlanacağı vilayet · \(engine.territoryName(in: province) ?? "Vilayet")")
                if let total = order.totalDays, total > 0 {
                    AtlasProgress(completed: total - order.remainingDays, total: total)
                    Text("\(total - order.remainingDays)/\(total) eğitim günü tamamlandı").foregroundStyle(muted)
                }
                if order.remainingDays == 0 {
                    Text("Konuşlanma bekliyor").foregroundStyle(accent)
                } else if let reason = engine.trainingPauseReason(in: province, owner: order.owner) {
                    Text("Duraklatıldı · \(reason) · \(order.remainingDays) gün kaldı").foregroundStyle(accent)
                } else {
                    Text("Eğitim sürüyor · \(order.remainingDays) gün kaldı")
                    Text("Tahmini hazır olma · \(trainingDate(engine.state.day + order.remainingDays))")
                        .foregroundStyle(muted)
                }
                if let id = order.id, let refund = engine.trainingRefund(for: id, as: order.owner) {
                    Button("Eğitimi iptal et") {
                        pendingCancellation = Cancellation(id: id, refund: refund, reservedManpower: order.reservedManpower ?? 0)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func armyInfo(_ army: MilitaryArmy, engine: MilitaryEngine) -> some View {
        // Gösterilen her değer anahtarda: ordu, ikmal raporu, komutan, keşif, hedefler, gün ve oyuncu.
        let key = [String(describing: army), String(describing: engine.supply(for: army.owner)[army.id]),
                   String(describing: engine.general(for: army)), String(describing: engine.state.scouts?[army.id]),
                   String(describing: engine.scoutTargets(for: army)), engine.availableGenerals(for: army).map(\.id).joined(separator: ","),
                   "\(military.showsSupply)", "\(engine.state.day)", engine.state.player, "\(engine.hasScout(army.id))",
                   "\(engine.theater.era)"].joined(separator: "|")
        return Memo(key: key) { armyDetails(army, engine: engine) }.equatable()
    }

    private func armyDetails(_ army: MilitaryArmy, engine: MilitaryEngine) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(army.displayName).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
            Text("\(army.strength) asker · \(army.regiments.count) alay · Moral \(Int(army.morale))")
            if let name = engine.general(for: army)?.name {
                Text(name).foregroundStyle(accent).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            if let report = engine.supply(for: army.owner)[army.id] {
                let source = report.source.flatMap { engine.territoryName(in: $0) } ?? "Merkez yok"
                Text("İkmal merkezi · " + source)
                Text(report.route.isEmpty ? "Hat kopuk" : report.route.compactMap { engine.territoryName(in: $0) }.joined(separator: " → "))
                let critical = engine.criticalProvinces(for: army, report: report)
                if !critical.isEmpty {
                    Text("Kaybı hattı keser · " + critical.compactMap { engine.territoryName(in: $0) }.joined(separator: ", "))
                }
                if let received = army.lastSupplyReceived {
                    Text(String(format: "Son gün alınan %.1f", received))
                }
                Text(String(format: "Günlük ihtiyaç %.1f · Beklenen %.1f", report.demand, report.received))
                Text(String(format: "Stok %.1f · Günlük denge %+.1f", report.stock, report.dailyChange))
                if let days = report.remainingDays { Text(String(format: "Açık sürerse %.1f gün", days)) }
                Button(military.showsSupply ? "İkmal hattını gizle" : "İkmal hattını göster") { military.toggleSupply() }
            }
            let foundingCities = Set(army.regiments.compactMap(\.foundingCityID)).sorted()
            if !foundingCities.isEmpty {
                Text("Kuruluş şehri · " + foundingCities.compactMap { HistoricalCityAtlas.citiesByID[$0]?.name }.joined(separator: ", "))
                Text("Konuşlandığı vilayet · \(engine.territoryName(in: army.province) ?? "Vilayet")")
            }
            ForEach(RegimentRole.allCases, id: \.self) { role in
                let units = army.regiments.filter { $0.kind.stats.role == role }
                if !units.isEmpty {
                    Text("\(role.rawValue) · \(units.count) alay · \(units.reduce(0) { $0 + $1.strength }) asker")
                        .foregroundStyle(muted)
                }
            }
            if let march = army.cityMarch {
                Text("\(HistoricalCityAtlas.citiesByID[march.target]?.name ?? march.target) · \(march.remaining) gün kaldı").foregroundStyle(accent)
            } else if let move = army.movement, let destination = engine.theater.territories[move.destination] {
                Text("\(destination.name) · \(move.remaining) gün kaldı").foregroundStyle(accent)
                ProgressView(value: Double(move.days - move.remaining), total: Double(move.days)).tint(accent)
            }
            if let general = engine.general(for: army) {
                Text("Saldırı +%\(Int(general.attack * 100)) · Savunma +%\(Int(general.defense * 100)) · Kuşatma +%\(Int(general.siege * 100)) · Hız +%\(Int(general.speed * 100))")
                    .foregroundStyle(muted)
            }
            if engine.theater.era == .historical {
                if let expedition = engine.state.scouts?[army.id] {
                    Text("Keşifte · Ordu #\(army.id) · Rapor \(expedition.due). gün")
                } else {
                    let targets = engine.scoutTargets(for: army)
                    if !targets.isEmpty {
                        Text("Ordu #\(army.id) iki gün meşgul kalır. Raporda yabancı orduların yaklaşık kuvveti veya vilayetin boş olduğu belirtilir.")
                            .foregroundStyle(muted)
                        Menu("Komşu Vilayeti Keşfet") {
                            ForEach(targets, id: \.self) { target in
                                Button(engine.territoryName(in: target) ?? "Vilayet") { military.scout(army.id, target: target) }
                            }
                        }
                    }
                }
            }
            if army.owner == engine.state.player {
                HStack {
                    Button("Hareket Emri") { military.armMovement() }
                    Button("Takviye") { military.reinforce(army.id) }
                    Button("Bırak") { military.releaseArmies() }
                        .help("Ordu seçimini bırak (Esc)")
                }
                .disabled(engine.hasScout(army.id))
                Menu("Komutan Ata") {
                    ForEach(engine.availableGenerals(for: army)) { general in
                        Button(general.name) { military.appoint(general.id, to: army.id) }
                    }
                    Button("Görevden Al") { military.appoint(nil, to: army.id) }
                }
            }
        }
    }

    /// Büyük müzakere ekranını açar; görüşme mümkün değilse sebebini yazar.
    @ViewBuilder private func negotiationButton(with other: String) -> some View {
        let issue = military.negotiationIssue(with: other)
        Button {
            military.openNegotiation(with: other)
        } label: {
            Label("Barış Müzakeresi", systemImage: "scroll").frame(maxWidth: .infinity)
        }
        .buttonStyle(ParchmentButtonStyle(prominent: true))
        .disabled(issue != nil)
        if let issue { Text(issue).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true) }
    }

    /// "Hepsini Seç": listedeki bütün orduları tek grup yapar; tek emirle birlikte yürürler.
    private func selectAllButton(_ ids: [Int]) -> some View {
        Button {
            military.selectAllArmies(ids)
        } label: {
            Label("Hepsini Seç (\(ids.count))", systemImage: "checkmark.circle")
        }
        .buttonStyle(ParchmentButtonStyle(prominent: true))
        .help("Bu listedeki bütün orduları seç; hedefe sağ tıklayınca hepsi birlikte yürür.")
    }

    private func groupInfo(engine: MilitaryEngine) -> some View {
        let armies = military.groupArmies.compactMap { engine.state.armies[$0] }
        let key = armies.map { "\($0.id):\($0.displayName):\($0.strength):\($0.regiments.count)" }.joined(separator: ",")
        return Memo(key: key) { groupList(armies) }.equatable()
    }

    private func groupList(_ armies: [MilitaryArmy]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(armies.count) ordu seçili").font(.custom(AtlasTheme.titleFont, size: 15))
            Text("\(armies.reduce(0) { $0 + $1.strength }) asker · \(armies.reduce(0) { $0 + $1.regiments.count }) alay")
                .foregroundStyle(muted)
            ForEach(armies) { army in
                Text("• \(army.displayName) · \(army.strength) asker").foregroundStyle(muted)
            }
            Text("Hedefe sağ tıkla: hepsi birlikte yola çıkar.").foregroundStyle(accent)
            HStack {
                Button("Hareket Emri") { military.armMovement() }
                Button("Bırak") { military.releaseArmies() }
                    .help("Ordu seçimini bırak (Esc)")
            }
        }
    }

    private func battleInfo(_ battle: MilitaryBattle, engine: MilitaryEngine, area: MilitaryTerritory) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Muharebe · \(battle.days). gün · Cephe \(area.terrain.width)").fontWeight(.semibold)
                .foregroundStyle(accent)
            if battle.winner == nil {
                let playerAttacks = battle.attacker == engine.state.player
                battleSide(engine.state.player, losses: playerAttacks ? battle.attackerLosses : battle.defenderLosses,
                           in: area.id, engine: engine)
                let foreign = playerAttacks ? battle.defender : battle.attacker
                let foreignLosses = playerAttacks ? battle.defenderLosses : battle.attackerLosses
                Text(engine.ownerName(foreign)).fontWeight(.medium)
                Text(foreignLosses > 0 ? "Kayıp bildirildi · kuvvet bilinmiyor" : "Çatışmada · kuvvet bilinmiyor")
                    .foregroundStyle(muted)
            }
            if let winner = battle.winner {
                Text(winner.isEmpty ? "İki taraf da çekildi" : "Kazanan · \(engine.ownerName(winner))")
                    .foregroundStyle(accent)
            }
        }
    }

    @ViewBuilder
    private func battleSide(_ side: String, losses: Int, in province: Int, engine: MilitaryEngine) -> some View {
        if engine.theater.era == .historical && side != engine.state.player {
            VStack(alignment: .leading, spacing: 2) {
                Text(engine.ownerName(side)).fontWeight(.medium)
                Text(engine.intelligenceSummary(for: engine.state.player, in: province))
                Text("Muharebe kaybı · \(losses)")
            }
        } else {
            let participants = engine.state.armies.values.filter { $0.owner == side && $0.province == province }
            let morale = participants.isEmpty ? 0 : participants.reduce(0) { $0 + $1.morale } / Double(participants.count)
            let deployment = engine.deployment(for: side, in: province)
            VStack(alignment: .leading, spacing: 2) {
                Text(engine.ownerName(side)).fontWeight(.medium)
                Text("Ön \(deployment.front) · Kanat \(deployment.flank) · Destek \(deployment.support)")
                    .foregroundStyle(muted)
                Text("\(participants.reduce(0) { $0 + $1.strength }) asker · Moral \(Int(morale)) · Kayıp \(losses)")
                    .foregroundStyle(muted)
            }
        }
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "tr_TR")))
    }
}

struct RelationControls: View {
    let military: MilitaryController
    let engine: MilitaryEngine
    let owner: String

    var body: some View {
        if let relation = engine.relation(between: engine.state.player, and: owner) {
            VStack(alignment: .leading, spacing: 6) {
                Text("İlişki · \(relation.text)").fontWeight(.semibold)
                if let change = relation.lastChange { Text(change.text).foregroundStyle(Color(nsColor: Parchment.muted)) }
                if let request = relation.request {
                    Button("\(request.kind.title) · Fermanı aç") { _ = military.openDiplomacyFirman(from: owner) }
                }
                ForEach(DiplomaticGesture.allCases) { gesture in
                    if let quote = engine.diplomaticQuote(gesture, toward: owner) {
                        Button {
                            military.changeRelation(with: owner, gesture: gesture)
                        } label: {
                            let sign = quote.adjustment > 0 ? "+" : ""
                            let price = quote.cost > 0 ? " · \(quote.cost) altın" : ""
                            Text("\(gesture.title) · \(sign)\(quote.adjustment)\(price)")
                        }
                        .disabled(quote.issue != nil)
                        if let issue = quote.issue, gesture == .improve
                            || engine.diplomaticQuote(.improve, toward: owner)?.issue != issue {
                            Text(issue).foregroundStyle(Color(nsColor: Parchment.muted))
                        }
                    }
                }
            }
        }
    }
}
