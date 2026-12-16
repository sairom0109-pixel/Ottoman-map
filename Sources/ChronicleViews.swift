import SwiftUI

private enum ChronicleInk {
    static let ink = Color(nsColor: AtlasTheme.ink)
    static let muted = Color(nsColor: AtlasTheme.inkMuted)
    static let brass = Color(nsColor: AtlasTheme.brass)
    static let good = Color(red: 0.20, green: 0.40, blue: 0.20)
    static let bad = Color(nsColor: Parchment.alarm)
    static let seal = Color(red: 0.50, green: 0.13, blue: 0.11)
}

/// Haritanın üstünde, tam pencere: karar bekleyen devlet meselesi, kararın sonucu ve dönem sonu.
/// Denetleyiciyi gözlemez; yalnız `chronicleScreen` değişince yeniden çizilir (HUD başarım kuralı).
struct ChronicleOverlay: View {
    let military: MilitaryController
    let clock: StrategyClock
    let mainMenu: () -> Void
    @State private var screen: MilitaryController.ChronicleScreen?

    var body: some View {
        ZStack {
            if let screen {
                Color.black.opacity(screen == .ending ? 0.55 : 0.32)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}
                switch screen {
                case .event(let id, let day):
                    FirmanReveal {
                        ChronicleEventCard(military: military, clock: clock, eventID: id, day: day)
                    }
                    .id("\(id)-\(day)")
                case .result:
                    ChronicleResultCard(military: military, clock: clock)
                case .ending:
                    ChronicleEndingView(military: military, clock: clock, mainMenu: mainMenu)
                }
            }
        }
        .onReceive(military.$chronicleScreen) { screen = $0 }
    }
}

/// Devlet meselesi: ferman üstünde başlık, metin ve seçenekler (etkileri ve bedeliyle).
struct ChronicleEventCard: View {
    let military: MilitaryController
    let clock: StrategyClock
    let eventID: String
    let day: Int

    var body: some View {
        if let engine = military.engine, let event = engine.chronicleEvent(eventID),
           let pending = engine.state.chronicle?.pending, pending.id == eventID {
            let revenue = engine.chronicleSnapshot(engine.state.player).revenue
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Devlet Meselesi").font(FirmanStyle.hand(20))
                    Spacer()
                    Text(clock.date(on: day).formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "tr_TR"))))
                        .font(.custom(AtlasFonts.text, size: 12))
                        .foregroundStyle(ChronicleInk.muted)
                }
                Rectangle().fill(ChronicleInk.brass.opacity(0.55)).frame(height: 1)
                HStack(alignment: .center, spacing: 14) {
                    ChronicleSeal(icon: event.icon, size: 48)
                    Text(engine.chronicleText(event.title, province: pending.province, partner: pending.partner))
                        .font(FirmanStyle.hand(28))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                Text(engine.chronicleText(event.body, province: pending.province, partner: pending.partner))
                    .font(.custom(AtlasFonts.text, size: 15))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 8) {
                    ForEach(Array(event.choices.enumerated()), id: \.element.id) { index, choice in
                        let issue = engine.chronicleChoiceIssue(choice, revenue: revenue)
                        Button {
                            military.chooseChronicleOption(choice.id)
                        } label: {
                            ChronicleChoiceLabel(title: choice.title,
                                                 lines: engine.effectLines(choice.effects, province: pending.province,
                                                                           partner: pending.partner, revenue: revenue),
                                                 issue: issue)
                        }
                        .buttonStyle(ChronicleChoiceStyle())
                        .disabled(issue != nil)
                        .keyboardShortcut(index == 0 ? KeyboardShortcut("1", modifiers: []) : KeyboardShortcut("2", modifiers: []))
                    }
                }
                .padding(.top, 2)
                Text("Zaman, karar verilene kadar durur.")
                    .font(.custom(AtlasFonts.italic, size: 12))
                    .foregroundStyle(ChronicleInk.muted)
            }
            .foregroundStyle(ChronicleInk.ink)
            .padding(22)
            .frame(width: 520, alignment: .leading)
            .firmanPaper()
        }
    }
}

struct ChronicleChoiceLabel: View {
    let title: String
    let lines: [MilitaryEngine.EffectLine]
    let issue: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.custom(AtlasFonts.interface, size: 14)).fontWeight(.semibold)
            if lines.isEmpty {
                Text("Bir etkisi yok.").font(.custom(AtlasFonts.text, size: 12)).foregroundStyle(ChronicleInk.muted)
            } else {
                ChronicleFlow(spacing: 10, lineSpacing: 3) {
                    ForEach(lines, id: \.self) { line in
                        Text(line.text)
                            .font(.custom(AtlasFonts.text, size: 12.5))
                            .foregroundStyle(line.good ? ChronicleInk.good : ChronicleInk.bad)
                    }
                }
            }
            if let issue {
                Text(issue).font(.custom(AtlasFonts.italic, size: 12)).foregroundStyle(ChronicleInk.bad)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }
}

/// Seçenek kartı: kâğıt rengi zemin, pirinç kenar; üstüne gelince koyulaşır.
struct ChronicleChoiceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ChoiceBody(configuration: configuration)
    }

    private struct ChoiceBody: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled
        @State private var hovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 5)
            configuration.label
                .foregroundStyle(ChronicleInk.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(shape.fill(Color(nsColor: AtlasTheme.paperShade)
                    .opacity(configuration.isPressed ? 0.9 : hovered && enabled ? 0.7 : 0.38)))
                .overlay(shape.strokeBorder(ChronicleInk.brass.opacity(hovered && enabled ? 0.95 : 0.5),
                                            lineWidth: hovered && enabled ? 1.4 : 1))
                .opacity(enabled ? 1 : 0.55)
                .contentShape(shape)
                .onHover { hovered = $0 }
                .animation(.easeOut(duration: 0.12), value: hovered)
        }
    }
}

/// Mühür: koyu kırmızı daire üstünde olay simgesi.
struct ChronicleSeal: View {
    let icon: String
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Circle().fill(ChronicleInk.seal)
            Circle().strokeBorder(Color(red: 0.74, green: 0.34, blue: 0.22), lineWidth: 1.6).padding(3)
            Image(systemName: icon)
                .font(.system(size: size * 0.40, weight: .medium))
                .foregroundStyle(Color(red: 1, green: 0.90, blue: 0.74))
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1)
        .accessibilityHidden(true)
    }
}

/// Satıra sığmayan etkileri alt satıra taşır.
struct ChronicleFlow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrange(subviews, width: bounds.width)
        for (index, point) in layout.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, points: [CGPoint]) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += row + lineSpacing
                row = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: min(width, widest), height: y + row), points)
    }
}

/// Kararın sonucu: kısa ferman; "Devam" zamanı yeniden başlatır.
struct ChronicleResultCard: View {
    let military: MilitaryController
    let clock: StrategyClock

    var body: some View {
        if let result = military.chronicleResult {
            VStack(alignment: .leading, spacing: 12) {
                Text(result.title).font(FirmanStyle.hand(24))
                Rectangle().fill(ChronicleInk.brass.opacity(0.55)).frame(height: 1)
                Text(result.text).font(.custom(AtlasFonts.text, size: 15)).fixedSize(horizontal: false, vertical: true)
                if !result.effects.isEmpty {
                    ChronicleFlow(spacing: 12, lineSpacing: 3) {
                        ForEach(result.effects, id: \.self) { line in
                            Text(line.text)
                                .font(.custom(AtlasFonts.text, size: 13))
                                .foregroundStyle(line.good ? ChronicleInk.good : ChronicleInk.bad)
                        }
                    }
                }
                HStack {
                    Spacer()
                    Button("Devam") {
                        military.dismissChronicleResult()
                        if !military.campaignBlocksTime { clock.playing = true }
                    }
                    .buttonStyle(ParchmentButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
                    .font(.custom(AtlasFonts.interface, size: 13))
                }
            }
            .foregroundStyle(ChronicleInk.ink)
            .padding(22)
            .frame(width: 440, alignment: .leading)
            .firmanPaper()
        }
    }
}

/// Dönem sonu: unvan, güç sıralaması, puan dökümü, millî hedefler ve tarihçe.
struct ChronicleEndingView: View {
    let military: MilitaryController
    let clock: StrategyClock
    let mainMenu: () -> Void

    var body: some View {
        if let engine = military.engine, let chronicle = engine.state.chronicle, let outcome = chronicle.outcome {
            let standings = engine.chronicleStandings()
            let rank = standings.firstIndex { $0.owner == chronicle.owner }.map { $0 + 1 }
            let score = standings.first { $0.owner == chronicle.owner }
            let fallen = outcome == .fallen
            let chain = engine.goalChain(for: chronicle.owner)
            let done = chain.filter { chronicle.goals[$0.id] != nil }.count
            VStack(spacing: 14) {
                Text(fallen ? "DEVLET YIKILDI" : "DÖNEMİN SONU · \(clock.date(on: max(engine.state.day, chronicle.endDay)).formatted(.dateTime.year().locale(Locale(identifier: "tr_TR"))))")
                    .font(.custom(AtlasFonts.interface, size: 12)).tracking(2.6)
                    .foregroundStyle(fallen ? ChronicleInk.bad : ChronicleInk.brass)
                if let image = MilitaryFlags.image(owner: chronicle.owner, era: engine.theater.era) {
                    Image(decorative: image, scale: 1)
                        .resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .frame(height: 46)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(ChronicleInk.brass.opacity(0.7), lineWidth: 1))
                        .saturation(fallen ? 0 : 1)
                }
                Text(MilitaryEngine.chronicleTitle(rank: rank, fallen: fallen)).font(FirmanStyle.hand(44))
                Text(fallen ? "\(engine.ownerName(chronicle.owner)) son toprağını da kaybetti."
                     : "\(engine.ownerName(chronicle.owner)) · güç sıralamasında \(rank ?? standings.count + 1). / \(standings.count)")
                    .font(.custom(AtlasFonts.text, size: 15)).foregroundStyle(ChronicleInk.muted)
                Rectangle().fill(ChronicleInk.brass.opacity(0.5)).frame(height: 1)
                HStack(alignment: .top, spacing: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        if let score { breakdown(score) }
                        highlights(chronicle)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Millî hedefler · \(done)/\(chain.count)").font(.custom(AtlasFonts.interface, size: 13)).fontWeight(.semibold)
                        ForEach(chain) { goal in
                            Label(goal.title, systemImage: chronicle.goals[goal.id] != nil ? "checkmark.seal.fill" : "circle")
                                .font(.custom(AtlasFonts.text, size: 13))
                                .foregroundStyle(chronicle.goals[goal.id] != nil ? ChronicleInk.good : ChronicleInk.muted)
                        }
                        Text("Büyük güçler").font(.custom(AtlasFonts.interface, size: 13)).fontWeight(.semibold).padding(.top, 6)
                        ForEach(Array(standings.prefix(5).enumerated()), id: \.element.owner) { index, item in
                            HStack {
                                Text("\(index + 1).").monospacedDigit().frame(width: 22, alignment: .trailing)
                                Text(engine.ownerName(item.owner)).lineLimit(1)
                                Spacer()
                                Text("\(item.total)").monospacedDigit()
                            }
                            .font(.custom(AtlasFonts.text, size: 13))
                            .fontWeight(item.owner == chronicle.owner ? .bold : .regular)
                        }
                    }
                    .frame(width: 250, alignment: .leading)
                }
                HStack(spacing: 10) {
                    Button("Ana menü", action: mainMenu).buttonStyle(ParchmentButtonStyle())
                    Button(fallen ? "Dünyayı izlemeye devam et" : "Oynamaya devam et") { military.concludeChronicle() }
                        .buttonStyle(ParchmentButtonStyle(prominent: true))
                        .keyboardShortcut(.defaultAction)
                }
                .font(.custom(AtlasFonts.interface, size: 13))
                .padding(.top, 4)
            }
            .foregroundStyle(ChronicleInk.ink)
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
            .frame(width: 640)
            .firmanPaper()
            .shadow(color: .black.opacity(0.4), radius: 24, y: 8)
        }
    }

    /// Tarihçeden son dört an: oyuncunun hikâyesi.
    @ViewBuilder
    private func highlights(_ chronicle: ChronicleState) -> some View {
        let recent = chronicle.entries.suffix(4).reversed()
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Tarihçe").font(.custom(AtlasFonts.interface, size: 13)).fontWeight(.semibold)
                ForEach(Array(recent.enumerated()), id: \.offset) { _, entry in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: entry.goal ? "rosette" : "scroll").foregroundStyle(ChronicleInk.brass)
                        Text(entry.title).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(clock.date(on: entry.day).formatted(.dateTime.year().locale(Locale(identifier: "tr_TR"))))
                            .foregroundStyle(ChronicleInk.muted)
                    }
                    .font(.custom(AtlasFonts.text, size: 12.5))
                }
            }
            .frame(width: 270)
        }
    }

    private func breakdown(_ score: MilitaryEngine.ChronicleScore) -> some View {
        let rows: [(String, String, Int)] = [
            ("Vilayet", "\(score.provinces)", score.provinces * 10), ("Şehir", "\(score.cities)", score.cities * 3),
            ("Islahat", "\(score.reforms)", score.reforms * 6), ("Bina seviyesi", "\(score.buildings)", score.buildings * 2),
            ("Alay", "\(score.regiments)", score.regiments * 2),
            ("Hazine", CampaignOpening.amount(score.gold), score.treasuryPoints), ("Prestij", "", score.prestige)
        ]
        return VStack(alignment: .leading, spacing: 6) {
            Text("Zafer puanı").font(.custom(AtlasFonts.interface, size: 13)).fontWeight(.semibold)
            ForEach(rows, id: \.0) { row in
                HStack {
                    Text(row.0)
                    Spacer()
                    Text(row.1).foregroundStyle(ChronicleInk.muted)
                    Text("\(row.2)").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
                .font(.custom(AtlasFonts.text, size: 13))
            }
            Rectangle().fill(ChronicleInk.brass.opacity(0.5)).frame(height: 1)
            HStack {
                Text("Toplam").fontWeight(.semibold)
                Spacer()
                Text("\(score.total)").font(FirmanStyle.hand(26)).monospacedDigit()
            }
            .font(.custom(AtlasFonts.text, size: 14))
        }
        .frame(width: 270)
    }
}

/// Millî hedefler paneli (sol şerit): zincir, ilerleme, etkin fermanlar, puan ve tarihçe.
/// Yalnız açıkken var olur.
struct NationalGoalsPanel: View {
    @ObservedObject var military: MilitaryController
    let close: () -> Void

    var body: some View {
        let _ = military.revision
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Millî Hedefler").atlasHeading(22)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .foregroundStyle(ChronicleInk.muted)
                    .help("Kapat")
                    .accessibilityLabel("Kapat")
            }
            if military.campaign != nil {
                note("Millî hedefler, olaylar ve zafer puanı serbest oyunda açılır.")
            } else if let engine = military.engine, let owner = military.player {
                summary(engine, owner)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(engine.goalChain(for: owner)) { goal in
                            goalCard(goal, engine: engine)
                        }
                        modifiers(engine, owner)
                        history(engine)
                    }
                    .padding(.trailing, 4)
                }
                .frame(maxHeight: 520)
            } else {
                note("Önce ülkeni seç.")
            }
        }
        .foregroundStyle(ChronicleInk.ink)
        .padding(16)
        .frame(width: 560, alignment: .leading)
        .parchmentPanel()
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.custom(AtlasFonts.text, size: 14)).foregroundStyle(ChronicleInk.muted)
    }

    private func summary(_ engine: MilitaryEngine, _ owner: String) -> some View {
        let standings = engine.chronicleStandings()
        let rank = standings.firstIndex { $0.owner == owner }.map { $0 + 1 }
        let score = standings.first { $0.owner == owner }
        let chronicle = engine.state.chronicle
        let left = max(0, (chronicle?.endDay ?? ChronicleRules.endDay(for: engine.theater.era)) - engine.state.day)
        let endYear = engine.theater.era == .modern ? ChronicleRules.modernEndYear : 1900
        return HStack(spacing: 18) {
            stat("Prestij", "\(chronicle?.prestige ?? 0)", icon: "rosette")
            stat("Zafer puanı", "\(score?.total ?? 0)", icon: "chart.bar")
            stat("Sıra", rank.map { "\($0). / \(standings.count)" } ?? "—", icon: "list.number")
            stat("\(endYear)'e", "\(left) gün", icon: "hourglass")
        }
        .padding(.vertical, 6)
    }

    private func stat(_ title: String, _ value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: icon).font(.custom(AtlasFonts.interface, size: 11)).foregroundStyle(ChronicleInk.muted)
            Text(value).font(.custom(AtlasFonts.text, size: 17)).fontWeight(.semibold).monospacedDigit()
        }
    }

    private func goalCard(_ goal: NationalGoal, engine: MilitaryEngine) -> some View {
        let status = engine.goalStatus(goal)
        let snapshot = engine.chronicleSnapshot(engine.state.player)
        let shape = RoundedRectangle(cornerRadius: 5)
        return HStack(alignment: .top, spacing: 12) {
            ChronicleSeal(icon: goal.icon, size: 34)
                .saturation(status == .active ? 1 : 0.55)
                .opacity(isLocked(status) ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(goal.title).font(.custom(AtlasFonts.interface, size: 14)).fontWeight(.semibold)
                    Spacer()
                    Text("Prestij +\(goal.prestige)").font(.custom(AtlasFonts.text, size: 12)).foregroundStyle(ChronicleInk.brass)
                }
                Text(goal.summary).font(.custom(AtlasFonts.text, size: 13)).foregroundStyle(ChronicleInk.muted)
                    .fixedSize(horizontal: false, vertical: true)
                switch status {
                case .done(let day):
                    Label("Tamamlandı · \(day). gün", systemImage: "checkmark.seal.fill")
                        .font(.custom(AtlasFonts.text, size: 12.5)).foregroundStyle(ChronicleInk.good)
                case .locked(let missing):
                    Text("Önce: " + missing.compactMap { ChronicleCatalog.goalsByID[$0]?.title }.joined(separator: ", "))
                        .font(.custom(AtlasFonts.italic, size: 12.5)).foregroundStyle(ChronicleInk.muted)
                case .active:
                    let items = engine.requirements(goal.when, snapshot: snapshot)
                    let done = items.filter(\.done).count
                    AtlasProgress(completed: done, total: max(1, items.count), unit: "koşul").padding(.vertical, 2)
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        Label(item.text, systemImage: item.done ? "checkmark.circle.fill" : "circle")
                            .font(.custom(AtlasFonts.text, size: 12.5))
                            .foregroundStyle(item.done ? ChronicleInk.good : ChronicleInk.ink)
                    }
                    let reward = engine.effectLines(goal.reward, province: nil, partner: nil, revenue: snapshot.revenue)
                        .filter { !$0.text.hasPrefix("Prestij") }
                    if !reward.isEmpty {
                        Text("Ödül · " + reward.map(\.text).joined(separator: " · "))
                            .font(.custom(AtlasFonts.text, size: 12)).foregroundStyle(ChronicleInk.good)
                    }
                }
            }
        }
        .padding(10)
        .background(shape.fill(Color(nsColor: AtlasTheme.paperShade).opacity(status == .active ? 0.45 : 0.18)))
        .overlay(shape.strokeBorder(ChronicleInk.brass.opacity(status == .active ? 0.7 : 0.3), lineWidth: 1))
    }

    private func isLocked(_ status: MilitaryEngine.GoalStatus) -> Bool {
        if case .locked = status { return true }
        return false
    }

    @ViewBuilder
    private func modifiers(_ engine: MilitaryEngine, _ owner: String) -> some View {
        let active = (engine.state.chronicle?.modifiers ?? []).filter { $0.until >= engine.state.day }
        if !active.isEmpty {
            Text("Süren ferman etkileri").font(.custom(AtlasFonts.interface, size: 13)).fontWeight(.semibold).padding(.top, 6)
            ForEach(Array(active.enumerated()), id: \.offset) { _, item in
                if let effect = Reform.Effect(rawValue: item.effect) {
                    HStack {
                        Text(effect.format(item.percent))
                            .foregroundStyle(effect.isGood(item.percent) ? ChronicleInk.good : ChronicleInk.bad)
                        Spacer()
                        Text("\(item.until - engine.state.day) gün").foregroundStyle(ChronicleInk.muted).monospacedDigit()
                    }
                    .font(.custom(AtlasFonts.text, size: 12.5))
                }
            }
        }
    }

    @ViewBuilder
    private func history(_ engine: MilitaryEngine) -> some View {
        let entries = (engine.state.chronicle?.entries ?? []).suffix(12).reversed()
        if !entries.isEmpty {
            DisclosureGroup("Tarihçe") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(entry.day). gün · \(entry.title)").fontWeight(.semibold)
                            Text(entry.detail).foregroundStyle(ChronicleInk.muted).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.custom(AtlasFonts.text, size: 12.5))
                    }
                }
                .padding(.top, 4)
            }
            .font(.custom(AtlasFonts.interface, size: 13))
            .padding(.top, 6)
        }
    }
}
