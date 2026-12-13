import CoreGraphics
import Testing
@testable import OttomanMap

/// Steam hedefi: 1080p, 1440p, 4K ve dar pencerede paneller doğru ölçeklenmeli.
struct InterfaceScaleTests {
    @Test func automaticScaleFollowsResolution() {
        #expect(InterfaceScale.value(for: CGSize(width: 1920, height: 1080), preference: 1) == 1)
        #expect(InterfaceScale.value(for: CGSize(width: 2560, height: 1440), preference: 1) == 1.33)
        #expect(InterfaceScale.value(for: CGSize(width: 3840, height: 2160), preference: 1) == 2)
        // Ultra geniş ekran: yükseklik belirler.
        #expect(InterfaceScale.value(for: CGSize(width: 3440, height: 1440), preference: 1) == 1.33)
        // Varsayılan pencere ve dar pencereler küçülür ama okunaklı sınırın altına inmez.
        #expect(InterfaceScale.value(for: CGSize(width: 1100, height: 680), preference: 1) == 0.94)
        #expect(InterfaceScale.value(for: CGSize(width: 640, height: 400), preference: 1) == 0.72)
    }

    @Test func preferenceCannotOverflowSmallWindows() {
        #expect(InterfaceScale.value(for: CGSize(width: 1920, height: 1080), preference: 1.3) == 1.3)
        #expect(InterfaceScale.value(for: CGSize(width: 1920, height: 1080), preference: 0.85) == 0.85)
        // 800×500'de "Çok büyük" seçilse bile panel pencereye sığacak ölçekte kalır.
        let narrow = InterfaceScale.value(for: CGSize(width: 800, height: 500), preference: 1.3)
        #expect(narrow <= 0.93)
        #expect(InterfaceScale.value(for: CGSize(width: 7680, height: 4320), preference: 1.3) == 2.4)
    }
}
