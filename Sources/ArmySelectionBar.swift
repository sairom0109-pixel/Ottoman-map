import SwiftUI

/// Haritada ordu seçiliyken alt ortada duran komut şeridi: kaç ordu seçildiğini, ne yapılacağını
/// ve seçimi bırakma düğmesini gösterir. Böylece seçili ordu, yanlış tıklamalarla istemeden yürümez.
struct ArmySelectionBar: View {
    @ObservedObject var military: MilitaryController

    var body: some View {
        if let engine = military.engine, let player = military.player {
            let armies = military.selectedArmies.compactMap { engine.state.armies[$0] }.filter { $0.owner == player }
            if !armies.isEmpty {
                bar(armies, engine: engine)
            }
        }
    }

    private func bar(_ armies: [MilitaryArmy], engine: MilitaryEngine) -> some View {
        let soldiers = armies.reduce(0) { $0 + $1.strength }
        let regiments = armies.reduce(0) { $0 + $1.regiments.count }
        let title = armies.count == 1 ? armies[0].displayName : "\(armies.count) ordu seçili"
        let hint = military.moving
            ? (engine.theater.era == .historical ? "Hedef şehre tıkla veya sağ tıkla" : "Hedef bölgeye tıkla veya sağ tıkla")
            : "Göndermek için hedefe sağ tıkla"
        return HStack(spacing: 12) {
            if let image = MilitaryFlags.image(owner: armies[0].owner, era: engine.theater.era) {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
                    .frame(width: 30, height: 19)
                    .overlay(Rectangle().strokeBorder(Color(nsColor: AtlasTheme.brass).opacity(0.7), lineWidth: 0.7))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.custom(AtlasFonts.display, size: 15))
                    .foregroundStyle(Color(nsColor: AtlasTheme.ink))
                    .lineLimit(1)
                Text("\(soldiers.formatted(.number.locale(Locale(identifier: "tr_TR")))) asker · \(regiments) alay · \(hint)")
                    .font(.custom(AtlasFonts.italic, size: 12.5))
                    .foregroundStyle(Color(nsColor: AtlasTheme.inkMuted))
                    .lineLimit(1)
            }
            .layoutPriority(1)
            if !military.moving {
                Button("Hareket Emri") { military.armMovement() }
                    .help("Sonraki sol tık hedef seçer. Sağ tık her zaman doğrudan emir verir.")
            }
            Button {
                military.releaseArmies()
            } label: {
                Label("Bırak", systemImage: "xmark")
            }
            .help("Ordu seçimini bırak (Esc)")
        }
        .buttonStyle(ParchmentButtonStyle())
        .font(.custom(AtlasFonts.interface, size: 13))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .fixedSize()
        .parchmentPanel()
    }
}
