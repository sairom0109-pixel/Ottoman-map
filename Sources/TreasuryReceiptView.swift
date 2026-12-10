import SwiftUI

struct TreasuryReceiptView: View {
    let report: TreasuryDayReport?
    var commitments: [String] = []
    var investments: [ConstructionInvestment] = []
    var pending: [TreasuryDayReport.Movement] = []
    let clock: StrategyClock
    let close: () -> Void
    var openInvestment: (ConstructionInvestment) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Hazine defteri").font(FirmanStyle.hand(23)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Kapat", action: close).keyboardShortcut(.cancelAction)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !investments.isEmpty {
                        Text("Devam eden yatırımlar").fontWeight(.semibold)
                        ForEach(investments) { item in
                            Button { openInvestment(item) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(item.place) · \(item.building.name(in: clock.scenario))")
                                    Text(item.status).font(.caption)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    if !pending.isEmpty {
                        Text("Bugünkü işlemler").fontWeight(.semibold)
                        ForEach(Array(pending.enumerated()), id: \.offset) { _, movement in
                            row(movement.title, value: signed(movement.gold))
                        }
                    }
                    if !commitments.isEmpty {
                        Text("Yaklaşan bölgesel vadeler").fontWeight(.semibold)
                        ForEach(Array(commitments.enumerated()), id: \.offset) { _, commitment in
                            Text(commitment).font(.caption)
                        }
                    }
                    if let report {
                        Text(clock.date(on: report.day).formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "tr_TR"))))
                        Label("Harcanabilir altın · son kapanan gün", systemImage: "book.closed")
                            .foregroundStyle(Color(nsColor: Parchment.muted))
                        movements(report.presentation)
                    } else {
                        Text("İlk simülasyon günü kapandığında bilanço burada görünür.")
                    }
                }
                .padding(.trailing, 8)
            }
            .frame(height: 320)
        }
        .font(.system(size: 13))
        .foregroundStyle(FirmanStyle.ink)
        .buttonStyle(ParchmentButtonStyle())
        .padding(16)
        .frame(width: 338, alignment: .leading)
        .firmanPaper()
    }

    private func movements(_ displayed: TreasuryDayReport.Presentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            row("Açılış bakiyesi", value: amount(displayed.opening))
            ForEach(Array(displayed.movements.enumerated()), id: \.offset) { _, movement in
                row(movement.title, value: signed(movement.gold))
            }
            Divider()
            row("Kapanış bakiyesi", value: amount(displayed.closing)).fontWeight(.semibold)
            Text("\(amount(displayed.opening)) \(displayed.change < 0 ? "−" : "+") \(amount(abs(displayed.change))) = \(amount(displayed.closing)) altın")
                .monospacedDigit()
            Text("Tutarlar gösterimde yuvarlanır. Aradaki emirler bir sonraki kapanışa girer.")
                .font(.caption)
                .foregroundStyle(Color(nsColor: Parchment.muted))
        }
    }

    private func row(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private func amount(_ number: Double) -> String { CampaignOpening.amount(number) }
    private func signed(_ number: Double) -> String { (number < 0 ? "−" : "+") + amount(abs(number)) }
}
