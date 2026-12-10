import AppKit
import SwiftUI

enum FirmanStyle {
    static let paper = Bundle.module.url(forResource: "firman_paper", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }
    static let handName = "Apple-Chancery"
    static func hand(_ size: CGFloat) -> Font { .custom(handName, size: size) }
    static func text(_ size: CGFloat) -> Font { .system(size: size) }

    static let ink = Color(nsColor: Parchment.ink)
    static let brass = Color(red: 0.60, green: 0.37, blue: 0.15)
}

extension View {
    func firmanPaper() -> some View {
        let shape = RoundedRectangle(cornerRadius: 5)
        return background {
            GeometryReader { geometry in
                if let paper = FirmanStyle.paper {
                    Image(nsImage: paper).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                } else {
                    Color(nsColor: Parchment.light)
                }
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(FirmanStyle.brass.opacity(0.78), lineWidth: 0.85)
                .padding(3)
                .allowsHitTesting(false)
        }
        .shadow(color: Color.black.opacity(0.24), radius: 4, y: 2)
    }
}

struct FirmanReveal<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened = false
    var reduceMotionOverride: Bool?
    var onOpen: () -> Void = {}
    @ViewBuilder let content: () -> Content

    var body: some View {
        let immediately = reduceMotionOverride ?? reduceMotion
        VStack(spacing: -2) {
            roller
            if opened || immediately {
                content()
                    .transition(.opacity.combined(with: .scale(scale: 0.28, anchor: .top)))
            } else {
                rolledPaper
                    .accessibilityLabel("Mühürlü ferman açılıyor")
                    .transition(.opacity)
            }
            roller
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 7)
        .task(id: immediately) {
            guard !opened else { return }
            if immediately {
                opened = true
                onOpen()
                return
            }
            do {
                try await Task.sleep(nanoseconds: 220_000_000)
            } catch {
                return
            }
            withAnimation(.easeInOut(duration: 0.38)) { opened = true }
            onOpen()
        }
    }

    private var roller: some View {
        Capsule()
            .fill(LinearGradient(colors: [Color(red: 0.21, green: 0.12, blue: 0.08),
                                          FirmanStyle.brass, Color(red: 0.18, green: 0.10, blue: 0.06)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay { Capsule().strokeBorder(FirmanStyle.brass, lineWidth: 0.6) }
            .frame(width: 418, height: 7)
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
            .accessibilityHidden(true)
    }

    private var rolledPaper: some View {
        ZStack {
            FirmanStyle.brass.opacity(0.16)
            Rectangle().fill(Color(red: 0.42, green: 0.11, blue: 0.09)).frame(width: 14)
            ZStack {
                Circle().fill(Color(red: 0.53, green: 0.16, blue: 0.13))
                Circle().strokeBorder(Color(red: 0.72, green: 0.30, blue: 0.20), lineWidth: 1.8).padding(3)
                Image(systemName: "seal").font(.system(size: 16, weight: .medium)).foregroundStyle(.black.opacity(0.42))
            }
            .frame(width: 34, height: 34)
            .shadow(color: .black.opacity(0.26), radius: 1.5, y: 1)
        }
        .frame(width: 396, height: 56)
        .firmanPaper()
    }
}

struct NoticeFirman: View {
    let notice: DispatchNotice
    let date: Date
    let acknowledge: () -> Void
    let showCampaign: (() -> Void)?
    let showProvince: (() -> Void)?
    let close: () -> Void
    var showArmy: (() -> Void)? = nil
    var reply: ((Bool) -> Void)? = nil
    var replyIssue: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("Haber Fermanı").font(FirmanStyle.hand(22))
                Spacer()
                Text(date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "tr_TR"))))
                    .font(.system(size: 11))
            }
            Rectangle().fill(FirmanStyle.brass.opacity(0.55)).frame(height: 1)
            Text(notice.title).font(FirmanStyle.hand(25)).accessibilityAddTraits(.isHeader)
            Text(notice.body).font(FirmanStyle.text(14)).fixedSize(horizontal: false, vertical: true)
            if let showArmy {
                Button("Orduya git", action: showArmy).buttonStyle(ParchmentButtonStyle())
            } else if let showProvince {
                Button("Haritada göster", action: showProvince).buttonStyle(ParchmentButtonStyle())
            }
            if let replyIssue { Text(replyIssue).font(FirmanStyle.text(12)) }
            HStack {
                if let reply {
                    Button("Kabul et") { reply(true) }.buttonStyle(ParchmentButtonStyle(prominent: true))
                        .disabled(replyIssue != nil)
                    Button("Reddet") { reply(false) }.buttonStyle(ParchmentButtonStyle())
                } else {
                    Button("Okudum", action: acknowledge).buttonStyle(ParchmentButtonStyle(prominent: true))
                        .keyboardShortcut(.defaultAction)
                    if let showCampaign { Button("Kampanya fermanı", action: showCampaign).buttonStyle(ParchmentButtonStyle()) }
                }
                Button("Kapat", action: close).buttonStyle(ParchmentButtonStyle()).keyboardShortcut(.cancelAction)
            }.font(.system(size: 12))
        }
        .foregroundStyle(FirmanStyle.ink)
        .padding(20)
        .frame(width: 396, alignment: .leading)
        .firmanPaper()
    }
}
