import SwiftUI

struct TreasurySection: View {
    let military: MilitaryController
    let engine: MilitaryEngine
    private let muted = Color(nsColor: Parchment.muted)

    var body: some View {
        if let finance = engine.state.finance {
            DisclosureGroup("Hazine defteri") {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Kriz rezervi · \(amount(finance.reserve)) altın")
                    Text("Mali hedefe esas net hazine · \(amount(engine.fiscalGold(for: finance.owner))) altın")
                        .foregroundStyle(muted)
                    HStack {
                        Button("20 ayır") { military.moveCrisisReserve(by: 20) }
                            .disabled((engine.state.treasuries[finance.owner]?.gold ?? 0) < 20)
                        Button("Rezervi çöz") { military.moveCrisisReserve(by: -finance.reserve) }
                            .disabled(finance.reserve == 0)
                    }
                    if let next = engine.treasuryProjection().accounts[finance.owner] {
                        Text("\(military.day + 1). gün başı tahmini").fontWeight(.semibold)
                        Text("Yerel üretim \(amount(next.localProduction)) · Merkeze \(amount(next.centerShare))")
                        Text("Gümrük \(amount(next.customs)) · Ortağa \(amount(next.partnerSharePaid)) · Ortaktan \(amount(next.partnerShareReceived))")
                        Text("Bakım \(amount(next.upkeep)) · İşletme neti \(amount(next.operatingBalance))")
                        if next.principal != 0 || next.interest != 0 {
                            Text("Anapara \(amount(next.principal)) · Faiz \(amount(next.interest)) · Rezervden \(amount(next.reserveUsed))")
                        }
                        if next.indemnity != 0 { Text("Tazminat \(amount(next.indemnity))") }
                        Text("Harcanabilir bakiye farkı \(amount(next.cashChange))").fontWeight(.semibold)
                    }
                    ForEach(finance.contracts.keys.sorted(), id: \.self) { id in
                        if let contract = finance.contracts[id], let terms = contract.terms {
                            let route = contract.route
                            Text(route.title).fontWeight(.semibold)
                            Text("\(contract.firstDay)–\(contract.lastDay). gün · Tarife \(amount(terms.tariff)) · Ortak payı %\(terms.partnerPercent)")
                            Text("\(contract.collectedDays) tahsilat · Brüt \(amount(contract.grossCollected)) · Ortağa \(amount(contract.partnerPaid)) altın")
                            if military.day >= contract.lastDay {
                                Text("Tahsilat süresi tamamlandı.").foregroundStyle(muted)
                            } else if let issue = engine.customsInterruption(route, terms: terms) {
                                Text(issue).foregroundStyle(muted)
                            }
                        }
                    }
                    ForEach(finance.debts.keys.sorted(), id: \.self) { id in
                        if let debt = finance.debts[id], debt.outstanding > 0 {
                            Text(debt.title).fontWeight(.semibold)
                            Text("Kalan anapara \(amount(debt.principal)) · Faiz \(amount(debt.interest)) · Vade \(debt.nextDueDay). gün")
                            if debt.nextDueDay != debt.originalDueDay {
                                Text("İlk vade \(debt.originalDueDay). gün · Kalan tutar ek faizsiz ertelendi.").foregroundStyle(muted)
                            }
                        }
                    }
                    ForEach(finance.settlements.keys.sorted(by: { ($0.first, $0.second) < ($1.first, $1.second) }), id: \.self) { pair in
                        if let settlement = finance.settlements[pair] {
                            Text("\(engine.ownerName(settlement.terms.payer)) → \(engine.ownerName(settlement.terms.recipient))").fontWeight(.semibold)
                            Text("Aktarılan \(amount(settlement.paid)) · Tahsil edilemeyen \(amount(settlement.uncollected)) altın")
                            if settlement.remaining > 0 {
                                Text("Kalan \(settlement.remaining) taksit · Sıradaki \(settlement.nextDueDay). gün")
                            }
                        }
                    }
                    if !finance.postings.isEmpty {
                        Text("Son hazine hareketleri").fontWeight(.semibold)
                        ForEach(Array(finance.postings.suffix(5).reversed().enumerated()), id: \.offset) { _, posting in
                            Text("\(posting.day). gün · \(posting.title) · \(amount(posting.cashChange)) altın")
                            if !posting.detail.isEmpty { Text(posting.detail).foregroundStyle(muted) }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func amount(_ value: Double) -> String { CampaignOpening.amount(value) }
}
