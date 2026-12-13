import AppKit
import CoreText

/// Oyunun yazı tipleri: açık lisanslı (SIL OFL 1.1), uygulamayla birlikte dağıtılır; Windows'ta da aynıdır.
/// - Cormorant Garamond: ülke adları, başkentler, panel ve ferman başlıkları.
/// - EB Garamond: şehir ve bölge adları, deniz ve dağ adları (eğik), plakalar ve bilgi kartı.
/// Lisans metinleri Fonts/OFL-*.txt dosyalarındadır.
enum AtlasFonts {
    static var display: String { ensure(); return "CormorantGaramond-Bold" }
    static var displayItalic: String { ensure(); return "CormorantGaramond-BoldItalic" }
    static var text: String { ensure(); return "EBGaramond-Medium" }
    static var italic: String { ensure(); return "EBGaramond-Italic" }
    static var interface: String { ensure(); return "EBGaramond-SemiBold" }
    static var interfaceMedium: String { ensure(); return "EBGaramond-Medium" }

    private static let registration: Void = {
        guard let folder = Bundle.module.url(forResource: "Fonts", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension.lowercased() == "ttf" {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
    }()

    /// Yazı tiplerini süreç için bir kez kaydeder (ilk kullanımda kendiliğinden çağrılır).
    static func ensure() { _ = registration }

    /// Rakamlar plakalarda düz (lining) görünsün: Garamond'un varsayılan eski usul rakamları yerine.
    static func font(_ name: String, size: CGFloat) -> NSFont? {
        ensure()
        let features: [[CFString: Any]] = [[kCTFontOpenTypeFeatureTag: "lnum", kCTFontOpenTypeFeatureValue: 1]]
        let descriptor = CTFontDescriptorCreateWithAttributes([
            kCTFontNameAttribute: name, kCTFontFeatureSettingsAttribute: features
        ] as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        guard (CTFontCopyPostScriptName(font) as String) == name else { return NSFont(name: name, size: size) }
        return font as NSFont
    }
}
