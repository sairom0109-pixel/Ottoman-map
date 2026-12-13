import AppKit
import SwiftUI

/// Yeni oyun akışı: ① Ülke seç → ② Senaryo → ③ Başla.
/// Harita açıkken sağda duran "ülke dosyası" kartı; adım 2'de aynı kart senaryo seçimine döner.
struct NewGameSetup: View {
    @ObservedObject var military: MilitaryController
    let openCountryList: () -> Void
    let startSandbox: () -> Void
    let startCampaign: (String) -> Void

    @State private var choice: Choice = .sandbox

    enum Choice: Hashable {
        case sandbox
        case campaign(String)
    }

    private struct Campaign: Identifiable {
        let id: String
        let title: String
        let goal: String
        let length: String
    }

    var body: some View {
        // Alçak pencerede kart kaydırılabilir olur; taşmaz.
        ViewThatFits(in: .vertical) {
            step
            ScrollView { step }
        }
        .frame(width: 318)
        .foregroundStyle(Color(nsColor: AtlasTheme.ink))
        .parchmentPanel()
        .onChange(of: military.candidateOwner) { _ in
            military.setupStep = 1
            choice = .sandbox
        }
    }

    @ViewBuilder private var step: some View {
        if military.setupStep == 1 || military.candidateOwner == nil {
            countryStep
        } else {
            scenarioStep
        }
    }

    // MARK: Adım 1 · Ülke

    private var countryStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            caption("ÜLKE DOSYASI")
            if let owner = military.candidateOwner, let engine = military.engine {
                let facts = Facts(engine: engine, owner: owner)
                HStack(alignment: .center, spacing: 12) {
                    flag(owner, era: engine.theater.era)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(military.candidateName ?? owner)
                            .font(.custom(AtlasFonts.display, size: 22))
                            .foregroundStyle(Color(nsColor: AtlasTheme.navy))
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                        if let capital = facts.capital {
                            Text("Başkent · \(capital)").font(.custom(AtlasFonts.italic, size: 13))
                                .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
                        }
                    }
                }
                ornamentRule
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 9) {
                    GridRow {
                        stat("Vilayet", "\(facts.provinces)", icon: "map")
                        stat("Ordu", "\(facts.armies)", icon: "flag")
                    }
                    GridRow {
                        stat("Asker", facts.soldiers.formatted(.number.locale(Locale(identifier: "tr_TR"))), icon: "person.3")
                        stat("Hazine", "\(facts.gold.formatted(.number.locale(Locale(identifier: "tr_TR")))) altın",
                             icon: "banknote")
                    }
                }
                difficulty(facts.difficulty)
                Button {
                    military.setupStep = 2
                } label: {
                    HStack {
                        Text("Senaryo seç")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(ParchmentButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "hand.point.up.left")
                        .font(.system(size: 22, weight: .light))
                        .foregroundStyle(Color(nsColor: AtlasTheme.brass))
                    Text("Yöneteceğin devleti seç")
                        .font(.custom(AtlasFonts.display, size: 21))
                        .foregroundStyle(Color(nsColor: AtlasTheme.navy))
                    Text("Haritada bir ülkeye tıkla ya da listeden ara. Büyük güçler rahat, küçük prenslikler zorlu bir başlangıç sunar.")
                        .font(.custom(AtlasFonts.text, size: 13.5))
                        .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Ülke listesini aç", action: openCountryList)
                        .buttonStyle(ParchmentButtonStyle())
                }
            }
        }
        .padding(18)
    }

    // MARK: Adım 2 · Senaryo

    private var scenarioStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                caption("SENARYO")
                Spacer()
                Button {
                    military.setupStep = 1
                } label: {
                    Label("Ülke", systemImage: "chevron.left")
                }
                .buttonStyle(ParchmentButtonStyle())
                .controlSize(.small)
            }
            if let owner = military.candidateOwner, let engine = military.engine {
                HStack(spacing: 8) {
                    flag(owner, era: engine.theater.era, small: true)
                    Text(military.candidateName ?? owner)
                        .font(.custom(AtlasFonts.display, size: 17))
                        .foregroundStyle(Color(nsColor: AtlasTheme.navy))
                        .lineLimit(1)
                }
                card(.sandbox, title: "Serbest Oyun",
                     detail: engine.theater.era == .historical ? "1 Ocak 1877'den başla. Süre sınırı yok; hedeflerini sen koy."
                                                              : "Günümüz haritasında serbest oyun.",
                     tag: "Sınırsız", icon: "globe.europe.africa")
                ForEach(campaigns(for: owner, era: engine.theater.era)) { item in
                    card(.campaign(item.id), title: item.title, detail: item.goal, tag: item.length, icon: "scroll")
                }
                Button {
                    switch choice {
                    case .sandbox: startSandbox()
                    case .campaign(let id): startCampaign(id)
                    }
                } label: {
                    HStack {
                        Image(systemName: "play.fill")
                        Text("Oyuna Başla")
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(ParchmentButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
    }

    private func card(_ value: Choice, title: String, detail: String, tag: String, icon: String) -> some View {
        let selected = choice == value
        return Button {
            choice = value
        } label: {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .light))
                    .foregroundStyle(Color(nsColor: selected ? AtlasTheme.brassLight : AtlasTheme.brass))
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(title).font(.custom(AtlasFonts.display, size: 17))
                        Spacer()
                        Text(tag.uppercased()).font(.custom(AtlasFonts.interface, size: 9.5)).tracking(1.2)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .overlay { Capsule().strokeBorder(Color(nsColor: AtlasTheme.brass), lineWidth: 0.7) }
                    }
                    Text(detail).font(.custom(AtlasFonts.text, size: 13))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(0.85)
                }
            }
            .foregroundStyle(Color(nsColor: selected ? AtlasTheme.ivory : AtlasTheme.ink))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 5)
                    .fill(selected ? AnyShapeStyle(LinearGradient(colors: [Color(nsColor: AtlasTheme.navy),
                                                                           Color(nsColor: AtlasTheme.navyDeep)],
                                                                  startPoint: .top, endPoint: .bottom))
                                   : AnyShapeStyle(Color(nsColor: AtlasTheme.paper).opacity(0.55)))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Color(nsColor: AtlasTheme.brass).opacity(selected ? 1 : 0.55), lineWidth: selected ? 1.3 : 0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func campaigns(for owner: String, era: MapScenario) -> [Campaign] {
        let known: [(String, String, String)] = [
            (CampaignDefinition.featuredID, "1877 Krizi", "Hazineyi toparla, Anadolu ile Rumeli'yi koru."),
            (CampaignDefinition.serbiaID, "1877 Krizi · Sırbistan", "Belgrad'ı savun ya da ateşkesten kalıcı kazanç çıkar.")
        ]
        return known.compactMap { id, title, goal in
            guard let definition = try? CampaignDefinition.load(id: id),
                  definition.start.player == owner, definition.start.scenario == era else { return nil }
            let days = definition.deadlineDay
            return Campaign(id: id, title: title, goal: goal, length: "\(days) gün")
        }
    }

    // MARK: Parçalar

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.custom(AtlasFonts.interface, size: 11))
            .tracking(2.2)
            .foregroundStyle(Color(nsColor: AtlasTheme.brass))
    }

    private var ornamentRule: some View {
        HStack(spacing: 6) {
            Rectangle().frame(height: 0.8)
            Rectangle().frame(width: 5, height: 5).rotationEffect(.degrees(45))
            Rectangle().frame(height: 0.8)
        }
        .foregroundStyle(Color(nsColor: AtlasTheme.brass).opacity(0.8))
        .accessibilityHidden(true)
    }

    private func flag(_ owner: String, era: MapScenario, small: Bool = false) -> some View {
        let size = small ? CGSize(width: 34, height: 21) : CGSize(width: 72, height: 45)
        return Group {
            if let image = MilitaryFlags.image(owner: owner, era: era) {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
            } else {
                Color(nsColor: AtlasTheme.navy)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay { Rectangle().strokeBorder(Color(nsColor: AtlasTheme.navy), lineWidth: small ? 1 : 1.6) }
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
    }

    private func stat(_ label: String, _ value: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(Color(nsColor: AtlasTheme.brass)).frame(width: 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(label.uppercased()).font(.custom(AtlasFonts.interface, size: 9)).tracking(1)
                    .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
                Text(value).font(.custom(AtlasFonts.interface, size: 15)).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func difficulty(_ level: Int) -> some View {
        let names = ["Rahat", "Dengeli", "Zorlu", "Çok zorlu"]
        return HStack(spacing: 8) {
            Text("ZORLUK").font(.custom(AtlasFonts.interface, size: 9)).tracking(1)
                .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
            HStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { index in
                    Image(systemName: index <= level ? "shield.fill" : "shield")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: index <= level ? AtlasTheme.navy : AtlasTheme.brass))
                }
            }
            Text(names[max(0, min(3, level))]).font(.custom(AtlasFonts.interface, size: 13))
        }
    }

    private struct Facts {
        let capital: String?
        let provinces: Int
        let armies: Int
        let soldiers: Int
        let gold: Int
        let difficulty: Int

        init(engine: MilitaryEngine, owner: String) {
            let owned = engine.state.owners.filter { $0.value == owner }.map(\.key)
            provinces = owned.count
            capital = owned.compactMap { engine.theater.territories[$0] }.first { $0.isCapital }
                .map { engine.territoryName(in: $0.id) ?? $0.name }
            let forces = engine.state.armies.values.filter { $0.owner == owner }
            armies = forces.count
            soldiers = forces.reduce(0) { $0 + $1.strength }
            gold = Int(engine.state.treasuries[owner]?.gold ?? 0)
            difficulty = provinces >= 6 ? 0 : provinces >= 3 ? 1 : soldiers >= 3_000 ? 2 : 3
        }
    }
}
