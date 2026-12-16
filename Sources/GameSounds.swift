import AVFoundation
import Foundation

/// Savaş, fetih ve barış anlarının kısa sesleri. Hepsi kodla sentezlenir (kayıt veya lisanslı dosya yok),
/// bu yüzden Windows sürümüne de aynı algoritma taşınabilir.
/// - Savaş: iki ağır savaş davulu, ardından yükselen, kararsız (yarım ses aralıklı) pirinç uğultusu.
/// - Fetih: timpani vuruşu, yükselen majör boru fanfarı ve parıltılı çan.
/// - Barış: yumuşak, uzun sönen majör çan akoru.
enum GameSounds {
    static let preferenceKey = "OttomanMap.effectSounds"
    static let sampleRate = 44_100.0

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: preferenceKey) as? Bool ?? true
    }

    static func play(_ kind: GameMoment.Kind) {
        guard enabled else { return }
        Player.queue.async { Player.shared.play(kind) }
    }

    /// Ses motoru ve üç ses önceden, arka planda hazırlanır. İlk gösteride ana iş parçacığında
    /// AVAudioEngine kurmak ekranı ~0,1 sn donduruyordu.
    static func prepare() {
        Player.queue.async { Player.shared.prepare() }
    }

    // MARK: - Sentez

    static func samples(for kind: GameMoment.Kind) -> [Float] {
        switch kind {
        case .war: warSamples()
        case .conquest, .triumph: conquestSamples()
        case .peace: peaceSamples()
        }
    }

    private static func buffer(seconds: Double) -> [Float] {
        Array(repeating: 0, count: Int(seconds * sampleRate))
    }

    /// Basit tekrarlanabilir gürültü (her çalışta aynı ses).
    private struct Noise {
        var state: UInt32 = 0x9E37_79B9
        mutating func next() -> Float {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5
            return Float(state) / Float(UInt32.max) * 2 - 1
        }
    }

    /// Perdesi aşağı kayan bir davul vuruşu ve deri gürültüsü.
    private static func drum(_ out: inout [Float], at start: Double, pitch: Double, gain: Float, decay: Double) {
        var noise = Noise()
        var phase = 0.0
        var lowpass: Float = 0
        let first = Int(start * sampleRate)
        let length = Int(decay * 6 * sampleRate)
        for i in 0..<length where first + i < out.count {
            let t = Double(i) / sampleRate
            let frequency = pitch * (1 + 1.6 * exp(-t * 28))
            phase += 2 * .pi * frequency / sampleRate
            let body = Float(sin(phase) * exp(-t / decay))
            lowpass += (noise.next() - lowpass) * 0.08
            let skin = lowpass * Float(exp(-t / 0.045)) * 1.6
            let attack = Float(min(1, t / 0.002))
            out[first + i] += (body + skin) * gain * attack
        }
    }

    /// Pirinç benzeri ton: harmonikleri azalan testere dalga, yavaş açılan zarfla.
    private static func brass(_ out: inout [Float], at start: Double, length: Double, frequency: Double,
                              gain: Float, attack: Double, release: Double, vibrato: Double = 0) {
        let first = Int(start * sampleRate)
        let count = Int(length * sampleRate)
        var phase = 0.0
        for i in 0..<count where first + i < out.count {
            let t = Double(i) / sampleRate
            phase += 2 * .pi * frequency * (1 + vibrato * sin(2 * .pi * 5.2 * t)) / sampleRate
            var value = 0.0
            for harmonic in 1...7 {
                value += sin(phase * Double(harmonic)) / pow(Double(harmonic), 1.35)
            }
            let envelope = min(1, t / attack) * min(1, max(0, (length - t) / release))
            out[first + i] += Float(value * envelope) * gain
        }
    }

    /// Çan: uyumsuz kısmi tonlarla, uzun sönümlü.
    private static func bell(_ out: inout [Float], at start: Double, frequency: Double, gain: Float, decay: Double) {
        let partials: [(ratio: Double, level: Double, decay: Double)] = [
            (1, 1, 1), (2.01, 0.45, 0.7), (2.76, 0.32, 0.5), (4.07, 0.18, 0.3), (5.43, 0.09, 0.2)
        ]
        let first = Int(start * sampleRate)
        let count = Int(decay * 5 * sampleRate)
        for i in 0..<count where first + i < out.count {
            let t = Double(i) / sampleRate
            var value = 0.0
            for partial in partials {
                value += sin(2 * .pi * frequency * partial.ratio * t) * partial.level * exp(-t / (decay * partial.decay))
            }
            out[first + i] += Float(value * min(1, t / 0.004)) * gain
        }
    }

    private static func finish(_ samples: [Float], peak: Float = 0.82) -> [Float] {
        let maximum = samples.reduce(0) { max($0, abs($1)) }
        guard maximum > 0 else { return samples }
        let scale = peak / maximum
        let fade = Int(0.03 * sampleRate)
        return samples.enumerated().map { index, value in
            let tail = samples.count - index
            return tanh(value * scale * 1.15) * (tail < fade ? Float(tail) / Float(fade) : 1)
        }
    }

    private static func warSamples() -> [Float] {
        var out = buffer(seconds: 2.9)
        drum(&out, at: 0, pitch: 52, gain: 1, decay: 0.38)
        drum(&out, at: 0.42, pitch: 47, gain: 1.15, decay: 0.5)
        // Kararsız pirinç: Re ve Mi bemol (yarım ses), altında bir oktav pes Re.
        brass(&out, at: 0.55, length: 2.3, frequency: 73.4, gain: 0.30, attack: 0.9, release: 0.7, vibrato: 0.004)
        brass(&out, at: 0.55, length: 2.3, frequency: 146.8, gain: 0.20, attack: 1.0, release: 0.7, vibrato: 0.005)
        brass(&out, at: 0.85, length: 2.0, frequency: 155.6, gain: 0.15, attack: 1.1, release: 0.7, vibrato: 0.006)
        drum(&out, at: 1.55, pitch: 44, gain: 0.7, decay: 0.6)
        return finish(out)
    }

    private static func conquestSamples() -> [Float] {
        var out = buffer(seconds: 2.8)
        drum(&out, at: 0, pitch: 98, gain: 0.9, decay: 0.32)
        // Do majör fanfar: Sol–Do–Mi–Sol, son nota uzun ve parlak.
        let notes: [(start: Double, length: Double, frequency: Double)] = [
            (0.05, 0.20, 392.0), (0.24, 0.20, 523.3), (0.43, 0.20, 659.3), (0.62, 1.55, 784.0)
        ]
        for note in notes {
            brass(&out, at: note.start, length: note.length, frequency: note.frequency, gain: 0.16,
                  attack: 0.018, release: note.length > 1 ? 0.9 : 0.06, vibrato: note.length > 1 ? 0.004 : 0)
        }
        brass(&out, at: 0.62, length: 1.55, frequency: 523.3, gain: 0.10, attack: 0.03, release: 0.9)
        brass(&out, at: 0.62, length: 1.55, frequency: 261.6, gain: 0.12, attack: 0.03, release: 0.9)
        drum(&out, at: 0.62, pitch: 82, gain: 0.85, decay: 0.45)
        bell(&out, at: 0.66, frequency: 1568, gain: 0.10, decay: 0.55)
        bell(&out, at: 0.80, frequency: 2093, gain: 0.07, decay: 0.45)
        return finish(out)
    }

    private static func peaceSamples() -> [Float] {
        var out = buffer(seconds: 3.0)
        bell(&out, at: 0, frequency: 523.3, gain: 0.35, decay: 0.9)
        bell(&out, at: 0.12, frequency: 659.3, gain: 0.28, decay: 0.9)
        bell(&out, at: 0.24, frequency: 784.0, gain: 0.24, decay: 0.9)
        brass(&out, at: 0.1, length: 2.6, frequency: 261.6, gain: 0.05, attack: 0.6, release: 1.4)
        return finish(out, peak: 0.6)
    }

    // MARK: - Çalma

    private final class Player {
        /// Yalnız `queue` üzerinde kullanılır.
        static let shared = Player()
        static let queue = DispatchQueue(label: "OttomanMap.sounds", qos: .userInitiated)
        private let engine = AVAudioEngine()
        private let node = AVAudioPlayerNode()
        private let format = AVAudioFormat(standardFormatWithSampleRate: GameSounds.sampleRate, channels: 1)!
        private var cache: [GameMoment.Kind: AVAudioPCMBuffer] = [:]

        init() {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 0.7
        }

        func prepare() {
            for kind in [GameMoment.Kind.war, .conquest, .peace] { _ = buffer(for: kind) }
        }

        func play(_ kind: GameMoment.Kind) {
            guard let buffer = buffer(for: kind) else { return }
            if !engine.isRunning {
                do { try engine.start() } catch { return }
            }
            node.stop()
            node.scheduleBuffer(buffer, at: nil, options: [])
            node.play()
        }

        private func buffer(for kind: GameMoment.Kind) -> AVAudioPCMBuffer? {
            if let cached = cache[kind] { return cached }
            let samples = GameSounds.samples(for: kind)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                  let channel = buffer.floatChannelData?[0] else { return nil }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
            cache[kind] = buffer
            return buffer
        }
    }
}
