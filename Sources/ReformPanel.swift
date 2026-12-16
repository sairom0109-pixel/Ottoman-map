import SwiftUI

/// Yönetim ve teknoloji: üç dallı ıslahat ağacı, ferman kâğıdı üstünde.
/// Yalnız açıkken var olur; böylece her motor değişikliği kapalı paneli yeniden çizmez.
struct ReformPanel: View {
    @ObservedObject var military: MilitaryController
    let close: () -> Void
    @State private var result = ""

    private static let adoptedInk = Color(red: 0.24, green: 0.42, blue: 0.22)
    private static let goodInk = Color(red: 0.22, green: 0.40, blue: 0.20)
    private static let badInk = Color(red: 0.55, green: 0.18, blue: 0.14)

    var body: some View {
        let _ = military.revision
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Islahat").atlasHeading(22)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
                    .help("Kapat")
                    .accessibilityLabel("Kapat")
            }
            if let engine = military.engine, let owner = military.player, !engine.reformCatalog.isEmpty {
                overview(engine, owner)
                // Küçük ekranda (1440×900) panel ekrana sığsın: dallar kendi içinde kayar.
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(Reform.Branch.allCases, id: \.self) { branch in
                            column(branch, engine: engine, owner: owner)
                        }
                    }
                    .padding(.trailing, 2)
                }
                .frame(maxHeight: 520)
                if !result.isEmpty {
                    Text(result)
                        .font(.custom(AtlasFonts.italic, size: 13))
                        .foregroundStyle(Color(nsColor: AtlasTheme.ink))
                }
            } else {
                Text(military.player == nil ? "Önce ülkeni seç." : "Islahatlar 1877 senaryosunda açılır.")
                    .font(.custom(AtlasFonts.text, size: 14))
                    .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
            }
        }
        .padding(16)
        .frame(width: 700, alignment: .leading)
        .parchmentPanel()
    }

    private func overview(_ engine: MilitaryEngine, _ owner: String) -> some View {
        let adopted = engine.adoptedReforms(owner)
        let total = engine.reformCatalog.count
        let effects = Reform.Effect.allCases.compactMap { effect -> (Reform.Effect, Int)? in
            let percent = Int((engine.reformModifier(effect, for: owner) * 100).rounded())
            return percent == 0 ? nil : (effect, percent)
        }
        return VStack(alignment: .leading, spacing: 6) {
            Text("Hazinedeki altını kalıcı kazanca çevir. Aynı anda bir ıslahat yürür; bedel günlük gelirinle ölçeklenir.")
                .font(.custom(AtlasFonts.text, size: 13))
                .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Label("\(adopted.count)/\(total) yürürlükte", systemImage: "checkmark.seal")
                if let project = engine.reformProject(owner), let reform = engine.reform(project.id) {
                    HStack(spacing: 6) {
                        Text("Sürüyor: \(reform.name)")
                        ReformProgress(fraction: Double(reform.days - project.remainingDays) / Double(reform.days))
                            .frame(width: 90)
                        Text("\(project.remainingDays) gün")
                    }
                } else {
                    Text("Yürüyen ıslahat yok").foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
                }
            }
            .font(.custom(AtlasFonts.interface, size: 13))
            .foregroundStyle(Color(nsColor: AtlasTheme.ink))
            if !effects.isEmpty {
                HStack(spacing: 10) {
                    ForEach(effects, id: \.0) { effect, percent in
                        Text(effect.format(percent))
                            .foregroundStyle(effect.isGood(percent) ? Self.goodInk : Self.badInk)
                    }
                }
                .font(.custom(AtlasFonts.interface, size: 12))
            }
        }
    }

    private func column(_ branch: Reform.Branch, engine: MilitaryEngine, owner: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(branch.title, systemImage: branch.icon)
                .font(.custom(AtlasTheme.titleFont, size: 17))
                .foregroundStyle(Color(nsColor: AtlasTheme.navy))
            ForEach(engine.reformCatalog.filter { $0.branch == branch }) { reform in
                card(reform, engine: engine, owner: owner)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func card(_ reform: Reform, engine: MilitaryEngine, owner: String) -> some View {
        let status = engine.reformStatus(reform, for: owner)
        let locked: Bool = if case .locked = status { true } else { false }
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if status == .adopted {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Self.adoptedInk)
                } else if locked {
                    Image(systemName: "lock").foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
                }
                Text(reform.name)
                    .font(.custom(AtlasFonts.interface, size: 13))
                    .foregroundStyle(Color(nsColor: AtlasTheme.ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(reform.effectLine)
                .font(.custom(AtlasFonts.interface, size: 12))
                .foregroundStyle(Self.goodInk)
            Text(reform.summary)
                .font(.custom(AtlasFonts.italic, size: 11.5))
                .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
                .fixedSize(horizontal: false, vertical: true)
            footer(reform, status: status, engine: engine, owner: owner)
                .padding(.top, 2)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 5)
                .fill(Color(nsColor: status == .adopted ? AtlasTheme.paperShade : AtlasTheme.paper).opacity(locked ? 0.35 : 0.75))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(Color(nsColor: AtlasTheme.brass).opacity(status == .adopted || !locked ? 0.8 : 0.35), lineWidth: 1)
        }
        .opacity(locked ? 0.75 : 1)
    }

    @ViewBuilder
    private func footer(_ reform: Reform, status: ReformStatus, engine: MilitaryEngine, owner: String) -> some View {
        switch status {
        case .adopted:
            Text("Yürürlükte").font(.custom(AtlasFonts.interface, size: 12)).foregroundStyle(Self.adoptedInk)
        case .inProgress(let remaining):
            HStack(spacing: 6) {
                ReformProgress(fraction: Double(reform.days - remaining) / Double(reform.days))
                Text("\(remaining) gün").font(.custom(AtlasFonts.interface, size: 12))
                    .foregroundStyle(Color(nsColor: AtlasTheme.ink))
            }
        case .locked(let missing):
            Text("Önce: " + missing.compactMap { engine.reform($0)?.name }.joined(separator: ", "))
                .font(.custom(AtlasFonts.text, size: 11.5))
                .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
                .fixedSize(horizontal: false, vertical: true)
        case .available:
            let cost = engine.reformCost(reform, for: owner)
            let issue = engine.reformIssue(reform.id, as: owner, campaign: military.campaign)
            Button {
                result = military.startReform(reform.id, quotedCost: cost)
            } label: {
                Text("Başlat · \(CampaignOpening.amount(Double(cost))) altın · \(reform.days) gün")
                    .font(.custom(AtlasFonts.interface, size: 12))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ParchmentButtonStyle(prominent: issue == nil))
            .disabled(issue != nil)
            .help(issue ?? "\(reform.name) ıslahatını başlat")
            if issue != nil, engine.reformProject(owner) != nil {
                // Sebep her kartta uzun uzun tekrarlanmasın; yukarıdaki "Sürüyor" satırı ayrıntıyı verir.
                Text("Süren ıslahat bitince başlatılabilir.")
                    .font(.custom(AtlasFonts.italic, size: 11))
                    .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
            } else if let issue {
                Text(issue)
                    .font(.custom(AtlasFonts.text, size: 11))
                    .foregroundStyle(Self.badInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Kâğıt üstünde okunur ilerleme çubuğu: mürekkep oluk, pirinç dolgu.
/// (macOS'un ProgressView'ı renk ayarını yok sayıyor ve kâğıtta neredeyse görünmüyor.)
struct ReformProgress: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(nsColor: AtlasTheme.ink).opacity(0.16))
                Capsule().fill(Color(nsColor: AtlasTheme.brass))
                    .frame(width: max(4, proxy.size.width * min(1, max(0, fraction))))
                Capsule().strokeBorder(Color(nsColor: AtlasTheme.inkMuted).opacity(0.45), lineWidth: 0.75)
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("İlerleme yüzde \(Int((fraction * 100).rounded()))")
    }
}
