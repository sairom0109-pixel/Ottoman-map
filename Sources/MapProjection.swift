import CoreGraphics
import Foundation

enum MapProjection {
    static let bounds = CGRect(x: -720, y: -360, width: 1440, height: 720)

    static let scaleBarWidth: CGFloat = 116
    static let detailThreshold: CGFloat = 200

    static func detailOpacity(for distance: CGFloat) -> CGFloat {
        let progress = min(1, max(0, (detailThreshold - distance) / 65))
        return progress * progress * (3 - 2 * progress)
    }

    /// Dağ, orman ve nehir ayrıntısı: ölçek çubuğu 100 km (veya daha az) gösterdiğinde açılır.
    /// Çubuk 160 km altında "100 km" yazar; 125 km'de tam görünür.
    static let reliefThreshold: CGFloat = 160

    /// Çizgi kalınlığı için ölçek, ~%12'lik adımlarla. Kalınlık her karede değişirse SpriteKit bütün sınır
    /// çizgilerini her karede yeniden hesaplar (yakınlaştırırken takılma); adım farkı gözle seçilmez.
    static func strokeScale(_ scale: CGFloat) -> CGFloat {
        guard scale > 0, scale.isFinite else { return scale }
        return pow(2, (log2(scale) * 6).rounded() / 6)
    }

    static func reliefOpacity(for distance: CGFloat) -> CGFloat {
        min(1, max(0, (reliefThreshold - distance) / 35))
    }

    static func cityBoundaryOpacity(for distance: CGFloat) -> CGFloat {
        easedDetail(distance, from: detailThreshold, to: 110)
    }

    static func cityLabelOpacity(for distance: CGFloat) -> CGFloat {
        easedDetail(distance, from: 160, to: 100)
    }

    private static func easedDetail(_ distance: CGFloat, from far: CGFloat, to near: CGFloat) -> CGFloat {
        let t = min(1, max(0, (far - distance) / (far - near)))
        return t * t * t * (10 + t * (-15 + 6 * t))
    }

    static func point(longitude: Double, latitude: Double) -> CGPoint {
        CGPoint(x: longitude * 4, y: latitude * 4)
    }

    static func kilometersPerUnit(at point: CGPoint) -> CGFloat {
        let latitude = point.y / 4
        return 111.32 * max(0.001, cos(latitude * .pi / 180)) / 4
    }
}
