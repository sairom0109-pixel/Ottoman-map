import SwiftUI

struct CampaignPanel: View {
    @ObservedObject var military: MilitaryController
    @ObservedObject var clock: StrategyClock
    let focus: (Int) -> Void
    let close: () -> Void
    let continueAfterCampaign: () -> Void
    let restartCampaign: () -> Void

    var body: some View {
        if let campaign = military.campaign, let engine = military.engine {
            content(campaign, engine: engine)
                .frame(width: 396)
                .firmanPaper()
                .padding(4)
        }
    }

    private func content(_ campaign: CampaignRun, engine: MilitaryEngine) -> some View {
        let definition = campaign.definition
        let currentGold = engine.state.treasuries[definition.start.player]?.gold ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(definition.title)
                    .font(FirmanStyle.hand(25))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button("Kapat", action: close).buttonStyle(ParchmentButtonStyle()).keyboardShortcut(.cancelAction)
            }
            Text("Harcanabilir · \(amount(currentGold)) altın").monospacedDigit().foregroundStyle(muted)
            if definition.finale != nil {
                Text("\(formattedDate(on: military.day)) · \(max(0, definition.deadlineDay - military.day)) gün kaldı")
                    .foregroundStyle(muted)
            } else {
                Text("Hedef · \(amount(definition.goal.minimumGold)) altın rezervi · \(max(0, definition.deadlineDay - military.day)) gün kaldı")
                    .foregroundStyle(muted)
            }
            Divider()
            if campaign.needsOpening(on: military.day), let opening = definition.opening {
                if let historicalPrelude = definition.historicalPrelude {
                    Text("Tarihsel başlangıç").fontWeight(.semibold)
                    Text(historicalPrelude).foregroundStyle(muted)
                    sourceLinks(definition.historicalSources ?? [])
                    Text("Alternatif kampanya").fontWeight(.semibold)
                    Text(definition.goal.title).foregroundStyle(muted)
                    if let rules = definition.finale {
                        if let garrison = rules.garrison {
                            Text("Savunma yolu · \(garrison.locationName) garnizonunda \(garrison.minimumRegiments) alay ve \(amount(definition.goal.minimumGold)) altın.")
                        } else {
                            Text("Mali yol · \(amount(definition.goal.minimumGold)) altın ve \(rules.minimumBuildingLevels) tamamlanan bina seviyesi.")
                        }
                        Text("Diplomatik yol · \(amount(rules.diplomacy.minimumGold)) altın ve iki komşuyla yürürlüğe giren mutabakat.")
                    }
                }
                Text(opening.body)
                ForEach(CampaignOpening.Path.allCases) { path in
                    option(path, title: opening.title(for: path), quote: opening.quote(for: path, using: engine,
                                                      usesDispatches: campaign.progress.diplomaticDispatches != nil))
                }
            } else if let outcome = campaign.progress.outcome {
                finale(campaign, outcome: outcome, engine: engine)
            } else if let owner = campaign.unreadDispatchOwner {
                dispatchCard(from: owner, campaign: campaign, engine: engine)
            } else if let event = campaign.pendingEvent(on: military.day) {
                Text(event.title).font(FirmanStyle.hand(20))
                if let note = event.historicalNote {
                    Text("Gerçek tarih · \(note)").foregroundStyle(muted)
                    sourceLinks((definition.historicalSources ?? []).filter { event.sourceIDs?.contains($0.id) == true })
                }
                Text("Kararınızın sonucu").fontWeight(.semibold)
                Text(event.body)
                let offeredRoute = event.choices.compactMap { $0.offerID.flatMap(engine.offerQuote)?.route }.first
                let provinceKey = offeredRoute?.province ?? event.conditions?.ownership?.first?.province
                    ?? event.choices.compactMap(\.recruitment).first?.province
                if event.isConditional || provinceKey != nil {
                    HStack {
                        if event.isConditional {
                            Text("Son yanıt · \(shortDate(on: campaign.lastDay(of: event)))").foregroundStyle(muted)
                        }
                        Spacer()
                        if let province = provinceKey.flatMap({ engine.theater.territory(withKey: $0) }) {
                            showOnMap(province)
                        }
                    }
                }
                if let offeredRoute {
                    Text("Ortak · \(engine.ownerName(offeredRoute.partner))").foregroundStyle(muted)
                    Text("Savaş, kuşatma, muharebe ve mülkiyet kaybı tahsilatı keser.")
                        .font(.caption).foregroundStyle(muted)
                }
                ForEach(event.choices) { choice in
                    choiceCard(choice, event: event, campaign: campaign, engine: engine)
                }
                if event.isConditional || event.choices.allSatisfy({ campaign.choiceIssue($0, in: event, using: engine) != nil }) {
                    HStack {
                        if event.isConditional && military.day < campaign.lastDay(of: event) {
                            Button("Yarına bırak") { military.dismissCampaignEvent(event.id, deferToTomorrow: true) }
                                .buttonStyle(ParchmentButtonStyle())
                        }
                        Button("Yanıt vermeden geç") { military.dismissCampaignEvent(event.id) }
                            .buttonStyle(ParchmentButtonStyle())
                    }
                }
            } else {
                if let rules = definition.finale, let status = campaign.status(using: engine) {
                    goals(rules, status: status, minimumGold: definition.goal.minimumGold, engine: engine)
                    if rules.garrison == nil && military.day < 3 && status.completedBuildingLevels < rules.minimumBuildingLevels {
                        Text("İnşaat için kendi bölgene tıkla ve Binalar’ı aç.").foregroundStyle(muted)
                    }
                    if let next = definition.events.filter({ !$0.isConditional && $0.firstDay > military.day })
                        .min(by: { $0.firstDay < $1.firstDay }) {
                        Text("Sıradaki ferman · \(formattedDate(on: next.firstDay)) · \(next.title)").foregroundStyle(muted)
                    }
                    if let loan = engine.state.finance?.debts.values.filter({ $0.outstanding > 0 })
                        .min(by: { $0.nextDueDay < $1.nextDueDay }) {
                        Text("Vadesi gelen ödeme · \(formattedDate(on: loan.nextDueDay)) · \(amount(loan.outstanding)) altın")
                            .foregroundStyle(muted)
                    }
                    Divider()
                }
                if let choice = campaign.latestChoice {
                    Text("Kararınızın sonucu").fontWeight(.semibold)
                    Text(choice.result)
                }
                if let decision = campaign.openingDecision, let opening = definition.opening {
                    receipt(decision, opening: opening, engine: engine)
                    dispatchSummaries(campaign, engine: engine)
                } else if campaign.latestChoice == nil {
                    Text("Kampanyayı ilerletmek için üst çubuktan zamanı başlat.")
                }
            }
        }
        .font(FirmanStyle.text(13))
        .foregroundStyle(Color(nsColor: Parchment.ink))
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var muted: Color { Color(nsColor: Parchment.muted) }

    private func showOnMap(_ province: MilitaryTerritory) -> some View {
        Button("Haritada göster") {
            focus(province.id)
            close()
        }
        .buttonStyle(ParchmentButtonStyle())
        .accessibilityHint(province.name)
    }

    private func choiceCard(_ choice: CampaignDefinition.Event.Choice, event: CampaignDefinition.Event,
                            campaign: CampaignRun, engine: MilitaryEngine) -> some View {
        let issue = campaign.choiceIssue(choice, in: event, using: engine)
        return VStack(alignment: .leading, spacing: 3) {
            Button {
                military.chooseCampaignOption(choice.id, for: event.id)
            } label: {
                Text(choice.title + goldLabel(for: choice, using: engine))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(ParchmentButtonStyle())
            .disabled(issue != nil)
            if let quote = choice.offerID.flatMap(engine.offerQuote) {
                Text("Merkeze tahmini \(amount(quote.dailyCenter)) altın/gün · Ortak payı %\(quote.terms.partnerPercent)")
                Text("İlk tahsilat \(shortDate(on: quote.firstDay)) · Son gün \(shortDate(on: quote.lastDay))")
                if let payback = quote.paybackDay {
                    Text("Hat açık kalırsa geri ödeme \(shortDate(on: payback))")
                } else {
                    Text("Giriş bedeli bu koşullarda vade içinde karşılanmıyor.")
                }
                Text(quote.interruption.map { "Risk · \($0)" } ?? "Risk · İlişki eşiği \(quote.terms.minimumRelation)")
                    .foregroundStyle(muted)
            } else if let payment = choice.laterPayment {
                Text("Geri ödeme · \(formattedDate(on: payment.day)) · \(amount(abs(payment.goldChange))) altın")
                    .foregroundStyle(muted)
            }
            if let last = choice.latestDay {
                Text("Son gün · \(formattedDate(on: last))").foregroundStyle(muted)
            }
            if let issue { Text(issue).foregroundStyle(muted) }
        }
    }

    @ViewBuilder
    private func sourceLinks(_ sources: [CampaignDefinition.HistoricalSource]) -> some View {
        ForEach(sources) { source in
            Link(source.title, destination: source.url).font(.caption)
        }
    }

    private func formattedDate(on day: Int) -> String {
        clock.date(on: day).formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "tr_TR")))
    }

    private func shortDate(on day: Int) -> String {
        clock.date(on: day).formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "tr_TR")))
    }

    @ViewBuilder
    private func goals(_ rules: CampaignFinale, status: CampaignEndStatus, minimumGold: Double, engine: MilitaryEngine) -> some View {
        if status.lostProvinces.isEmpty {
            let names = rules.protectedProvinces.compactMap { engine.theater.territory(withKey: $0)?.name }
            Text("Korunan toprak · \(names.joined(separator: ", "))")
        } else {
            Text("Toprak kaybı · \(status.lostProvinces.joined(separator: ", "))")
                .foregroundStyle(Color(nsColor: Parchment.accent))
        }
        if let garrison = rules.garrison {
            Text("Savunma yolu · \(amount(status.treasury))/\(amount(minimumGold)) altın · \(status.stationedRegiments ?? 0)/\(garrison.minimumRegiments) konuşlu alay")
        } else {
            Text("Mali yol · \(amount(status.treasury))/\(amount(minimumGold)) altın · \(status.completedBuildingLevels)/\(rules.minimumBuildingLevels) tamamlanan bina seviyesi")
        }
        Text("Diplomatik yol · En az \(amount(rules.diplomacy.minimumGold)) altın. \(engine.ownerName(rules.diplomacy.tradePartner)) mutabakatı \(status.standingTrade ? "var" : "eksik"), \(engine.ownerName(rules.diplomacy.borderPartner)) sınır teması \(status.standingBorder ? "olumlu" : "eksik").")
        Text(status.ratified ? "Mutabakat yürürlükte." : "Mutabakatın yürürlük kararı eksik.")
    }

    @ViewBuilder
    private func finale(_ campaign: CampaignRun, outcome: CampaignProgress.Outcome, engine: MilitaryEngine) -> some View {
        let definition = campaign.definition
        if let report = campaign.progress.finalReport, let rules = definition.finale {
            let status = report.status
            let title = status.fiscalSuccess && status.diplomaticSuccess ? "Başarı · \(rules.domesticTitle) ve diplomatik mutabakat"
                : status.fiscalSuccess ? "Başarı · \(rules.domesticTitle)"
                : status.diplomaticSuccess ? "Başarı · Diplomatik mutabakat" : "Başarısız · Kış krizi aşılamadı"
            Text(title).font(FirmanStyle.hand(20))
            Text("Başlangıç · \(formattedDate(on: 0)) · \(engine.ownerName(definition.start.player)) · \(amount(definition.start.gold)) altın")
                .foregroundStyle(muted)
            let finances = report.finances ?? CampaignFinalReport.Finances(using: engine)
            Text("Kapanış · \(formattedDate(on: report.day)) · \(amount(finances.treasury)) altın").fontWeight(.semibold)
            Text("Harcanabilir \(amount(finances.spendable)) · Mali hedefe esas \(amount(status.treasury)) altın")
            Text("Ödenmemiş · Borç \(amount(finances.debt)) · Tazminat \(amount(finances.indemnityDue)) altın")
            Text("Ticaret tahsilatı \(amount(finances.tradeIncome)) · Giriş bedeli sonrası net \(amount(finances.tradeNet)) altın")
            Text("Kesinti · \(finances.interruptionDays) gün")
            goals(rules, status: status, minimumGold: definition.goal.minimumGold, engine: engine)
            if outcome == .failure {
                ForEach(rules.reasons(for: status, minimumGold: definition.goal.minimumGold), id: \.self) { reason in
                    Text(reason).foregroundStyle(Color(nsColor: Parchment.accent))
                }
            }
            Divider()
            ForEach(Array(report.keyDecisions.enumerated()), id: \.offset) { _, decision in
                Text("\(formattedDate(on: decision.day)) · \(decision.title)").fontWeight(.semibold)
                Text(decision.consequence).foregroundStyle(muted)
            }
        } else {
            Text(outcome == .success ? "Hedef tamamlandı" : "Hedef karşılanamadı").font(FirmanStyle.hand(20))
            Text(outcome == .success ? definition.results.success : definition.results.failure)
            dispatchSummaries(campaign, engine: engine)
        }
        Divider()
        HStack {
            Button("Serbest oyuna devam et", action: continueAfterCampaign)
                .buttonStyle(ParchmentButtonStyle(prominent: true))
            Button("Kampanyayı yeniden başlat", action: restartCampaign)
                .buttonStyle(ParchmentButtonStyle())
        }
    }

    @ViewBuilder
    private func dispatchCard(from owner: String, campaign: CampaignRun, engine: MilitaryEngine) -> some View {
        if let neighbor = campaign.definition.diplomacy?.neighbors.first(where: { $0.owner == owner }),
           let reply = campaign.progress.diplomaticDispatches?[owner]?.reply {
            let name = engine.ownerName(owner)
            Text("\(name) · \(reply.result.title)").font(FirmanStyle.hand(20))
            Text("Öncelik · \(neighbor.priority.title)").foregroundStyle(muted)
            Text("Kararınızın sonucu").fontWeight(.semibold)
            Text(reply.reason.text)
            switch reply.result {
            case .accepted:
                if reply.gold > 0 {
                    Text("Heyetin teklifi kabul edildi. Hazineye +\(amount(reply.gold)) altın aktarıldı.")
                } else {
                    Text("\(name) sınır görüşmesine açık olduğunu bildirdi.")
                }
                acknowledge(owner)
            case .refused:
                Text("Görüşme sonuçsuz kaldı.")
                acknowledge(owner)
            case .counterOffer:
                if let gold = reply.offerGold {
                    Text("\(gold) altın karşılığında \(campaign.definition.deadlineDay). gün sonuna kadar savaş ilan etmemen isteniyor.")
                    let available = campaign.canAcceptCounterOffer(from: owner, using: engine)
                    HStack {
                        Button("Teklifi kabul et") { military.reviewDiplomaticDispatch(from: owner, choice: .accepted) }
                            .buttonStyle(ParchmentButtonStyle(prominent: true))
                            .disabled(!available)
                        Button("Reddet") { military.reviewDiplomaticDispatch(from: owner, choice: .declined) }
                            .buttonStyle(ParchmentButtonStyle())
                    }
                    if !available {
                        Text("Koşullar değişti. Görüşmeyi kapatmak için teklifi reddet.").foregroundStyle(muted)
                    }
                }
            }
        }
    }

    private func acknowledge(_ owner: String) -> some View {
        Button("Okudum") { military.reviewDiplomaticDispatch(from: owner) }
            .buttonStyle(ParchmentButtonStyle(prominent: true))
    }

    @ViewBuilder
    private func dispatchSummaries(_ campaign: CampaignRun, engine: MilitaryEngine) -> some View {
        if let dispatches = campaign.progress.diplomaticDispatches, let neighbors = campaign.definition.diplomacy?.neighbors {
            Divider()
            ForEach(neighbors, id: \.owner) { neighbor in
                if let dispatch = dispatches[neighbor.owner] {
                    let name = engine.ownerName(neighbor.owner)
                    if let reply = dispatch.reply {
                        Text("\(name) · \(reply.result.title)").fontWeight(.semibold)
                        Text(reply.reason.text).foregroundStyle(muted)
                        if let decision = reply.decision {
                            Text(decision == .accepted
                                 ? "Saldırmazlık kabul edildi · +\(amount(reply.gold)) altın"
                                 : "Karşı teklif reddedildi").foregroundStyle(muted)
                        } else if reply.gold > 0 {
                            Text("Hazineye aktarılan · +\(amount(reply.gold)) altın").foregroundStyle(muted)
                        }
                    } else {
                        Text("\(name) · \(clock.date(on: dispatch.dueDay).formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "tr_TR"))))")
                            .foregroundStyle(muted)
                    }
                }
            }
        }
    }

    private func option(_ path: CampaignOpening.Path, title: String, quote: CampaignOpening.Quote) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Button {
                military.chooseCampaignOpening(path)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title).font(.system(size: 12, weight: .bold))
                        Spacer(minLength: 8)
                        Text("\(amount(Double(quote.gold))) altın peşin").fontWeight(.semibold)
                    }
                    Text(quote.terms).fontWeight(.medium)
                    Text(quote.benefit)
                    Text(quote.uncertainty).foregroundStyle(muted)
                }
                .font(FirmanStyle.hand(13))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: Parchment.light).opacity(0.64), in: RoundedRectangle(cornerRadius: 5))
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(Color(nsColor: Parchment.edge).opacity(0.5), lineWidth: 0.7)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(quote.issue != nil)
            .accessibilityHint(quote.issue ?? "Bu yolla başla")
            if let issue = quote.issue {
                Text(issue).font(.caption).foregroundStyle(Color(nsColor: Parchment.accent))
            }
        }
    }

    @ViewBuilder
    private func receipt(_ decision: CampaignOpening.Decision, opening: CampaignOpening, engine: MilitaryEngine) -> some View {
        Text(opening.title(for: decision.path)).font(FirmanStyle.hand(19))
        Text("Ödenen tutar · \(amount(Double(decision.paidGold))) altın").foregroundStyle(muted)
        switch decision.path {
        case .investment:
            if let region = engine.theater.territory(withKey: opening.investment.province) {
                let building = opening.investment.building
                let name = building.name(in: engine.theater.era)
                if let project = engine.constructionProject(building, in: region.id) {
                    Text("\(region.name) · \(name) yapılıyor. \(project.remainingDays) inşaat günü kaldı.")
                } else {
                    let gain = engine.treasuryBuildingIncome(building, in: region.id)
                    Text("\(region.name) · \(name) tamamlandı. Hazineye günlük +\(amount(gain)) altın.")
                }
            }
        case .preparation:
            Text("\(opening.preparation.regiment.rawValue) alayı kuruldu.")
            if military.day == 0, let region = engine.theater.territory(withKey: opening.preparation.province) {
                showOnMap(region)
                Text("Ordunu seç, Hareket Emri’ne bas ve hedef bölgeye tıkla.").foregroundStyle(muted)
            }
        case .diplomacy:
            if let meeting = decision.meeting {
                let partner = engine.ownerName(opening.diplomacy.partner)
                switch meeting.reply {
                case .agreement(let gold):
                    Text("\(partner) ticaret teklifini kabul etti. Hazineye +\(amount(gold)) altın aktarıldı.")
                case .refused:
                    Text("\(partner) ile ticaret görüşmesi sonuçsuz kaldı. Hazineye katkı gelmedi.")
                case nil:
                    let date = clock.date(on: meeting.replyDay).formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "tr_TR")))
                    Text("\(partner) ile görüşme kaydedildi. Cevap \(date) bekleniyor.")
                }
            } else {
                Text("\(engine.ownerName(opening.diplomacy.partner)) ile görüşme kaydedildi.")
            }
        }
        if !clock.playing && !military.campaignBlocksTime {
            Button("Zamanı başlat") {
                clock.playing = true
                close()
            }
            .buttonStyle(ParchmentButtonStyle(prominent: true))
            if military.day == 0 && decision.path == .investment {
                Text("Oyun günleri ilerledikçe inşaat tamamlanır.").foregroundStyle(muted)
            } else if military.day == 0 && decision.path == .diplomacy {
                Text("Oyun günü cevap tarihine ulaşınca yanıt burada görünür.").foregroundStyle(muted)
            }
        }
    }

    private func amount(_ value: Double) -> String {
        CampaignOpening.amount(value)
    }

    private func goldLabel(for choice: CampaignDefinition.Event.Choice, using engine: MilitaryEngine) -> String {
        if let offerID = choice.offerID, let (_, terms) = engine.financeRules?.offer(offerID) {
            return " · \(amount(terms.openingGold)) altın peşin"
        }
        let recruitment = choice.recruitment.flatMap { order in
            engine.theater.territory(withKey: order.province).map { engine.recruitmentQuote(order.regiment, in: $0.id).gold }
        } ?? 0
        let change = choice.goldChange - Double(recruitment)
        guard change != 0 else { return "" }
        let sign = change > 0 ? "+" : "−"
        return " · \(sign)\(amount(abs(change))) altın"
    }
}
