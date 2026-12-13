import AppKit
import SwiftUI

enum MenuPreferences {
    static let soundKey = "OttomanMap.menuSound"
    static let labelsKey = "OttomanMap.mapLabels"

    static var labelsVisible: Bool {
        UserDefaults.standard.object(forKey: labelsKey) as? Bool ?? true
    }

    static func playClick() {
        guard UserDefaults.standard.bool(forKey: soundKey) else { return }
        NSSound(named: NSSound.Name("Tink"))?.play()
    }
}

struct MainMenu: View {
    let newGame: () -> Void
    let startCrisis: (String, Bool) -> Void
    let resumableCampaigns: Set<String>
    let resumeGame: () -> Void
    let loadGame: () -> Void
    var canResume = false
    @State private var showingPreferences = false
    @State private var showingCampaigns = false
    @State private var campaignSelection: (id: String, resume: Bool)?

    // Kapak: oyunun kendi harita çiziminden üretilmiş resim (generate: zzCover testi); hakları temiz.
    private let image = Bundle.module.url(forResource: "menu_cover", withExtension: "jpg")
        .flatMap { NSImage(contentsOf: $0) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false
    private let parchment = Color(nsColor: MapArtwork.ivory)
    private let brass = Color(nsColor: MapArtwork.brass)

    var body: some View {
        GeometryReader { proxy in
            // 1080p tasarım boyutu; 1440p/4K'da menü orantılı büyür, küçük pencerede sıkışık düzene geçer.
            let scale = InterfaceScale.value(for: proxy.size)
            let design = CGSize(width: proxy.size.width / scale, height: proxy.size.height / scale)
            // Tam düzen ~680 tasarım noktası yükseklik ister; altında sıkışık düzen (alt yazı gizli).
            let compact = design.height < 680
            let side = min(76, max(24, design.width * 0.067))
            ZStack(alignment: .leading) {
                backdrop(size: proxy.size)
                VStack(alignment: .leading, spacing: compact ? 12 : 26) {
                    title(compact: compact)
                    VStack(spacing: compact ? 4 : 8) {
                        if canResume {
                            action("Oyuna Devam", icon: "play", compact: compact, primary: true, run: resumeGame)
                        }
                        action("Yeni Oyun · 1877", icon: "flag", compact: compact, primary: !canResume, run: newGame)
                        action("1877 Krizi", icon: "scroll", compact: compact) { showingCampaigns = true }
                        action("Kayıt Dosyası Aç…", icon: "folder", compact: compact, run: loadGame)
                        action("Ayarlar", icon: "slider.horizontal.3", compact: compact) { showingPreferences = true }
                        action("Oyundan Çık", icon: "power", compact: compact) { NSApplication.shared.terminate(nil) }
                    }
                    .frame(width: min(compact ? 252 : 310, design.width - side * 2))
                }
                .padding(.leading, side)
                .interfaceScaled(scale)
                footer(compact: compact)
                    .opacity(compact ? 0 : 1)
                    .frame(maxWidth: design.width - side * 2, alignment: .leading)
                    .interfaceScaled(scale)
                    .padding(.leading, side * scale)
                    .padding(.bottom, (compact ? 8 : 18) * scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .background(.black)
        .sheet(isPresented: $showingPreferences) { MenuSettings() }
        .sheet(isPresented: $showingCampaigns, onDismiss: launchSelectedCampaign) {
            VStack(alignment: .leading, spacing: 16) {
                Text("1877 Krizi").font(.custom(AtlasFonts.display, size: 26))
                    .foregroundStyle(Color(nsColor: AtlasTheme.navy))
                campaignRole(CampaignDefinition.featuredID, title: "Osmanlı İmparatorluğu",
                             goal: "Hazineyi toparla ve Anadolu ile Rumeli’yi koru.")
                Divider()
                campaignRole(CampaignDefinition.serbiaID, title: "Sırbistan Prensliği",
                             goal: "Belgrad’ı savun veya ateşkesten kalıcı hareket alanı çıkar.")
                Button("Kapat") { showingCampaigns = false }.keyboardShortcut(.cancelAction)
            }
            .padding(20)
            .frame(width: 400)
            .foregroundStyle(Color(nsColor: Parchment.ink))
            .buttonStyle(ParchmentButtonStyle())
            .parchmentPanel()
        }
    }

    private func campaignRole(_ id: String, title: String, goal: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.custom(AtlasTheme.titleFont, size: 15))
            Text(goal).font(.custom(AtlasFonts.text, size: 14))
            HStack {
                Button("Yeni oyun") { openCampaign(id, resume: false) }
                if resumableCampaigns.contains(id) {
                    Button("Devam et") { openCampaign(id, resume: true) }
                }
            }
        }
    }

    private func openCampaign(_ id: String, resume: Bool) {
        campaignSelection = (id, resume)
        showingCampaigns = false
    }

    private func launchSelectedCampaign() {
        guard let selection = campaignSelection else { return }
        campaignSelection = nil
        startCrisis(selection.id, selection.resume)
    }
    private func backdrop(size: CGSize) -> some View {
        ZStack {
            Color(nsColor: AtlasTheme.navyDeep)
            if let image, image.size.width > 0, image.size.height > 0 {
                let scale = max(size.width / image.size.width, size.height / image.size.height)
                let rendered = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: rendered.width, height: rendered.height)
                    // Çok yavaş yakınlaşma: kapak canlı dursun ama dikkat dağıtmasın.
                    .scaleEffect(drift ? 1.07 : 1.0, anchor: UnitPoint(x: 0.62, y: 0.5))
                    .position(x: size.width * 0.5, y: size.height * 0.5)
                    .accessibilityHidden(true)
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.easeInOut(duration: 48).repeatForever(autoreverses: true)) { drift = true }
                    }
            }
            let navy = Color(nsColor: AtlasTheme.navyDeep)
            LinearGradient(stops: [.init(color: navy.opacity(0.96), location: 0),
                                   .init(color: navy.opacity(0.82), location: 0.28),
                                   .init(color: navy.opacity(0.25), location: 0.62),
                                   .init(color: navy.opacity(0.0), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.clear, navy.opacity(0.7)], startPoint: .center, endPoint: .bottom)
            RadialGradient(colors: [.clear, .black.opacity(0.42)], center: .init(x: 0.63, y: 0.45),
                           startRadius: min(size.width, size.height) * 0.25,
                           endRadius: max(size.width, size.height) * 0.72)
            // İnce pirinç çerçeve: ekranın kenarında bir harita paspartusu.
            Rectangle().strokeBorder(brass.opacity(0.35), lineWidth: 1).padding(min(20, max(8, size.height / 90)))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func title(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 12) {
            Text("BÜYÜK STRATEJİ  ·  1877")
                .font(.custom(AtlasFonts.interface, size: compact ? 10 : 12))
                .tracking(compact ? 2.4 : 3.6)
                .foregroundStyle(brass)
            Text("OTTOMAN\nEMPIRE")
                .font(.custom(AtlasFonts.display, size: compact ? 40 : 76))
                .lineSpacing(compact ? -6 : -14)
                .tracking(compact ? 1 : 2.4)
                .foregroundStyle(parchment)
                .shadow(color: .black.opacity(0.55), radius: 8, y: 3)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 7) {
                Rectangle().frame(width: compact ? 52 : 92, height: 1)
                Rectangle().frame(width: 6, height: 6).rotationEffect(.degrees(45))
                Rectangle().frame(width: compact ? 16 : 30, height: 1)
            }
            .foregroundStyle(brass)
            .accessibilityHidden(true)
            if !compact {
                Text("Doksanüç Harbi'nin eşiğinde: hazine boş, Balkanlar kaynıyor,\nRus orduları Prut'un ötesinde bekliyor.")
                    .font(.custom(AtlasFonts.italic, size: 16))
                    .foregroundStyle(parchment.opacity(0.78))
                    .lineSpacing(2)
                    .fixedSize()
            }
        }
    }

    private func footer(compact: Bool) -> some View {
        Text("Harita: Natural Earth · OpenHistoricalMap · Mapzen/AWS Terrain Tiles   ·   Yazı: EB Garamond, Cormorant (OFL)")
            .font(.custom(AtlasFonts.interfaceMedium, size: compact ? 9 : 10.5))
            .foregroundStyle(parchment.opacity(0.42))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private func action(_ title: String, icon: String, compact: Bool, primary: Bool = false,
                        run: @escaping () -> Void) -> some View {
        Button {
            MenuPreferences.playClick()
            run()
        } label: {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: compact ? 11 : 14, weight: .medium))
                    .foregroundStyle(brass)
                    .frame(width: 17)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.custom(AtlasFonts.display, size: compact ? 14 : 19))
                    .foregroundStyle(parchment)
                Spacer(minLength: 0)
                if primary {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(brass)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, compact ? 11 : 16)
            .frame(height: compact ? 30 : 46)
        }
        .buttonStyle(MenuActionStyle(brass: brass, primary: primary))
    }
}

private struct MenuActionStyle: ButtonStyle {
    let brass: Color
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        MenuAction(configuration: configuration, brass: brass, primary: primary)
    }
}

private struct MenuAction: View {
    let configuration: ButtonStyle.Configuration
    let brass: Color
    let primary: Bool
    @State private var hovered = false

    var body: some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: AtlasTheme.navyDeep).opacity(0.88))
                    .overlay {
                        brass.opacity(configuration.isPressed ? 0.24 : hovered ? 0.17 : primary ? 0.10 : 0)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(brass.opacity(hovered || primary ? 0.86 : 0.27), lineWidth: 0.8)
            }
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

private struct MenuSettings: View {
    @AppStorage(MenuPreferences.soundKey) private var sound = false
    @AppStorage(GameSounds.preferenceKey) private var effectSounds = true
    @AppStorage(MenuPreferences.labelsKey) private var labels = true
    @AppStorage(InterfaceScale.preferenceKey) private var interfaceScale = 1.0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Ayarlar")
                .font(.custom(MapArtwork.atlasDisplayFont, size: 24))
                .foregroundStyle(Color(nsColor: MapArtwork.ivory))
                .accessibilityAddTraits(.isHeader)
            Toggle("Menü sesleri", isOn: $sound)
            Toggle("Savaş, fetih ve barış sesleri", isOn: $effectSounds)
            Toggle("Haritadaki şehir ve bölge etiketleri", isOn: $labels)
            VStack(alignment: .leading, spacing: 6) {
                Text("Arayüz ölçeği")
                Picker("Arayüz ölçeği", selection: $interfaceScale) {
                    ForEach(InterfaceScale.choices, id: \.value) { choice in
                        Text(choice.title).tag(choice.value)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text("Paneller ekran çözünürlüğüne göre kendiliğinden boyutlanır; bu seçim üstüne çarpan ekler.")
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: MapArtwork.muted))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Tam ekran aç / kapat") {
                (NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.sheetParent == nil })?.toggleFullScreen(nil)
            }
            Button("Tamam") {
                MenuPreferences.playClick()
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(23)
        .frame(width: 360, alignment: .leading)
        .strategyPanel()
        .padding(8)
    }
}
