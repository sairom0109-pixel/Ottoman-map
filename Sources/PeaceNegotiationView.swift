import SwiftUI

/// Açık barış müzakeresi: taslak antlaşma ve elçiyle yazışma.
struct NegotiationSession: Equatable {
    struct Line: Equatable, Identifiable {
        enum Speaker { case player, envoy }
        let id = UUID()
        let speaker: Speaker
        let text: String
    }

    /// Elçinin sabrı: bu kadar reddedilen tekliften sonra masadan kalkar.
    static let patience = 3

    let other: String
    var draft: PeaceTreaty
    var log: [Line] = []
    var rejections = 0
    var closed = false
    var signed: String?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.other == rhs.other && lhs.draft == rhs.draft && lhs.log == rhs.log && lhs.closed == rhs.closed && lhs.signed == rhs.signed
    }

    static func greeting(table: NegotiationTable, engine: MilitaryEngine) -> String {
        let stance: String = switch table.score {
        case 40...: "Ordularınızın üstünlüğünü inkâr edecek değiliz. Makul şartlar konuşmaya hazırız."
        case 10..<40: "Savaş sizin lehinize dönmüş olabilir, ama henüz bitmiş değil."
        case -10..<10: "Cephe dengede. İki taraf da kan dökmeye devam etmek zorunda değil."
        case -40 ..< -10: "Ordularımız ilerliyor. Barış istiyorsanız bunun bir bedeli olacak."
        default: "Teslim şartlarınızı dinlemeye geldik."
        }
        return "\(engine.ownerName(table.other)) adına selamlar. \(stance)"
    }

    static func acceptance(_ verdict: NegotiationVerdict) -> String {
        verdict.margin >= 15 ? "Şartlarınız kabulümüzdür. Antlaşma mühürlendi; Allah barışı daim etsin."
            : "Ağır şartlar… ama halkımız savaştan bıktı. Kabul ediyoruz. Antlaşma mühürlendi."
    }

    static func rejection(_ verdict: NegotiationVerdict, table: NegotiationTable, last: Bool) -> String {
        let heaviest = verdict.items.filter { $0.cost > 0 }.max { $0.cost < $1.cost }
        let objection = heaviest.map { "Özellikle “\($0.title)” maddesini kabul edemeyiz." } ?? ""
        let tone: String = switch verdict.margin {
        case -12..<0: "Az kaldı, ama bu haliyle imzalayamayız."
        case -35 ..< -12: "Bu şartlar halkımız için ağır."
        default: "Bu teklif bir hakarettir."
        }
        let leaving = last ? " Görüşmeyi burada kesiyoruz; elçimiz bir hafta masaya dönmeyecek." : ""
        return "\(tone) \(objection)\(leaving)"
    }

    enum Perspective { case player, envoy }

    static func summary(_ treaty: PeaceTreaty, table: NegotiationTable, engine: MilitaryEngine,
                        perspective: Perspective = .player) -> String {
        var parts: [String] = []
        let lands = Dictionary(uniqueKeysWithValues: table.allLand.map { ($0.id, $0) })
        let toPlayer = treaty.land.filter { $0.value == table.player && lands[$0.key]?.rightful == table.other }.compactMap { lands[$0.key]?.name }
        let toOther = treaty.land.filter { $0.value == table.other && lands[$0.key]?.rightful == table.player }.compactMap { lands[$0.key]?.name }
        let returned = treaty.land.filter { entry in
            guard let land = lands[entry.key] else { return false }
            return land.occupied && land.rightful == entry.value
        }.count
        if !toPlayer.isEmpty { parts.append("\(toPlayer.sorted().prefix(4).joined(separator: ", "))\(toPlayer.count > 4 ? " ve \(toPlayer.count - 4) yer daha" : "") \(engine.ownerName(table.player)) tarafına kalır") }
        if !toOther.isEmpty { parts.append("\(toOther.sorted().prefix(4).joined(separator: ", "))\(toOther.count > 4 ? " ve \(toOther.count - 4) yer daha" : "") \(engine.ownerName(table.other)) tarafına kalır") }
        if returned > 0 { parts.append("\(returned) işgal edilmiş yer eski sahibine döner") }
        if let money = treaty.indemnity, money.total > 0 {
            parts.append("\(engine.ownerName(money.payer)) \(Int(money.total)) altın tazminat öder\(money.installments > 1 ? " (\(money.installments) taksit)" : "")")
        }
        if let vassal = treaty.vassal { parts.append("\(engine.ownerName(vassal)) tabi devlet olur") }
        if let cut = treaty.disarmament { parts.append("\(engine.ownerName(cut.side)) ordusunun %\(Int(cut.share * 100))'ini terhis eder") }
        if let giver = treaty.tradeConcession { parts.append("\(engine.ownerName(giver)) ticaret ayrıcalığı verir") }
        if treaty.friendship { parts.append("dostluk antlaşması") }
        parts.append("\(treaty.truceDays) gün ateşkes")
        return parts.joined(separator: "; ") + "."
    }
}

// MARK: - Ekran

struct PeaceNegotiationView: View {
    @ObservedObject var military: MilitaryController

    private let ink = Color(nsColor: AtlasTheme.ink)
    private let muted = Color(nsColor: AtlasTheme.inkMuted)
    private let brass = Color(nsColor: AtlasTheme.brass)
    private let ivory = Color(nsColor: AtlasTheme.ivory)
    private let good = Color(red: 0.24, green: 0.45, blue: 0.24)
    private let bad = Color(red: 0.62, green: 0.18, blue: 0.12)

    var body: some View {
        if let session = military.negotiation, let engine = military.engine {
            let table = engine.negotiationTable(with: session.other)
            let verdict = engine.evaluate(session.draft, table: table)
            GeometryReader { geometry in
                ZStack {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    card(session: session, table: table, verdict: verdict, engine: engine)
                        .frame(width: min(1120, geometry.size.width - 40), height: min(720, geometry.size.height - 40))
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
    }

    private func card(session: NegotiationSession, table: NegotiationTable, verdict: NegotiationVerdict,
                      engine: MilitaryEngine) -> some View {
        VStack(spacing: 0) {
            header(table: table, engine: engine)
            HStack(alignment: .top, spacing: 0) {
                ScrollView { standing(table: table, verdict: verdict, engine: engine).padding(16) }
                    .frame(width: 270)
                Divider()
                ScrollView { clauses(session.draft, table: table, engine: engine).padding(18) }
                    .disabled(session.closed || session.signed != nil)
                    .frame(maxWidth: .infinity)
                Divider()
                envoy(session: session, table: table, verdict: verdict, engine: engine)
                    .frame(width: 300)
            }
        }
        .foregroundStyle(ink)
        .font(.custom(AtlasFonts.interfaceMedium, size: 14))
        // Kâğıt zemin açık renk: sistem denetimleri (seçiciler, kutucuklar) açık görünümde çizilsin.
        .environment(\.colorScheme, .light)
        .tint(Color(nsColor: AtlasTheme.navy))
        .parchmentPanel()
        .shadow(color: .black.opacity(0.5), radius: 30, y: 10)
    }

    // MARK: Başlık

    private func header(table: NegotiationTable, engine: MilitaryEngine) -> some View {
        let opened = engine.relationRecord(CountryPair(table.player, table.other)).warPlan?.openedDay
        return HStack(spacing: 18) {
            flag(table.player, era: engine.theater.era, size: 54)
            VStack(spacing: 3) {
                Text("BARIŞ MÜZAKERESİ")
                    .font(.custom(AtlasFonts.display, size: 26))
                    .tracking(5)
                    .foregroundStyle(Color(nsColor: AtlasTheme.brassLight))
                Text("\(engine.ownerName(table.player))  ·  \(engine.ownerName(table.other))")
                    .font(.custom(AtlasFonts.display, size: 18))
                    .foregroundStyle(ivory)
                Text("Gün \(engine.state.day)\(opened.map { " · Savaş \(engine.state.day - $0) gündür sürüyor" } ?? "") · Müzakere süresince zaman durur")
                    .font(.custom(AtlasFonts.italic, size: 13))
                    .foregroundStyle(ivory.opacity(0.75))
            }
            .frame(maxWidth: .infinity)
            flag(table.other, era: engine.theater.era, size: 54)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(LinearGradient(colors: [Color(nsColor: AtlasTheme.navy), Color(nsColor: AtlasTheme.navyDeep)],
                                   startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .bottom) { Rectangle().fill(brass).frame(height: 1.5) }
    }

    // MARK: Sol: savaşın durumu

    private func standing(table: NegotiationTable, verdict: NegotiationVerdict, engine: MilitaryEngine) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Savaşın Durumu")
            gauge(value: table.score, label: table.score >= 0 ? "Lehine \(table.score)" : "Aleyhine \(-table.score)")
            ForEach(Array(table.factors.enumerated()), id: \.offset) { _, factor in
                row(factor.title, value: factor.value)
            }
            if table.factors.isEmpty { Text("Cephede belirgin bir üstünlük yok.").foregroundStyle(muted) }
            Divider()
            sectionTitle("Karşı Tarafın Tutumu")
            if table.willingnessReasons.isEmpty {
                Text("Barışa özel bir ihtiyaç duymuyor.").foregroundStyle(muted)
            } else {
                ForEach(table.willingnessReasons, id: \.self) { Text("• \($0.prefix(1).uppercased() + $0.dropFirst())").foregroundStyle(muted) }
            }
            Divider()
            sectionTitle("Kabul Eğilimi")
            gauge(value: max(-100, min(100, verdict.margin * 2)), label: verdict.mood)
            Text("Maddelerin onlar için ağırlığı").font(.custom(AtlasFonts.interface, size: 13))
            ForEach(Array(verdict.items.enumerated()), id: \.offset) { _, item in
                row(item.title, value: -item.cost)
            }
            Text("Toplam yük \(verdict.cost) · Tolerans \(table.score + table.willingness)")
                .font(.custom(AtlasFonts.italic, size: 12.5)).foregroundStyle(muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Orta: maddeler

    private func clauses(_ treaty: PeaceTreaty, table: NegotiationTable, engine: MilitaryEngine) -> some View {
        let player = table.player, other = table.other
        let otherName = engine.ownerName(other)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Antlaşma Taslağı").font(.custom(AtlasFonts.display, size: 22))
                Spacer()
                Button("Statüko") { military.resetTreaty(white: false) }
                    .help("Herkes elindekini tutar")
                Button("Beyaz barış") { military.resetTreaty(white: true) }
                    .help("Savaş öncesi sınırlara dönülür")
            }
            .buttonStyle(ParchmentButtonStyle())

            clause("I", "Toprak") {
                if table.occupied.isEmpty {
                    Text("Bu savaşta el değiştiren toprak yok.").foregroundStyle(muted)
                }
                ForEach(table.occupied) { land in
                    landRow(land, engine: engine) {
                        Picker("", selection: landBinding(land)) {
                            Text("Sende").tag(player)
                            Text("Onlarda").tag(other)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 150)
                    }
                }
                if !table.demandable.isEmpty {
                    Text("Talep edilebilecek topraklar").font(.custom(AtlasFonts.interface, size: 13)).padding(.top, 4)
                    ForEach(table.demandable) { land in
                        landRow(land, engine: engine) {
                            Toggle("Talep et", isOn: transferBinding(land, to: player)).toggleStyle(.checkbox)
                        }
                    }
                }
                if !table.offerable.isEmpty {
                    Text("Barış için verilebilecek topraklar").font(.custom(AtlasFonts.interface, size: 13)).padding(.top, 4)
                    ForEach(table.offerable) { land in
                        landRow(land, engine: engine) {
                            Toggle("Teklif et", isOn: transferBinding(land, to: other)).toggleStyle(.checkbox)
                        }
                    }
                }
            }

            clause("II", "Savaş Tazminatı") {
                let payer = treaty.indemnity?.payer
                Picker("Ödeyen", selection: Binding(get: { payer ?? "" }, set: { value in
                    military.updateTreaty { draft in
                        if value.isEmpty { draft.indemnity = nil; return }
                        let gold = value == other ? table.otherGold : table.playerGold
                        let suggested = max(10, (min(gold, (value == other ? table.otherIncome : table.playerIncome) * 15) / 10).rounded() * 10)
                        draft.indemnity = .init(payer: value, total: draft.indemnity?.total ?? suggested,
                                                installments: draft.indemnity?.installments ?? 1)
                    }
                })) {
                    Text("Tazminat yok").tag("")
                    Text("\(otherName) öder").tag(other)
                    Text("Sen ödersin").tag(player)
                }
                .pickerStyle(.segmented)
                if let money = treaty.indemnity {
                    let limit = max(20, ((money.payer == other ? table.otherGold + table.otherIncome * 40
                                                               : table.playerGold + table.playerIncome * 40) / 10).rounded() * 10)
                    HStack {
                        Slider(value: Binding(get: { min(money.total, limit) }, set: { value in
                            military.updateTreaty { $0.indemnity?.total = (value / 10).rounded() * 10 }
                        }), in: 10...limit)
                        Text("\(Int(money.total)) altın").font(.custom(AtlasFonts.display, size: 17)).frame(width: 96, alignment: .trailing)
                    }
                    Picker("Ödeme", selection: Binding(get: { money.installments }, set: { value in
                        military.updateTreaty { $0.indemnity?.installments = value }
                    })) {
                        ForEach(PeaceTreaty.installmentChoices, id: \.self) { count in
                            Text(count == 1 ? "Peşin" : "\(count) taksit").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(money.installments == 1 ? "Tutar imzada hazineden hazineye geçer."
                         : "Her 7 günde bir \(Int(money.total / Double(money.installments))) altın ödenir.")
                        .font(.custom(AtlasFonts.italic, size: 12.5)).foregroundStyle(muted)
                }
            }

            clause("III", "Tabiiyet (Vasallık)") {
                Picker("Tabiiyet", selection: Binding(get: { treaty.vassal ?? "" }, set: { value in
                    military.updateTreaty { $0.vassal = value.isEmpty ? nil : value }
                })) {
                    Text("Yok").tag("")
                    Text("\(otherName) sana tabi olur").tag(other)
                    Text("Sen tabi olursun").tag(player)
                }
                .pickerStyle(.segmented)
                Text("Tabi devlet her gün gelirinin %\(Int(PeaceTreaty.tributeShare * 100))'ini metbuuya vergi olarak öder, ona savaş açamaz ve haritada metbuunun renk tonunda görünür.")
                    .font(.custom(AtlasFonts.italic, size: 12.5)).foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            clause("IV", "Ordunun Terhisi") {
                Picker("Terhis", selection: Binding(get: { disarmamentTag(treaty) }, set: { value in
                    military.updateTreaty { draft in
                        switch value {
                        case "o25": draft.disarmament = .init(side: other, share: 0.25)
                        case "o50": draft.disarmament = .init(side: other, share: 0.5)
                        case "p25": draft.disarmament = .init(side: player, share: 0.25)
                        default: draft.disarmament = nil
                        }
                    }
                })) {
                    Text("Yok").tag("")
                    Text("\(otherName) %25").tag("o25")
                    Text("\(otherName) %50").tag("o50")
                    Text("Sen %25").tag("p25")
                }
                .pickerStyle(.segmented)
                Text("Terhis edilen alaylar (en zayıflardan başlayarak) imzada dağıtılır.")
                    .font(.custom(AtlasFonts.italic, size: 12.5)).foregroundStyle(muted)
            }

            clause("V", "Ticaret Ayrıcalığı") {
                Picker("Ticaret", selection: Binding(get: { treaty.tradeConcession ?? "" }, set: { value in
                    military.updateTreaty { $0.tradeConcession = value.isEmpty ? nil : value }
                })) {
                    Text("Yok").tag("")
                    Text("\(otherName) verir").tag(other)
                    Text("Sen verirsin").tag(player)
                }
                .pickerStyle(.segmented)
                Text("Veren taraf \(PeaceTreaty.tradeDays) gün boyunca günlük gelirinin %\(Int(PeaceTreaty.tradeShare * 100))'ini gümrük ayrıcalığı olarak öder.")
                    .font(.custom(AtlasFonts.italic, size: 12.5)).foregroundStyle(muted)
            }

            clause("VI", "Dostluk ve Ateşkes") {
                Toggle("Dostluk antlaşması (ilişkiler +30)", isOn: Binding(get: { treaty.friendship }, set: { value in
                    military.updateTreaty { $0.friendship = value }
                }))
                .toggleStyle(.checkbox)
                Picker("Ateşkes", selection: Binding(get: { treaty.truceDays }, set: { value in
                    military.updateTreaty { $0.truceDays = value }
                })) {
                    ForEach(PeaceTreaty.truceChoices, id: \.self) { Text("\($0) gün").tag($0) }
                }
                .pickerStyle(.segmented)
                Text("Ateşkes boyunca iki taraf birbirine savaş açamaz. Uzun ateşkes yenik tarafın işine gelir.")
                    .font(.custom(AtlasFonts.italic, size: 12.5)).foregroundStyle(muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Sağ: elçi

    private func envoy(session: NegotiationSession, table: NegotiationTable, verdict: NegotiationVerdict,
                       engine: MilitaryEngine) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                flag(table.other, era: engine.theater.era, size: 34)
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(engine.ownerName(table.other)) Elçisi").font(.custom(AtlasFonts.display, size: 17))
                    Text(session.closed ? "Masadan kalktı" : session.signed != nil ? "Antlaşma imzalandı"
                         : "Sabır: \(NegotiationSession.patience - session.rejections) teklif")
                        .font(.custom(AtlasFonts.italic, size: 12.5)).foregroundStyle(muted)
                }
            }
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(session.log) { line in bubble(line, table: table, engine: engine).id(line.id) }
                    }
                }
                .onChange(of: session.log.count) { _, _ in
                    if let last = session.log.last { withAnimation { scroll.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            Divider()
            if session.signed != nil || session.closed {
                Button("Masadan ayrıl") { military.closeNegotiation() }
                    .buttonStyle(ParchmentButtonStyle(prominent: true))
                    .frame(maxWidth: .infinity)
            } else {
                Button {
                    military.proposeTreaty()
                } label: {
                    Label("Teklifi Sun", systemImage: "signature").frame(maxWidth: .infinity)
                }
                .buttonStyle(ParchmentButtonStyle(prominent: true))
                Button("Karşı teklif iste") { military.requestCounterOffer() }
                    .buttonStyle(ParchmentButtonStyle())
                    .frame(maxWidth: .infinity)
                Button("Masadan kalk (savaş sürer)") { military.closeNegotiation() }
                    .buttonStyle(ParchmentButtonStyle())
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(14)
    }

    private func bubble(_ line: NegotiationSession.Line, table: NegotiationTable, engine: MilitaryEngine) -> some View {
        let envoy = line.speaker == .envoy
        return VStack(alignment: .leading, spacing: 2) {
            Text(envoy ? "\(engine.ownerName(table.other)) elçisi" : "Sen")
                .font(.custom(AtlasFonts.interface, size: 11.5)).foregroundStyle(muted)
            Text(line.text)
                .font(.custom(envoy ? AtlasFonts.italic : AtlasFonts.interfaceMedium, size: 13.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 5).fill(envoy ? Color(nsColor: AtlasTheme.paperShade).opacity(0.45)
                                                                 : Color.white.opacity(0.35)))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(brass.opacity(0.35), lineWidth: 0.7))
    }

    // MARK: Yardımcılar

    private func landBinding(_ land: NegotiationLand) -> Binding<String> {
        Binding(get: { military.negotiation?.draft.land[land.id] ?? land.holder },
                set: { value in military.updateTreaty { $0.land[land.id] = value } })
    }

    private func transferBinding(_ land: NegotiationLand, to owner: String) -> Binding<Bool> {
        Binding(get: { military.negotiation?.draft.land[land.id] == owner },
                set: { value in military.updateTreaty { $0.land[land.id] = value ? owner : nil } })
    }

    private func disarmamentTag(_ treaty: PeaceTreaty) -> String {
        guard let cut = treaty.disarmament else { return "" }
        let side = cut.side == military.negotiation?.other ? "o" : "p"
        return side + (cut.share >= 0.5 ? "50" : "25")
    }

    private func landRow<Control: View>(_ land: NegotiationLand, engine: MilitaryEngine,
                                        @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(land.name).font(.custom(AtlasFonts.interface, size: 14.5))
                    if land.isSeat { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(brass) }
                }
                Text("\(land.region) · \(land.occupied ? "\(engine.ownerName(land.rightful)) toprağı, \(engine.ownerName(land.holder)) işgalinde" : engine.ownerName(land.holder)) · Değer \(land.value)")
                    .font(.custom(AtlasFonts.italic, size: 12)).foregroundStyle(muted)
            }
            Spacer(minLength: 6)
            control()
        }
        .padding(.vertical, 3)
    }

    private func clause<Content: View>(_ number: String, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(number).font(.custom(AtlasFonts.display, size: 15)).foregroundStyle(brass)
                Text(title).font(.custom(AtlasFonts.display, size: 18))
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.18)))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(brass.opacity(0.4), lineWidth: 0.8))
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.custom(AtlasFonts.display, size: 17))
    }

    private func row(_ title: String, value: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Text(value > 0 ? "+\(value)" : "\(value)")
                .font(.custom(AtlasFonts.display, size: 15))
                .foregroundStyle(value >= 0 ? good : bad)
        }
        .font(.custom(AtlasFonts.interfaceMedium, size: 13))
    }

    /// −100…+100 arası çubuk: ortada çizgi, sağ yeşil (lehine), sol kırmızı (aleyhine).
    private func gauge(value: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let fraction = CGFloat(max(-100, min(100, value))) / 200
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [bad.opacity(0.55), Color(nsColor: AtlasTheme.paperShade), good.opacity(0.55)],
                                                  startPoint: .leading, endPoint: .trailing))
                    Rectangle().fill(ink.opacity(0.4)).frame(width: 1).offset(x: width / 2)
                    Circle()
                        .fill(value >= 0 ? good : bad)
                        .overlay(Circle().strokeBorder(ivory, lineWidth: 1.5))
                        .frame(width: 14, height: 14)
                        .offset(x: width / 2 + fraction * width - 7)
                }
            }
            .frame(height: 14)
            Text(label).font(.custom(AtlasFonts.interface, size: 13)).foregroundStyle(value >= 0 ? good : bad)
        }
    }

    private func flag(_ owner: String, era: MapScenario, size: CGFloat) -> some View {
        Group {
            if let image = MilitaryFlags.image(owner: owner, era: era) {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
            } else {
                Color(nsColor: AtlasTheme.navy)
            }
        }
        .frame(width: size * 1.6, height: size)
        .overlay(Rectangle().strokeBorder(brass.opacity(0.8), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
    }
}
