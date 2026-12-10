import SwiftUI

struct MapZoomControls: View {
    let zoomOut: () -> Void
    let zoomIn: () -> Void
    let focusSelection: () -> Void
    let canFocus: Bool
    let showWorld: () -> Void

    var body: some View {
        HStack(spacing: 1) {
            Button(action: zoomOut) {
                Image(systemName: "minus")
                    .frame(width: 34, height: 32)
            }
            .accessibilityLabel("Uzaklaştır")
            .help("Uzaklaştır")

            divider

            Button(action: zoomIn) {
                Image(systemName: "plus")
                    .frame(width: 34, height: 32)
            }
            .accessibilityLabel("Yakınlaştır")
            .help("Yakınlaştır")

            divider

            Button(action: focusSelection) {
                Image(systemName: "scope").frame(width: 37, height: 32)
            }
            .accessibilityLabel("Seçili bölgeye odaklan")
            .help("Seçili bölgeye odaklan")
            .disabled(!canFocus)

            divider

            Button(action: showWorld) {
                Image(systemName: "globe.europe.africa").frame(width: 37, height: 32)
            }
            .accessibilityLabel("Dünya görünümü")
            .help("Dünya görünümüne dön")
        }
        .font(.system(size: 11, weight: .semibold))
        .buttonStyle(MapControlButtonStyle())
        .padding(3)
        .strategyPanel()
    }

    private var divider: some View {
        Rectangle()
            .fill(Color(nsColor: MapArtwork.muted).opacity(0.24))
            .frame(width: 1, height: 17)
            .accessibilityHidden(true)
    }
}

struct MapControlButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        MapControlButton(configuration: configuration)
    }
}

extension View {
    func strategyPanel() -> some View {
        self.background {
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [Color(nsColor: MapArtwork.panelFill),
                                              Color(nsColor: MapArtwork.ink).opacity(0.97)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color(nsColor: MapArtwork.panelEdge), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
    }
}

private struct MapControlButton: View {
    let configuration: ButtonStyle.Configuration
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(Color(nsColor: hovered ? MapArtwork.brass : MapArtwork.ivory))
            .background {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color(nsColor: MapArtwork.brass).opacity(configuration.isPressed ? 0.21 : hovered ? 0.10 : 0))
            }
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.38)
            .onHover { hovered = $0 }
    }
}
