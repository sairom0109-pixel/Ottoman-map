import SwiftUI

enum StrategyHUDLayout {
    static let margin: CGFloat = 12
    static let barHeight: CGFloat = 42
    static let railWidth: CGFloat = 42
    static let railHeight: CGFloat = 215
    static let navigatorWidth: CGFloat = 200
    static let navigatorHeight: CGFloat = 148
    static let militaryWidth: CGFloat = 283
}

struct StrategyBar: View {
    let changeScenario: (MapScenario) -> Void
    let saveGame: () -> Void
    let exportGame: () -> Void
    let showMainMenu: () -> Void
    let selectStartingCountry: (Int) -> Void
    let confirmStartingCountry: () -> Void
    let focusCampaignLocation: (Int) -> Void
    let continueAfterCampaign: () -> Void
    let restartCampaign: () -> Void
    @ObservedObject var clock: StrategyClock
    @ObservedObject var military: MilitaryController
    var openInvestment: ((Int, String?) -> Void)? = nil
    var focusNoticeCity: ((String) -> Void)? = nil
    var focusNoticeArmy: ((Int) -> Void)? = nil
    @State private var countrySearch = ""
    @State private var showingLetter = false
    @State private var readingCampaign = false
    @State private var readCampaignNotice: String?
    @State private var showingTreasury = false

    private var campaignNotice: String? {
        guard let campaign = military.campaign else { return nil }
        if campaign.needsOpening(on: military.day) { return "opening" }
        if let owner = campaign.unreadDispatchOwner { return "dispatch-\(owner)" }
        if let event = campaign.pendingEvent(on: military.day) { return "event-\(event.id)-\(military.day)" }
        if campaign.progress.outcome != nil { return "outcome" }
        if campaign.openingDecision?.meeting?.reply != nil { return "meeting" }
        return nil
    }

    private var unreadCampaignNotice: Bool {
        campaignNotice != nil && campaignNotice != readCampaignNotice
    }
    private var metrics: [(String, String, String)] {
        guard let engine = military.engine, let funds = engine.state.treasuries[engine.state.player] else {
            return [("centsign.circle", "Hazine", "—"), ("wallet.bifold", "Harcanabilir", "—"),
                    ("chart.line.uptrend.xyaxis", "Günlük net", "—")]
        }
        let owner = engine.state.player
        let balance = engine.dailyBalance(for: owner)
        let locale = Locale(identifier: "tr_TR")
        return [("centsign.circle", "Hazine", CampaignOpening.amount(engine.treasuryGold(for: owner))),
                ("wallet.bifold", "Harcanabilir", CampaignOpening.amount(funds.gold)),
                ("chart.line.uptrend.xyaxis", "Günlük net",
                 (balance > 0 ? "+" : "") + balance.formatted(.number.precision(.fractionLength(0...2)).locale(locale))),
                ("flag", "Alay", "\(engine.recruitmentCapacityUsed(owner))/\(engine.regimentLimit(owner))")]
    }

    var body: some View {
        Group {
            if military.choosingCountry {
                countrySetup
            } else {
                // Hazine hesabı pahalı: üç yerleşim denemesi için bir kez yapılır.
                let values = military.barMetrics { metrics }
                ViewThatFits(in: .horizontal) {
                    content(values, compact: false)
                    content(values, compact: true)
                    content(values, compact: true, minimal: true)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: StrategyHUDLayout.barHeight)
        .strategyPanel()
        .scaledPopover(isPresented: $showingLetter, arrowEdge: .bottom) {
            if readingCampaign {
                let notice = campaignNotice
                FirmanReveal(onOpen: { readCampaignNotice = notice }) {
                    ViewThatFits(in: .vertical) {
                        campaignLetter
                        ScrollView { campaignLetter }
                            .frame(width: 416, height: 620)
                    }
                    .frame(maxHeight: 620)
                }
                .id(notice ?? "campaign")
            } else if let notice = military.unreadNotices.first {
                let request = military.engine?.playerRequest.flatMap { $0.id == notice.diplomaticRequestID ? $0 : nil }
                FirmanReveal {
                    NoticeFirman(notice: notice, date: clock.date(on: notice.day), acknowledge: {
                        military.acknowledgeNotice(notice.id)
                        if military.unreadNotices.isEmpty { showingLetter = false }
                    }, showCampaign: military.campaign == nil ? nil : { openCampaignLetter() },
                                  showProvince: notice.cityID.flatMap { id in
                                    focusNoticeCity.map { focus in { focus(id); showingLetter = false } }
                                  } ?? notice.provinceKey
                                    .flatMap { military.engine?.theater.provinceIDsByKey[$0] }
                                    .map { province in { focusCampaignLocation(province); showingLetter = false } },
                                  close: { showingLetter = false },
                                  showArmy: military.noticeArmy(notice).flatMap { id in
                                      focusNoticeArmy.map { focus in {
                                          guard military.noticeArmy(notice) == id else { return }
                                          focus(id)
                                          showingLetter = false
                                      } }
                                  },
                                  reply: request.map { item in { accepted in
                                      if military.replyToDiplomacy(item.id, accepted: accepted) { showingLetter = false }
                                  } },
                                  replyIssue: request.flatMap { item in
                                      military.engine?.requestIssue(item, as: item.recipient, campaign: military.campaign)
                                  })
                }
                .id(notice.id)
            }
        }
        .onChange(of: military.requestedNoticeID) { id in
            guard id != nil else { return }
            showingTreasury = false
            readingCampaign = false
            showingLetter = true
            military.clearRequestedNotice()
        }
    }

    private var campaignLetter: some View {
        CampaignPanel(military: military, clock: clock, focus: focusCampaignLocation,
                      close: { showingLetter = false }, continueAfterCampaign: continueAfterCampaign,
                      restartCampaign: restartCampaign)
    }

    /// Yeni oyun adım şeridi: ① Ülke seç — ② Senaryo — ③ Başla. Seçim kartı sağda (NewGameSetup).
    /// Dar pencerede önce başlık, sonra adım adları, en son düğme yazıları düşer.
    private var countrySetup: some View {
        ViewThatFits(in: .horizontal) {
            countrySetupRow(level: 0)
            countrySetupRow(level: 1)
            countrySetupRow(level: 2)
            countrySetupRow(level: 3)
        }
        .frame(maxWidth: .infinity)
        .font(.custom(AtlasFonts.interface, size: 13))
        .buttonStyle(MapControlButtonStyle())
        .scaledPopover(isPresented: $military.showingCountryList) { countryList }
    }

    private func countrySetupRow(level: Int) -> some View {
        HStack(spacing: level >= 2 ? 6 : 10) {
            Button(action: showMainMenu) {
                if level >= 3 { Image(systemName: "chevron.left") } else { Label("Menü", systemImage: "chevron.left") }
            }
            .help("Ana Menüye Dön")
            .accessibilityLabel("Ana Menüye Dön")
            if level == 0 {
                Rectangle().fill(Color(nsColor: AtlasTheme.brass).opacity(0.35)).frame(width: 1, height: 20)
                Text("YENİ OYUN")
                    .font(.custom(AtlasFonts.interface, size: 12)).tracking(2.4)
                    .foregroundStyle(Color(nsColor: AtlasTheme.brassLight))
                    .fixedSize()
            }
            Spacer(minLength: 4)
            setupSteps(named: level < 2)
            Spacer(minLength: 4)
            scenarioPicker(compact: true)
            Button {
                countrySearch = ""
                military.showingCountryList = true
            } label: {
                if level >= 3 { Image(systemName: "list.bullet") } else { Label("Ülke Listesi", systemImage: "list.bullet") }
            }
            .help("Ülke Listesi")
            .accessibilityLabel("Ülke Listesi")
        }
        .lineLimit(1)
        .fixedSize(horizontal: level < 3, vertical: false)
    }

    private func setupSteps(named: Bool) -> some View {
        let current = military.candidateOwner == nil ? 1 : military.setupStep
        let steps = ["Ülke seç", "Senaryo", "Başla"]
        return HStack(spacing: 6) {
            ForEach(steps.indices, id: \.self) { index in
                let number = index + 1
                let done = number < current
                let active = number == current
                HStack(spacing: 6) {
                    ZStack {
                        Circle().fill(Color(nsColor: active ? AtlasTheme.brassLight : AtlasTheme.navyDeep))
                        Circle().strokeBorder(Color(nsColor: AtlasTheme.brass).opacity(active || done ? 1 : 0.45), lineWidth: 1)
                        if done {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Color(nsColor: AtlasTheme.brassLight))
                        } else {
                            Text("\(number)").font(.custom(AtlasFonts.interface, size: 12))
                                .foregroundStyle(Color(nsColor: active ? AtlasTheme.navyDeep : AtlasTheme.ivory.withAlphaComponent(0.6)))
                        }
                    }
                    .frame(width: 20, height: 20)
                    if named || active {
                        Text(steps[index])
                            .fixedSize()
                            .foregroundStyle(Color(nsColor: active ? AtlasTheme.ivory : AtlasTheme.ivory.withAlphaComponent(done ? 0.8 : 0.45)))
                    }
                }
                if index < steps.count - 1 {
                    Rectangle().fill(Color(nsColor: AtlasTheme.brass).opacity(done ? 0.9 : 0.35)).frame(width: named ? 26 : 12, height: 1)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Adım \(current) / 3: \(steps[current - 1])")
    }

    private var countryList: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Ülke veya bölge ara", text: $countrySearch)
                .textFieldStyle(.roundedBorder)
            if let engine = military.engine {
                let territories = engine.theater.territories.values.sorted {
                    let order = $0.name.localizedStandardCompare($1.name)
                    return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
                }
                let search = countrySearch.trimmingCharacters(in: .whitespacesAndNewlines)
                List(territories.filter {
                    search.isEmpty || $0.name.localizedStandardContains(search)
                        || engine.ownerName(engine.state.owners[$0.id] ?? $0.owner).localizedStandardContains(search)
                }, id: \.id) { area in
                    Button {
                        selectStartingCountry(area.id)
                        military.showingCountryList = false
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(area.name)
                            let owner = engine.ownerName(engine.state.owners[area.id] ?? area.owner)
                            if area.name != owner { Text(owner).font(.caption).foregroundStyle(.secondary) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .frame(width: 290, height: 330)
    }

    private func content(_ metrics: [(String, String, String)], compact: Bool, minimal: Bool = false) -> some View {
        HStack(spacing: minimal ? 4 : compact ? 8 : 16) {
            let values = minimal ? Array(metrics.prefix(3)) : metrics
            ForEach(values.indices, id: \.self) { index in
                let metric = values[index]
                if index == 0 {
                    Button {
                        showingLetter = false
                        showingTreasury.toggle()
                    } label: {
                        metricLabel(metric, compact: compact, minimal: minimal)
                    }
                    .buttonStyle(MapControlButtonStyle())
                    .help("Son kapanan günün hazine defterini aç")
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                    .scaledPopover(isPresented: $showingTreasury, arrowEdge: .bottom) {
                        let owner = military.player
                        let engine = military.engine
                        TreasuryReceiptView(report: engine?.state.treasuryDay,
                                            commitments: engine?.regionalDueSummary() ?? [],
                                            investments: owner.flatMap { engine?.ongoingInvestments(for: $0) } ?? [],
                                            pending: engine?.state.treasuryPending?.movements ?? [], clock: clock,
                                            close: { showingTreasury = false },
                                            openInvestment: { item in
                                                showingTreasury = false
                                                if let openInvestment { openInvestment(item.province, item.cityID) }
                                                else { military.open(province: item.province, construction: true, cityID: item.cityID) }
                                            })
                    }
                } else {
                    metricLabel(metric, compact: compact, minimal: minimal)
                }
            }
            Spacer(minLength: 6)
            if military.campaign == nil {
                scenarioPicker(compact: compact)
            }
            if military.campaign != nil || !military.unreadNotices.isEmpty { letterButton(compact: compact, minimal: minimal) }
            timeControls(compact: compact)
            gameMenu
        }
        .font(.system(size: compact ? 10 : 12, weight: .semibold))
    }

    private func metricLabel(_ metric: (String, String, String), compact: Bool, minimal: Bool) -> some View {
        let (icon, label, value) = metric
        return HStack(spacing: 4) {
            if !compact { Image(systemName: icon).foregroundStyle(Color(nsColor: MapArtwork.brass)) }
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: minimal ? 8 : 9)).foregroundStyle(Color(nsColor: MapArtwork.muted))
                Text(value).monospacedDigit().foregroundStyle(Color(nsColor: MapArtwork.ivory))
                    .lineLimit(1).minimumScaleFactor(0.72)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .frame(width: minimal ? 49 : compact ? 65 : 76, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label == "Alay" ? "\(label) \(value)" : "\(label) \(value) altın")
        .help(label == "Günlük net" ? "Bir sonraki gün başında beklenen harcanabilir altın farkı" : label)
    }

    private func openCampaignLetter() {
        showingTreasury = false
        readingCampaign = true
        showingLetter = true
    }

    private func letterButton(compact: Bool, minimal: Bool) -> some View {
        let unread = unreadCampaignNotice || !military.unreadNotices.isEmpty
        let label = unread ? "Bildirim geldi" : "Kampanya fermanı"
        return Button {
            showingTreasury = false
            if unreadCampaignNotice || military.unreadNotices.isEmpty {
                openCampaignLetter()
            } else {
                readingCampaign = false
                showingLetter = true
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: unread ? "envelope.badge.fill" : "scroll")
                if (unread && (!minimal || military.campaign != nil)) || !compact {
                    Text(label).font(FirmanStyle.hand(compact ? 12 : 14))
                }
            }
            .foregroundStyle(Color(nsColor: MapArtwork.brass))
            .padding(.horizontal, 6)
            .frame(height: 27)
        }
        .buttonStyle(MapControlButtonStyle())
        .fixedSize()
        .help(label)
        .accessibilityLabel(label)
        .keyboardShortcut("f", modifiers: [.command, .shift])
    }

    private var date: Date {
        clock.date(on: clock.turn - 1)
    }

    private var gameMenu: some View {
        Menu {
            Button("Oyunu Kaydet", action: saveGame)
                .keyboardShortcut("s", modifiers: .command)
            Button("Kaydı Dışa Aktar…", action: exportGame)
            Divider()
            Button("Ana Menüye Dön", action: showMainMenu)
        } label: {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(Color(nsColor: MapArtwork.ivory))
                .frame(width: 26, height: 27)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Oyun menüsü")
        .help("Oyun menüsü")
    }

    private func scenarioPicker(compact: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(MapScenario.allCases, id: \.self) { option in
                Button {
                    guard clock.scenario != option else { return }
                    changeScenario(option)
                } label: {
                    Text(compact && option == .modern ? "2026" : option.title)
                        .padding(.horizontal, 6)
                        .frame(height: 27)
                        .background {
                            if clock.scenario == option {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color(nsColor: MapArtwork.brass).opacity(0.22))
                            }
                        }
                }
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(clock.scenario == option ? .isSelected : [])
                .help(option == .historical ? "1 Ocak 1877 · Dönem haritalarına dayalı şematik kapsam" : option.title)
            }
        }
        .buttonStyle(MapControlButtonStyle())
        .fixedSize()
    }

    private func timeControls(compact: Bool) -> some View {
        HStack(spacing: 3) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(date, format: .dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "tr_TR")))
                    .foregroundStyle(Color(nsColor: MapArtwork.ivory))
                Text(military.moving ? "Hedefe tıkla" : clock.playing ? "Tur \(clock.turn)" : "Duraklatıldı").font(.system(size: 9))
                    .foregroundStyle(Color(nsColor: military.moving ? MapArtwork.brass : MapArtwork.muted))
            }
            .padding(.trailing, compact ? 1 : 4)
            Button {
                clock.playing.toggle()
            } label: {
                Image(systemName: clock.playing ? "pause.fill" : "play.fill").frame(width: 24, height: 27)
            }
            .accessibilityLabel(clock.playing ? "Duraklat" : "Oynat")
            .help(playHelp)
            .disabled(military.campaignBlocksTime && !clock.playing)
            Button {
                clock.cycleSpeed()
            } label: {
                Text("\(clock.speed)×").frame(width: 25, height: 27)
            }
            .accessibilityLabel("Hız \(clock.speed) kat")
            .help("Oyun hızını değiştir")
        }
        .buttonStyle(MapControlButtonStyle())
        .fixedSize(horizontal: true, vertical: false)
    }

    private var playHelp: String {
        if military.campaign?.progress.outcome != nil { return "Kampanya sona erdi." }
        if military.campaignBlocksTime { return "Devam etmek için kampanya kararını ver." }
        return clock.playing ? "Duraklat (Boşluk)" : "Oynat (Boşluk)"
    }
}

struct StrategyRail: View {
    let importBoundaries: () -> Void
    let openMilitary: () -> Void
    let openConstruction: () -> Void
    /// Gözlenmez: rail her motor değişikliğinde yeniden çizilmesin. Islahat paneli kendisi gözler.
    var military: MilitaryController? = nil
    private enum Menu: String, CaseIterable, Identifiable {
        case army, diplomacy, economy, administration, goals, layers
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .army: "shield.lefthalf.filled"
            case .diplomacy: "person.2"
            case .economy: "building.columns"
            case .administration: "gearshape"
            case .goals: "flag.checkered"
            case .layers: "square.3.layers.3d"
            }
        }
        var title: String {
            switch self {
            case .army: "Ordu"
            case .diplomacy: "Diplomasi"
            case .economy: "Ekonomi"
            case .administration: "Yönetim ve teknoloji"
            case .goals: "Millî hedefler"
            case .layers: "Harita katmanları"
            }
        }
        var detail: String {
            switch self {
            case .army: "Alaylar ve komutanlar"
            case .diplomacy: "Savaş ve barış"
            case .economy: "Bölge binaları ve günlük gelir"
            case .administration: "Islahatlar"
            case .goals: "Hedefler, prestij ve zafer puanı"
            case .layers: "Siyasi görünüm ve yakınlaştırmaya bağlı idari sınırlar."
            }
        }
    }

    @State private var active: Menu?

    var body: some View {
        VStack(spacing: 3) {
            ForEach(Menu.allCases) { item in
                Button {
                    if item == .army || item == .diplomacy {
                        active = nil
                        openMilitary()
                    } else if item == .economy {
                        active = nil
                        openConstruction()
                    } else {
                        active = active == item ? nil : item
                    }
                } label: {
                    Image(systemName: item.icon)
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 34, height: 31)
                }
                .help(item.title)
                .accessibilityLabel(item.title)
                .scaledPopover(isPresented: Binding(get: { active == item }, set: { if !$0 && active == item { active = nil } }),
                         arrowEdge: .trailing) {
                    if item == .administration, let military {
                        ReformPanel(military: military, close: { active = nil })
                    } else if item == .goals, let military {
                        NationalGoalsPanel(military: military, close: { active = nil })
                    } else {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(item.title).font(.custom(AtlasTheme.titleFont, size: 15))
                            .foregroundStyle(Color(nsColor: MapArtwork.ivory))
                        Text(item.detail).font(.system(size: 11))
                            .foregroundStyle(Color(nsColor: MapArtwork.muted))
                            .fixedSize(horizontal: false, vertical: true)
                        if item == .layers {
                            Button("İdari sınır GeoJSON dosyası aç") {
                                active = nil
                                importBoundaries()
                            }
                            .font(.system(size: 11, weight: .semibold))
                        }
                    }
                    .padding(14)
                    .frame(width: 226, alignment: .leading)
                    .strategyPanel()
                    }
                }
            }
        }
        .buttonStyle(MapControlButtonStyle())
        .frame(width: StrategyHUDLayout.railWidth, height: StrategyHUDLayout.railHeight)
        .strategyPanel()
    }
}
