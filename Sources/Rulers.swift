import AppKit
import SpriteKit

/// 1 Ocak 1877'deki hükümdar ve devlet başkanları (Portraits/rulers_1877.json).
/// Portreler kamu malı veya CC BY; kaynak ve atıf aynı dosyada.
enum Rulers {
    struct Credit: Decodable {
        let license: String
        let author: String
        let source: String
    }

    struct Ruler: Decodable {
        let name: String
        let title: String
        let since: Int
        let portrait: String?
        let credit: Credit?
        let government: String?
        let religion: String?
    }

    private struct File: Decodable { let rulers: [String: Ruler] }

    static let historical: [String: Ruler] = {
        guard let url = Bundle.module.url(forResource: "rulers_1877", withExtension: "json", subdirectory: "Portraits"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [:] }
        return file.rulers
    }()

    static func ruler(for owner: String, era: MapScenario) -> Ruler? {
        era == .historical ? historical[owner] : nil
    }

    private static var portraits: [String: SKTexture] = [:]
    // Önbellek birden çok iş parçacığından okunabilir; kilitle korunur.
    private static let portraitLock = NSLock()

    static func portrait(for owner: String) -> SKTexture? {
        portraitLock.lock()
        defer { portraitLock.unlock() }
        if let cached = portraits[owner] { return cached }
        guard let file = historical[owner]?.portrait,
              let url = Bundle.module.url(forResource: (file as NSString).deletingPathExtension, withExtension: "jpg",
                                          subdirectory: "Portraits"),
              let image = NSImage(contentsOf: url),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let texture = SKTexture(cgImage: cgImage)
        texture.filteringMode = .linear
        portraits[owner] = texture
        return texture
    }

    /// Portresi olmayan hükümdar için baş harfler (madalyon içinde).
    static func monogram(_ name: String) -> String {
        let words = name.split(separator: " ").filter { word in
            guard let first = word.first else { return false }
            return first.isLetter && first.isUppercase && !word.hasSuffix(".")
        }
        return String(words.prefix(2).compactMap(\.first))
    }
}
