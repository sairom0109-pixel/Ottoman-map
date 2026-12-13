import AppKit
import SwiftUI

/// Savaş, fetih ve barış anlarının tam ekran kısa gösterisi. Tıklamaları geçirir (haritayı kilitlemez).
/// Zaman çizelgesi tek bir `t` (saniye) değerinden hesaplanır; böylece önizleme testinde herhangi bir an
/// aynen çizilebilir ve ses ile görüntü aynı vuruşlara oturur (savaş davulları 0 ve 0,42 sn, fanfar 0,62 sn).
struct GameMomentOverlay: View {
    @ObservedObject var military: MilitaryController
    var playSound = true

    var body: some View {
        ZStack {
            if let moment = military.moment {
                GameMomentPlayer(moment: moment, playSound: playSound) { [weak military] in
                    military?.finishMoment(moment.id)
                }
                .id(moment.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}

private struct GameMomentPlayer: View {
    let moment: GameMoment
    let playSound: Bool
    let finished: () -> Void
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            GameMomentFrame(moment: moment, t: t)
        }
        .onAppear {
            start = Date()
            if playSound { GameSounds.play(moment.kind) }
            DispatchQueue.main.asyncAfter(deadline: .now() + moment.duration) { finished() }
        }
    }
}

/// Bir anın belirli bir saniyedeki görüntüsü (önizleme testleri de bunu çizer).
struct GameMomentFrame: View {
    let moment: GameMoment
    let t: Double
    var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    private var fadeOut: Double { clamp((moment.duration - t) / 0.55) }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let center = CGPoint(x: size.width / 2, y: min(size.height * 0.36, size.height / 2 - 40))
            ZStack {
                switch moment.kind {
                case .war: warBackdrop(size: size)
                case .conquest: conquestBackdrop(size: size, center: center)
                case .peace: peaceBackdrop(size: size, center: center)
                }
                banner
                    .frame(width: min(600, size.width - 48))
                    .position(center)
                if moment.kind == .conquest, !reduceMotion { conquestSparks(center: center) }
            }
            .opacity(fadeOut)
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(moment.kicker). \(moment.headline). \(moment.detail)")
    }

    // MARK: Savaş

    @ViewBuilder private func warBackdrop(size: CGSize) -> some View {
        let beat = pulse(t, at: 0.02, width: 0.16) + pulse(t, at: 0.44, width: 0.18) * 1.1 + pulse(t, at: 1.57, width: 0.25) * 0.6
        let base = 0.42 * clamp(t / 0.2)
        RadialGradient(colors: [.clear, Color(red: 0.35, green: 0.02, blue: 0.02).opacity(0.55),
                                Color(red: 0.12, green: 0, blue: 0).opacity(0.92)],
                       center: .center, startRadius: min(size.width, size.height) * 0.22,
                       endRadius: max(size.width, size.height) * 0.75)
            .opacity(min(1, base + 0.5 * beat))
        Color(red: 0.6, green: 0.05, blue: 0.02).opacity(0.16 * beat).blendMode(.multiply)
        if !reduceMotion {
            Canvas { context, canvas in
                for i in 0..<46 {
                    let life = 2.2 + 1.4 * random(i, 1)
                    let age = (t + random(i, 2) * life).truncatingRemainder(dividingBy: life)
                    let x = canvas.width * random(i, 3) + sin(age * 1.7 + Double(i)) * 18
                    let y = canvas.height * (1.02 - age / life * (0.55 + 0.4 * random(i, 4)))
                    let alpha = sin(.pi * age / life) * clamp(t / 0.6) * 0.85
                    let radius = 1.1 + 2.2 * random(i, 5)
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect.insetBy(dx: -radius * 1.5, dy: -radius * 1.5)),
                                 with: .color(Color(red: 1, green: 0.35, blue: 0.08).opacity(alpha * 0.25)))
                    context.fill(Path(ellipseIn: rect), with: .color(Color(red: 1, green: 0.72, blue: 0.3).opacity(alpha)))
                }
            }
        }
        // Sinematik siyah şeritler.
        let bar = size.height * 0.085 * easeOut(clamp(t / 0.35))
        VStack(spacing: 0) {
            Color.black.frame(height: bar)
            Spacer(minLength: 0)
            Color.black.frame(height: bar)
        }
    }

    // MARK: Fetih

    @ViewBuilder private func conquestBackdrop(size: CGSize, center: CGPoint) -> some View {
        let flash = pulse(t, at: 0.05, width: 0.22) * 0.55 + pulse(t, at: 0.66, width: 0.3) * 0.4
        RadialGradient(colors: [Color(red: 0.1, green: 0.07, blue: 0.02).opacity(0), Color.black.opacity(0.5)],
                       center: UnitPoint(x: center.x / max(1, size.width), y: center.y / max(1, size.height)),
                       startRadius: 120, endRadius: max(size.width, size.height) * 0.8)
            .opacity(clamp(t / 0.3))
        Canvas { context, canvas in
            let reach = max(canvas.width, canvas.height) * 0.9
            let turn = reduceMotion ? 0 : t * 0.16
            let rays = 18
            let rayAlpha = 0.16 * clamp(t / 0.35) * (0.8 + 0.2 * sin(t * 3))
            for i in 0..<rays {
                let angle = Double(i) / Double(rays) * 2 * .pi + turn
                let spread = 0.07 + 0.03 * random(i, 9)
                var ray = Path()
                ray.move(to: center)
                ray.addLine(to: CGPoint(x: center.x + cos(angle - spread) * reach, y: center.y + sin(angle - spread) * reach))
                ray.addLine(to: CGPoint(x: center.x + cos(angle + spread) * reach, y: center.y + sin(angle + spread) * reach))
                ray.closeSubpath()
                context.fill(ray, with: .radialGradient(
                    Gradient(colors: [Color(red: 1, green: 0.86, blue: 0.5).opacity(rayAlpha), .clear]),
                    center: center, startRadius: 40, endRadius: reach * 0.5))
            }
            let glow = CGRect(x: center.x - 360, y: center.y - 220, width: 720, height: 440)
            context.fill(Path(ellipseIn: glow), with: .radialGradient(
                Gradient(colors: [Color(red: 1, green: 0.82, blue: 0.45).opacity(0.38 * clamp(t / 0.3)), .clear]),
                center: center, startRadius: 0, endRadius: 360))
        }
        .blendMode(.screen)
        Color(red: 1, green: 0.9, blue: 0.62).opacity(flash).blendMode(.screen)
    }

    /// Altın kıvılcım patlamaları: ilk vuruşta ve fanfarın tepe notasında; şeridin önünde saçılır.
    private func conquestSparks(center: CGPoint) -> some View {
        Canvas { context, _ in
            for (burst, origin) in [(0, 0.0), (1, 0.62)] {
                let age = t - origin
                guard age > 0 else { continue }
                for i in 0..<90 {
                    let seed = i + burst * 100
                    let angle = random(seed, 1) * 2 * .pi
                    let speed = 320 + 640 * random(seed, 2)
                    let life = 1.2 + 1.0 * random(seed, 3)
                    guard age < life else { continue }
                    let drag = (1 - exp(-age * 2.6)) / 2.6
                    let x = center.x + cos(angle) * speed * drag
                    let y = center.y + sin(angle) * speed * drag * 0.7 + 140 * age * age
                    let alpha = (1 - age / life) * (0.6 + 0.4 * sin(age * 30 + Double(i)))
                    let radius = (1.6 + 2.6 * random(seed, 4)) * (1 - 0.6 * age / life)
                    let gold = Color(red: 1, green: 0.78 + 0.2 * random(seed, 5), blue: 0.35 + 0.4 * random(seed, 6))
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect.insetBy(dx: -radius * 0.9, dy: -radius * 0.9)),
                                 with: .color(gold.opacity(alpha * 0.3)))
                    context.fill(Path(ellipseIn: rect), with: .color(gold.opacity(alpha)))
                }
            }
        }
        .blendMode(.screen)
    }

    // MARK: Barış

    @ViewBuilder private func peaceBackdrop(size: CGSize, center: CGPoint) -> some View {
        RadialGradient(colors: [Color(red: 1, green: 0.97, blue: 0.86).opacity(0.34), Color(red: 0.75, green: 0.85, blue: 0.95).opacity(0.10), .clear],
                       center: UnitPoint(x: center.x / max(1, size.width), y: center.y / max(1, size.height)),
                       startRadius: 40, endRadius: max(size.width, size.height) * 0.7)
            .opacity(easeOut(clamp(t / 0.8)))
        if !reduceMotion {
            Canvas { context, canvas in
                for i in 0..<30 {
                    let life = 3.0 + random(i, 1)
                    let age = t + random(i, 2) * 0.6
                    let x = center.x + (random(i, 3) - 0.5) * canvas.width * 0.7 + sin(age + Double(i)) * 10
                    let y = center.y + 160 - age / life * 260 * (0.5 + random(i, 4))
                    let alpha = sin(.pi * clamp(age / life)) * 0.7
                    let radius = 1.4 + 2 * random(i, 5)
                    context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                                 with: .color(Color(red: 1, green: 0.96, blue: 0.8).opacity(alpha)))
                }
            }
        }
    }

    // MARK: Şerit

    private var bannerScale: Double {
        if reduceMotion { return 1 }
        switch moment.kind {
        case .war:
            // Sert iniş: büyükten küçüğe çarpar, hafifçe geri teper.
            let p = clamp(t / 0.16)
            return t < 0.16 ? 1.55 - 0.6 * easeIn(p) : 0.95 + 0.05 * (1 - exp(-(t - 0.16) * 14))
        case .conquest:
            // Yaylanarak büyür: 0,6 → 1,08 → 1.
            return 1 + (0.6 - 1) * exp(-t * 7) * cos(t * 13)
        case .peace:
            return 0.96 + 0.04 * easeOut(clamp(t / 0.9))
        }
    }

    private var bannerShake: CGSize {
        guard moment.kind == .war, !reduceMotion else { return .zero }
        let hit = exp(-max(0, t - 0.14) * 9) * (t > 0.14 ? 1 : 0) + exp(-max(0, t - 0.44) * 9) * (t > 0.44 ? 1.2 : 0)
        return CGSize(width: sin(t * 83) * 7 * hit, height: cos(t * 71) * 5 * hit)
    }

    private var bannerOpacity: Double {
        switch moment.kind {
        case .war: clamp(t / 0.08)
        case .conquest: clamp(t / 0.12)
        case .peace: easeOut(clamp(t / 0.7))
        }
    }

    private var palette: (plate: [Color], edge: Color, kicker: Color, title: Color, detail: Color) {
        switch moment.kind {
        case .war:
            ([Color(red: 0.20, green: 0.03, blue: 0.03), Color(red: 0.07, green: 0.02, blue: 0.02)],
             Color(red: 0.80, green: 0.30, blue: 0.20), Color(red: 1, green: 0.42, blue: 0.30),
             Color(nsColor: AtlasTheme.ivory), Color(red: 0.93, green: 0.80, blue: 0.70))
        case .conquest:
            ([Color(nsColor: AtlasTheme.navy), Color(nsColor: AtlasTheme.navyDeep)],
             Color(nsColor: AtlasTheme.brassLight), Color(nsColor: AtlasTheme.brassLight),
             Color(red: 1, green: 0.95, blue: 0.82), Color(nsColor: AtlasTheme.paperShade))
        case .peace:
            ([Color(nsColor: AtlasTheme.paper), Color(nsColor: AtlasTheme.paperShade)],
             Color(nsColor: AtlasTheme.brass), Color(red: 0.27, green: 0.42, blue: 0.22),
             Color(nsColor: AtlasTheme.ink), Color(nsColor: AtlasTheme.inkMuted))
        }
    }

    private var banner: some View {
        let colors = palette
        let rise = moment.kind == .peace ? 18 * (1 - easeOut(clamp(t / 0.9))) : 0
        return VStack(spacing: 10) {
            HStack(spacing: 14) {
                emblem(side: -1)
                Text(moment.kicker)
                    .font(.custom(AtlasFonts.display, size: 17))
                    .tracking(7)
                    .foregroundStyle(colors.kicker)
                emblem(side: 1)
            }
            if let owner = moment.flagOwner, let image = MilitaryFlags.image(owner: owner, era: moment.era) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 66, height: 41)
                    .overlay(Rectangle().strokeBorder(colors.edge.opacity(0.8), lineWidth: 1))
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
            }
            Text(moment.headline)
                .font(.custom(AtlasFonts.display, size: 40))
                .foregroundStyle(colors.title)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .shadow(color: moment.kind == .conquest ? Color(red: 1, green: 0.8, blue: 0.4).opacity(0.5) : .clear, radius: 10)
            Rectangle()
                .fill(LinearGradient(colors: [.clear, colors.edge, .clear], startPoint: .leading, endPoint: .trailing))
                .frame(width: 260, height: 1)
            Text(moment.detail)
                .font(.custom(AtlasFonts.italic, size: 17))
                .foregroundStyle(colors.detail)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if moment.kind == .conquest, moment.streak >= 2 {
                streakBadge
            }
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(LinearGradient(colors: colors.plate, startPoint: .top, endPoint: .bottom))
                    .opacity(moment.kind == .peace ? 0.97 : 0.93)
                RoundedRectangle(cornerRadius: 8).strokeBorder(colors.edge.opacity(0.9), lineWidth: 1.4)
                RoundedRectangle(cornerRadius: 5).strokeBorder(colors.edge.opacity(0.35), lineWidth: 0.8).padding(5)
            }
            .shadow(color: .black.opacity(0.55), radius: 22, y: 8)
            .shadow(color: moment.kind == .conquest ? Color(red: 1, green: 0.78, blue: 0.35).opacity(0.45 * clamp(t / 0.4)) : .clear,
                    radius: 30)
        }
        .scaleEffect(bannerScale)
        .offset(x: bannerShake.width, y: bannerShake.height + rise)
        .opacity(bannerOpacity)
    }

    private var streakBadge: some View {
        let glow = 0.6 + 0.4 * sin(t * 7)
        return Text("FETİH SERİSİ  ×\(moment.streak)")
            .font(.custom(AtlasFonts.display, size: 15))
            .tracking(3)
            .foregroundStyle(Color(red: 0.16, green: 0.08, blue: 0.02))
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(Capsule().fill(LinearGradient(colors: [Color(red: 1, green: 0.88, blue: 0.55), Color(red: 0.86, green: 0.6, blue: 0.24)],
                                                       startPoint: .top, endPoint: .bottom)))
            .shadow(color: Color(red: 1, green: 0.7, blue: 0.25).opacity(glow * 0.8), radius: 10)
            .scaleEffect(reduceMotion ? 1 : 1 + 0.25 * exp(-max(0, t - 0.7) * 6) * (t > 0.7 ? 1 : 0))
            .opacity(clamp((t - 0.6) / 0.15))
    }

    @ViewBuilder private func emblem(side: CGFloat) -> some View {
        let color = palette.edge
        switch moment.kind {
        case .war: CrossedSabres().stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round)).frame(width: 30, height: 22)
        case .conquest: LaurelSprig().fill(color).frame(width: 40, height: 22).scaleEffect(x: side, y: 1)
        case .peace: OliveSprig().fill(Color(red: 0.36, green: 0.48, blue: 0.27)).frame(width: 40, height: 20).scaleEffect(x: side, y: 1)
        }
    }

    // MARK: Yardımcılar

    private func clamp(_ value: Double) -> Double { min(1, max(0, value)) }
    private func easeOut(_ p: Double) -> Double { 1 - pow(1 - p, 3) }
    private func easeIn(_ p: Double) -> Double { p * p * p }
    private func pulse(_ t: Double, at center: Double, width: Double) -> Double {
        guard t >= center else { return 0 }
        return exp(-(t - center) / width)
    }
    /// Tekrarlanabilir 0…1 sayı: parçacıklar her karede aynı yerden doğar.
    private func random(_ index: Int, _ salt: Int) -> Double {
        var x = UInt64(truncatingIfNeeded: index &* 7_919 &+ salt &* 104_729 &+ 1)
        x ^= x >> 33; x &*= 0xff51_afd7_ed55_8ccd; x ^= x >> 33; x &*= 0xc4ce_b9fe_1a85_ec53; x ^= x >> 33
        return Double(x % 10_000) / 10_000
    }
}

// MARK: - Süsler

/// Çapraz iki kılıç (pala).
private struct CrossedSabres: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for flip in [false, true] {
            let start = CGPoint(x: flip ? rect.maxX - 3 : rect.minX + 3, y: rect.maxY - 2)
            let end = CGPoint(x: flip ? rect.minX + 4 : rect.maxX - 4, y: rect.minY + 1)
            let control = CGPoint(x: rect.midX + (flip ? -4 : 4), y: rect.midY + 6)
            path.move(to: start)
            path.addQuadCurve(to: end, control: control)
            // Balçak.
            let guardCenter = CGPoint(x: start.x + (end.x - start.x) * 0.18, y: start.y + (end.y - start.y) * 0.18)
            path.move(to: CGPoint(x: guardCenter.x - 4, y: guardCenter.y - 3))
            path.addLine(to: CGPoint(x: guardCenter.x + 4, y: guardCenter.y + 3))
        }
        return path
    }
}

/// Defne dalı: yay üzerinde sivri yapraklar.
private struct LaurelSprig: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        var stem = Path()
        stem.move(to: CGPoint(x: rect.maxX, y: rect.midY + 4))
        stem.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.midY - 2), control: CGPoint(x: rect.midX, y: rect.maxY + 2))
        path.addPath(stem.strokedPath(StrokeStyle(lineWidth: 1.1)))
        for i in 0..<5 {
            let p = Double(i) / 5 + 0.08
            let x = rect.maxX - rect.width * p
            let y = rect.midY + 4 + (rect.height * 0.22) * sin(.pi * p)
            for up in [true, false] {
                let leaf = Path(ellipseIn: CGRect(x: -4.2, y: -1.6, width: 8.4, height: 3.2))
                let angle = up ? -0.75 : 0.55
                path.addPath(leaf.applying(CGAffineTransform(rotationAngle: angle)
                    .concatenating(CGAffineTransform(translationX: x - 2, y: y + (up ? -3 : 2.5)))))
            }
        }
        return path
    }
}

/// Zeytin dalı: ince sap, karşılıklı uzun yapraklar ve iki zeytin.
private struct OliveSprig: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        var stem = Path()
        stem.move(to: CGPoint(x: rect.maxX, y: rect.midY))
        stem.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addPath(stem.strokedPath(StrokeStyle(lineWidth: 1)))
        for i in 0..<4 {
            let x = rect.maxX - rect.width * (Double(i) * 0.22 + 0.15)
            for up in [true, false] {
                let leaf = Path(ellipseIn: CGRect(x: -5, y: -1.3, width: 10, height: 2.6))
                path.addPath(leaf.applying(CGAffineTransform(rotationAngle: up ? -0.5 : 0.5)
                    .concatenating(CGAffineTransform(translationX: x - 3, y: rect.midY + (up ? -3 : 3)))))
            }
        }
        path.addEllipse(in: CGRect(x: rect.minX + 2, y: rect.midY + 2, width: 4, height: 5))
        path.addEllipse(in: CGRect(x: rect.minX + rect.width * 0.4, y: rect.midY - 7, width: 4, height: 5))
        return path
    }
}

/// Fare olaylarını hiç yakalamayan barındırıcı: tam ekran gösteri haritanın üstünde durur ama tıklanamaz.
final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
