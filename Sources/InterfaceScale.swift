import AppKit
import Combine
import SwiftUI

/// Arayüz ölçeği: paneller 1080p'de tasarım boyutunda; 1440p ve 4K'da orantılı büyür,
/// dar/alçak pencerede küçülür. Oyuncu Ayarlar'dan ek bir çarpan seçebilir.
enum InterfaceScale {
    static let preferenceKey = "OttomanMap.interfaceScale"
    static let choices: [(title: String, value: Double)] = [
        ("Küçük", 0.85), ("Normal", 1.0), ("Büyük", 1.15), ("Çok büyük", 1.3)
    ]

    static var preference: CGFloat {
        let value = UserDefaults.standard.double(forKey: preferenceKey)
        return value > 0 ? CGFloat(min(1.5, max(0.7, value))) : 1
    }

    /// Pencere içerik boyutundan (nokta) otomatik ölçek.
    /// 1920×1080 → 1; 2560×1440 → 1,33; 3840×2160 → 2; 1100×680 → 0,94; 800×500 → 0,73.
    static func automatic(for size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        if size.height >= 1080 && size.width >= 1700 {
            return min(2, size.height / 1080, size.width / 1700)
        }
        return max(0.72, min(1, size.height / 720, size.width / 1100))
    }

    static func value(for size: CGSize, preference: CGFloat = InterfaceScale.preference) -> CGFloat {
        let automatic = automatic(for: size)
        // Tercih çarpanı paneli pencereden taşıracak kadar büyütemez (tasarım en az ~860×560 nokta ister).
        let fitting = max(automatic, min(size.height / 560, size.width / 860))
        let value = min(automatic * preference, fitting)
        return (min(2.4, max(0.68, value)) * 100).rounded() / 100
    }
}

final class InterfaceMetrics: ObservableObject {
    @Published var scale: CGFloat = 1
}

private struct InterfaceScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    var interfaceScale: CGFloat {
        get { self[InterfaceScaleKey.self] }
        set { self[InterfaceScaleKey.self] = newValue }
    }
}

/// Alt görünümü tasarım boyutunda yerleştirir, ölçeklenmiş boyutu bildirir.
/// Üst görünüme gelen öneri ölçeğe bölünür: dar pencerede içerik kendi sıkışık düzenine geçer.
struct InterfaceScaleLayout: Layout {
    var scale: CGFloat

    private func inner(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width.map { $0 / scale }, height: proposal.height.map { $0 / scale })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let size = child.sizeThatFits(inner(proposal))
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width / scale, height: bounds.height / scale))
    }
}

extension View {
    /// Görünümü verilen ölçekte çizer; yerleşim boyutu da ölçeklenir.
    func interfaceScaled(_ scale: CGFloat) -> some View {
        InterfaceScaleLayout(scale: scale) {
            self.scaleEffect(scale, anchor: .topLeading)
        }
        .environment(\.interfaceScale, scale)
    }

    /// Açılır pencere içeriği için: bulunduğu panelin ölçeğini ortamdan alır.
    func inheritsInterfaceScale() -> some View {
        modifier(InheritedInterfaceScale())
    }
}

private struct InheritedInterfaceScale: ViewModifier {
    @Environment(\.interfaceScale) private var scale

    func body(content: Content) -> some View {
        if abs(scale - 1) < 0.01 {
            content
        } else {
            content.interfaceScaled(scale)
        }
    }
}

/// HUD barındırıcısı: paylaşılan ölçeği izler.
struct InterfaceScaled<Content: View>: View {
    @ObservedObject var metrics: InterfaceMetrics
    let content: Content

    var body: some View {
        content.interfaceScaled(metrics.scale)
    }
}

extension View {
    /// Açılır pencere: içerik, açıldığı panelin arayüz ölçeğiyle çizilir.
    func scaledPopover<Popup: View>(isPresented: Binding<Bool>, arrowEdge: Edge = .top,
                                    @ViewBuilder content: @escaping () -> Popup) -> some View {
        popover(isPresented: isPresented, arrowEdge: arrowEdge) {
            content().inheritsInterfaceScale()
        }
    }
}

/// Gizlenebilen HUD parçası için anahtar: kapalıyken içerik hiç kurulmaz, izlediği nesneleri de izlemez.
final class HUDGate: ObservableObject {
    @Published private(set) var open: Bool
    init(_ open: Bool) { self.open = open }
    func update(_ value: Bool) {
        if open != value { open = value }
    }
}

struct Gated<Content: View>: View {
    @ObservedObject var gate: HUDGate
    let content: Content

    var body: some View {
        if gate.open { content }
    }
}

/// İçeriği yalnız anahtar değişince yeniden kurulur (`.equatable()` ile kullanılır). Anahtar, içeriğin
/// gösterdiği her değeri kapsamalıdır; yoksa ekranda eski bilgi kalır.
struct Memo<Content: View>: View, Equatable {
    let key: String
    @ViewBuilder let content: () -> Content

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.key == rhs.key }

    var body: some View { content() }
}
