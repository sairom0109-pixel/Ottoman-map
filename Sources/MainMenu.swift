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

    private let image = Bundle.module.url(forResource: "menu_bg", withExtension: "jpg")
        .flatMap { NSImage(contentsOf: $0) }
    private let parchment = Color(nsColor: MapArtwork.ivory)
    private let brass = Color(nsColor: MapArtwork.brass)

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 460
            let side = min(76, max(24, proxy.size.width * 0.067))
            ZStack(alignment: .leading) {
                backdrop(size: proxy.size)
                VStack(alignment: .leading, spacing: compact ? 12 : 28) {
                    title(compact: compact)
                    VStack(spacing: compact ? 4 : 7) {
                        if canResume {
                            action("Oyuna Devam", icon: "play", compact: compact, primary: true, run: resumeGame)
                        }
                        action("Yeni Oyun · 1877", icon: "flag", compact: compact, primary: !canResume, run: newGame)
                        action("1877 Krizi", icon: "scroll", compact: compact) { showingCampaigns = true }
                        action("Kayıt Dosyası Aç…", icon: "folder", compact: compact, run: loadGame)
                        action("Ayarlar", icon: "slider.horizontal.3", compact: compact) { showingPreferences = true }
                        action("Oyundan Çık", icon: "power", compact: compact) { NSApplication.shared.terminate(nil) }
                    }
                    .frame(width: min(compact ? 252 : 300, proxy.size.width - side * 2))
                }
                .padding(.leading, side)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .background(.black)
        .sheet(isPresented: $showingPreferences) { MenuSettings() }
        .sheet(isPresented: $showingCampaigns, onDismiss: launchSelectedCampaign) {
            VStack(alignment: .leading, spacing: 16) {
                Text("1877 Krizi").font(.system(size: 24, weight: .semibold, design: .serif))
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
            Text(title).font(.headline)
            Text(goal).font(.subheadline)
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
            Color(red: 0.10, green: 0.08, blue: 0.05)
            if let image, image.size.width > 0, image.size.height > 0 {
                let scale = max(size.width / image.size.width, size.height / image.size.height)
                let rendered = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: rendered.width, height: rendered.height)
                    .position(x: size.width * 0.5, y: size.height * 0.5 + (rendered.height - size.height) * 0.29)
                    .accessibilityHidden(true)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.93), location: 0),
                                   .init(color: .black.opacity(0.77), location: 0.30),
                                   .init(color: .black.opacity(0.16), location: 0.68),
                                   .init(color: .black.opacity(0.04), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
            RadialGradient(colors: [.clear, .black.opacity(0.36)], center: .init(x: 0.63, y: 0.45),
                           startRadius: min(size.width, size.height) * 0.22,
                           endRadius: max(size.width, size.height) * 0.69)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func title(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 10) {
            Text("OTTOMAN\nEMPIRE")
                .font(.custom(MapArtwork.atlasDisplayFont, size: compact ? 35 : 62))
                .lineSpacing(compact ? -3 : -7)
                .tracking(compact ? 0.8 : 1.5)
                .foregroundStyle(parchment)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 7) {
                Rectangle().frame(width: compact ? 52 : 80, height: 1)
                Rectangle().frame(width: 5, height: 5).rotationEffect(.degrees(45))
                Rectangle().frame(width: compact ? 16 : 26, height: 1)
            }
            .foregroundStyle(brass)
            .accessibilityHidden(true)
        }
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
                    .font(.custom(MapArtwork.atlasDisplayFont, size: compact ? 12 : 15))
                    .foregroundStyle(parchment)
                Spacer(minLength: 0)
                if primary {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(brass)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, compact ? 11 : 16)
            .frame(height: compact ? 30 : 45)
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
                    .fill(Color(red: 0.095, green: 0.075, blue: 0.050).opacity(0.88))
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
    @AppStorage(MenuPreferences.labelsKey) private var labels = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Ayarlar")
                .font(.custom(MapArtwork.atlasDisplayFont, size: 24))
                .foregroundStyle(Color(nsColor: MapArtwork.ivory))
                .accessibilityAddTraits(.isHeader)
            Toggle("Menü sesleri", isOn: $sound)
            Toggle("Haritadaki şehir ve bölge etiketleri", isOn: $labels)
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
