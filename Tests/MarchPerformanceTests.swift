import CoreGraphics
import Foundation
import Testing
@testable import OttomanMap

/// Hızlandırılmış yürüyüş hesabı eski yöntemle birebir aynı sonucu vermeli (1877 ve 2026 şehirleri).
struct MarchPerformanceTests {
    @Test func fastWalkingMatchesSampledWalkingForEveryCityPair() {
        MilitaryEngine.prepareWalkingGeometry()
        var compared = 0, direct = 0, mismatches: [String] = []
        for atlas in [HistoricalCityAtlas.bundled, HistoricalCityAtlas.modern].compactMap({ $0 }) {
            let byRegion = Dictionary(grouping: atlas.cities, by: \.province)
            for (region, cities) in byRegion {
                let sample = Array(cities.prefix(5))
                for origin in sample {
                    for target in sample where target.id != origin.id {
                        let result = MilitaryEngine.baselineWalkComparison(from: origin.selectionPoint, to: target.selectionPoint,
                                                                           region: region)
                        compared += 1
                        if result.fast != nil, result.fast == hypot(target.selectionPoint.x - origin.selectionPoint.x,
                                                                   target.selectionPoint.y - origin.selectionPoint.y) {
                            direct += 1
                        }
                        if result.fast != result.sampled { mismatches.append("\(origin.id)→\(target.id)") }
                    }
                }
            }
        }
        #expect(compared > 1_500)
        #expect(direct > compared / 3)
        #expect(mismatches.isEmpty, "\(mismatches.count) fark: \(mismatches.prefix(10))")
    }

    @Test func repeatedMarchPlansAreFast() throws {
        MilitaryEngine.prepareWalkingGeometry()
        let atlas = try #require(HistoricalCityAtlas.bundled)
        let byRegion = Dictionary(grouping: atlas.cities, by: \.province).filter { $0.value.count > 3 }
        let started = Date()
        for _ in 0..<20 {
            for (region, cities) in byRegion {
                _ = MilitaryEngine.baselineFastWalk(from: cities[0].selectionPoint, to: cities[1].selectionPoint, region: region)
            }
        }
        let perCall = Date().timeIntervalSince(started) / Double(20 * byRegion.count)
        // Eski yöntem çağrı başına 14–70 ms sürüyordu; yeni yöntem paralel test yükünde bile 5 ms altında kalmalı.
        #expect(perCall < 0.005, "çağrı başına \(perCall * 1000) ms")
    }
}
