import AppKit
import SpriteKit
import SwiftUI

/// Oyunun tek tasarım dili: ferman kâğıdı, pirinç çerçeve ve koyu lacivert.
/// Bütün paneller (askerî, hazine, kampanya, haberler, bilgi kartı, ana menü) ve üst çubuk
/// rengini, çerçevesini ve düğmelerini buradan alır.
enum AtlasTheme {
    // Koyu lacivert: çubuklar, ana düğmeler, kâğıt panellerin dış kenarı.
    static let navy = NSColor(srgbRed: 0.078, green: 0.118, blue: 0.200, alpha: 1)
    static let navyDeep = NSColor(srgbRed: 0.047, green: 0.075, blue: 0.133, alpha: 1)
    // Pirinç: çerçeve çizgisi, köşe süsleri, vurgular.
    static let brass = NSColor(srgbRed: 0.78, green: 0.60, blue: 0.31, alpha: 1)
    static let brassLight = NSColor(srgbRed: 0.93, green: 0.78, blue: 0.48, alpha: 1)
    // Ferman kâğıdı ve mürekkep.
    static let paper = NSColor(srgbRed: 0.97, green: 0.92, blue: 0.81, alpha: 1)
    static let paperShade = NSColor(srgbRed: 0.88, green: 0.79, blue: 0.62, alpha: 1)
    static let ink = NSColor(srgbRed: 0.17, green: 0.12, blue: 0.08, alpha: 1)
    static let inkMuted = NSColor(srgbRed: 0.38, green: 0.29, blue: 0.20, alpha: 1)
    static let ivory = NSColor(srgbRed: 0.97, green: 0.94, blue: 0.87, alpha: 1)

    static let cornerRadius: CGFloat = 6
    static var titleFont: String { AtlasFonts.display }

    static let paperImage: NSImage? = Bundle.module.url(forResource: "firman_paper", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    /// Köşe süsü: her köşede pirinç L ve ucunda küçük bir elmas.
    static func cornerOrnaments(in bounds: CGRect, inset: CGFloat = 6, arm: CGFloat = 11) -> CGPath {
        let rect = bounds.insetBy(dx: inset, dy: inset)
        let path = CGMutablePath()
        for (x, dx) in [(rect.minX, CGFloat(1)), (rect.maxX, -1)] {
            for (y, dy) in [(rect.minY, CGFloat(1)), (rect.maxY, -1)] {
                path.addLines(between: [CGPoint(x: x, y: y + arm * dy), CGPoint(x: x, y: y), CGPoint(x: x + arm * dx, y: y)])
                let c = CGPoint(x: x + 3.2 * dx, y: y + 3.2 * dy)
                path.addLines(between: [CGPoint(x: c.x - 1.6, y: c.y), CGPoint(x: c.x, y: c.y + 1.6),
                                        CGPoint(x: c.x + 1.6, y: c.y), CGPoint(x: c.x, y: c.y - 1.6)])
                path.closeSubpath()
            }
        }
        return path
    }
}

private struct OrnamentShape: Shape {
    func path(in rect: CGRect) -> Path { Path(AtlasTheme.cornerOrnaments(in: rect)) }
}

/// Kâğıt panel: ferman kâğıdı zemin, koyu lacivert dış kenar, içte ince pirinç çizgi ve köşe süsleri.
struct AtlasPaperFrame: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: AtlasTheme.cornerRadius)
        return content
            .background {
                GeometryReader { geometry in
                    if let paper = AtlasTheme.paperImage {
                        Image(nsImage: paper).resizable().scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                    } else {
                        LinearGradient(colors: [Color(nsColor: AtlasTheme.paper), Color(nsColor: AtlasTheme.paperShade)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
            }
            .clipShape(shape)
            .overlay {
                ZStack {
                    shape.strokeBorder(Color(nsColor: AtlasTheme.navy), lineWidth: 2.6)
                    RoundedRectangle(cornerRadius: AtlasTheme.cornerRadius - 2)
                        .strokeBorder(Color(nsColor: AtlasTheme.brass), lineWidth: 0.9)
                        .padding(3.4)
                    OrnamentShape().stroke(Color(nsColor: AtlasTheme.brass), lineWidth: 1)
                }
                .allowsHitTesting(false)
            }
            // Gölge yalnız panelin şeklinden düşer; tüm içeriğe uygulansaydı her güncellemede bütün yazılar
            // ayrıca çizilip gölgelenirdi (oyunda takılmaya yol açıyordu).
            .background { shape.fill(Color(nsColor: AtlasTheme.paper)).shadow(color: .black.opacity(0.32), radius: 6, y: 3) }
    }
}

/// Koyu panel (üst çubuk, yakınlaştırma, gezgin): lacivert zemin, pirinç çerçeve ve köşe süsleri.
struct AtlasNavyFrame: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: AtlasTheme.cornerRadius)
        return content
            .background {
                shape.fill(LinearGradient(colors: [Color(nsColor: AtlasTheme.navy), Color(nsColor: AtlasTheme.navyDeep)],
                                          startPoint: .top, endPoint: .bottom).opacity(0.97))
            }
            .overlay {
                ZStack {
                    shape.strokeBorder(Color(nsColor: AtlasTheme.brass).opacity(0.85), lineWidth: 1)
                    RoundedRectangle(cornerRadius: AtlasTheme.cornerRadius - 2)
                        .strokeBorder(Color(nsColor: AtlasTheme.brass).opacity(0.28), lineWidth: 0.6)
                        .padding(3)
                }
                .allowsHitTesting(false)
            }
            .background { shape.fill(Color(nsColor: AtlasTheme.navyDeep).opacity(0.97)).shadow(color: .black.opacity(0.35), radius: 5, y: 2) }
    }
}

extension View {
    /// Kâğıt panel (askerî panel, ana menü).
    func parchmentPanel() -> some View { modifier(AtlasPaperFrame()) }
    /// Ferman (kampanya, haberler, hazine defteri): aynı kâğıt panel.
    func firmanPaper() -> some View { modifier(AtlasPaperFrame()) }
    /// Koyu çubuk ve denetimler.
    func strategyPanel() -> some View { modifier(AtlasNavyFrame()) }

    /// Panel başlığı: Cormorant Garamond, lacivert.
    func atlasHeading(_ size: CGFloat = 15) -> some View {
        self.font(.custom(AtlasTheme.titleFont, size: size))
            .foregroundStyle(Color(nsColor: AtlasTheme.navy))
    }
}

/// Kâğıt paneller üstündeki düğmeler. Ana düğme lacivert zemin, pirinç kenar, fildişi yazı;
/// ikincil düğme kâğıt zemin, pirinç kenar, mürekkep yazı.
struct ParchmentButtonStyle: ButtonStyle {
    let prominent: Bool
    init(prominent: Bool = false) { self.prominent = prominent }

    func makeBody(configuration: Configuration) -> some View {
        AtlasButton(configuration: configuration, prominent: prominent)
    }
}

private struct AtlasButton: View {
    let configuration: ButtonStyle.Configuration
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(Color(nsColor: prominent ? AtlasTheme.ivory : AtlasTheme.ink))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(minHeight: 26)
            .background {
                if prominent {
                    shape.fill(LinearGradient(colors: [Color(nsColor: AtlasTheme.navy), Color(nsColor: AtlasTheme.navyDeep)],
                                              startPoint: .top, endPoint: .bottom))
                } else {
                    shape.fill(Color(nsColor: AtlasTheme.paper).opacity(hovered ? 1 : 0.82))
                }
            }
            .overlay {
                shape.strokeBorder(Color(nsColor: prominent ? AtlasTheme.brassLight : AtlasTheme.brass)
                    .opacity(hovered ? 1 : 0.8), lineWidth: hovered ? 1.2 : 0.9)
                    .allowsHitTesting(false)
            }
            .brightness(configuration.isPressed ? -0.08 : 0)
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.5)
            .onHover { hovered = $0 && enabled }
    }
}
