import CoreGraphics
import Foundation

/// Atalet (momentum) tabanlı kamera kaydırma.
///
/// - Sürükleme: kamera farenin tersine 1:1 kayar (bunu sahne yapar); her hareket buraya örnek olarak yazılır.
/// - Hız ölçümü: son `sampleWindow` saniyedeki örneklerden ortalama hız vektörü çıkarılır.
/// - Süzülme: tuş bırakılınca kamera o hızla kaymaya devam eder.
/// - Sürtünme: hız üstel olarak azalır, v(t) = v₀ · e^(−friction · t); `stopSpeed` altına inince sıfırlanır.
/// - Kesinti: yeni bir tıklama `stop()` ile süzülmeyi anında keser.
///
/// Birimler yakınlaştırmadan bağımsızdır: hız "kamera ölçeği 1'deki dünya birimi / saniye" cinsinden tutulur;
/// sahne her karede kendi ölçeğiyle çarpar. Böylece süzülürken yakınlaştırmak hızı bozmaz.
struct CameraInertia {
    struct Settings: Equatable {
        /// Sürtünme katsayısı (1/sn). Büyüdükçe kamera daha çabuk durur. 4 ≈ 0,58 sn'de hızın %10'una iner.
        var friction: Double = 4.2
        /// Bu hızın (ekran noktası/sn) altında süzülme biter.
        var stopSpeed: Double = 9
        /// Hız ölçümünde geriye bakılan süre (sn).
        var sampleWindow: Double = 0.09
        /// Bırakmadan önce fare bu süreden uzun durduysa atalet yok (sn).
        var releaseStillness: Double = 0.06
        /// En yüksek başlangıç hızı (ekran noktası/sn): çok sert savuruşlar haritayı fırlatmasın.
        var maximumSpeed: Double = 7_000
    }

    var settings = Settings()
    /// Süzülme hızı (dünya birimi / sn, ölçek 1'de). Sıfırsa süzülme yok.
    private(set) var velocity = CGVector.zero
    private var samples: [(time: TimeInterval, delta: CGVector)] = []

    var isCoasting: Bool { velocity != .zero }

    /// Yeni bir tıklama: süzülme anında durur, ölçüm baştan başlar.
    mutating func stop() {
        velocity = .zero
        samples.removeAll(keepingCapacity: true)
    }

    /// Sürükleme sırasında kameranın bu olayda kaydığı miktar (ölçek 1'e bölünmüş).
    mutating func track(delta: CGVector, at time: TimeInterval) {
        samples.append((time, delta))
        samples.removeAll { time - $0.time > settings.sampleWindow * 3 }
    }

    /// Tuş bırakıldı: son örneklerden hız hesaplanır ve süzülme başlar.
    mutating func release(at time: TimeInterval, screenScale: CGFloat) {
        defer { samples.removeAll(keepingCapacity: true) }
        guard let last = samples.last, time - last.time <= settings.releaseStillness else {
            velocity = .zero
            return
        }
        let recent = samples.filter { last.time - $0.time <= settings.sampleWindow }
        guard let first = recent.first else { velocity = .zero; return }
        // İlk örneğin hareketi, ondan önceki zaman aralığına aittir; aralığı ilk örnekten başlatırken onu dışarıda bırak.
        let span = last.time - first.time
        let moved = recent.dropFirst().reduce(CGVector.zero) { CGVector(dx: $0.dx + $1.delta.dx, dy: $0.dy + $1.delta.dy) }
        guard span > 0.004 else { velocity = .zero; return }
        var candidate = CGVector(dx: moved.dx / span, dy: moved.dy / span)
        let speed = Self.length(candidate) / max(screenScale, 0.0001)
        if speed > settings.maximumSpeed {
            let factor = settings.maximumSpeed / speed
            candidate = CGVector(dx: candidate.dx * factor, dy: candidate.dy * factor)
        }
        velocity = speed < settings.stopSpeed ? .zero : candidate
    }

    /// Bir kare ilerletir; kameranın bu karede kayacağı miktarı (ölçek 1'de) döndürür.
    /// `screenScale`: ekran noktası başına dünya birimi (durma eşiği ekranda ölçülür).
    mutating func step(_ dt: TimeInterval, screenScale: CGFloat) -> CGVector {
        guard isCoasting, dt > 0 else { return .zero }
        let dt = min(dt, 0.1)
        let decay = exp(-settings.friction * dt)
        // Üstel yavaşlamanın tam integrali: kare süresinden bağımsız, aynı toplam yol.
        let travel = (1 - decay) / settings.friction
        let move = CGVector(dx: velocity.dx * travel, dy: velocity.dy * travel)
        velocity = CGVector(dx: velocity.dx * decay, dy: velocity.dy * decay)
        if Self.length(velocity) / max(screenScale, 0.0001) < settings.stopSpeed { velocity = .zero }
        return move
    }

    /// Kamera haritanın kenarına dayandıysa o eksendeki hız sıfırlanır.
    mutating func blocked(x: Bool, y: Bool) {
        if x { velocity.dx = 0 }
        if y { velocity.dy = 0 }
    }

    private static func length(_ vector: CGVector) -> Double {
        Double(hypot(vector.dx, vector.dy))
    }
}
