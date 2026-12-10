import Foundation
import CoreGraphics

enum MilitaryMap {
    struct Capital: Decodable {
        let name: String
        let longitude: Double
        let latitude: Double

        var point: CGPoint { MapProjection.point(longitude: longitude, latitude: latitude) }
    }

    struct Seed {
        let territory: MilitaryTerritory
        let outline: CGPath
        let key: String
    }

    private struct Cell: Hashable {
        let x: Int
        let y: Int
    }

    static func theater(era: MapScenario, seeds: [Seed]) -> MilitaryTheater {
        var ownersByCell: [Cell: Set<Int>] = [:]
        for seed in seeds {
            seed.outline.applyWithBlock { pointer in
                let element = pointer.pointee
                guard element.type == .moveToPoint || element.type == .addLineToPoint else { return }
                let point = element.points[0]
                let cell = Cell(x: Int((point.x * 8).rounded()), y: Int((point.y * 8).rounded()))
                ownersByCell[cell, default: []].insert(seed.territory.id)
            }
        }
        var links: [Int: Set<Int>] = [:]
        func connect(_ a: Int, _ b: Int) {
            guard a != b else { return }
            links[a, default: []].insert(b)
            links[b, default: []].insert(a)
        }
        for ids in ownersByCell.values where ids.count > 1 {
            for a in ids { for b in ids { connect(a, b) } }
        }

        let ids = Dictionary(uniqueKeysWithValues: seeds.map { ($0.key, $0.territory.id) })
        let gates = era == .historical
            ? [("anadolu", "osmanli-rumeli"), ("osmanli-rumeli", "yunan"),
               ("osmanli-rumeli", "sirbistan"), ("osmanli-rumeli", "karadag"),
               ("osmanli-rumeli", "romanya"), ("osmanli-rumeli", "avusturya-macaristan"),
               ("anadolu", "rusya-avrupa"), ("anadolu", "bagdat"), ("anadolu", "suriye-levant"),
               ("suriye-levant", "hicaz"), ("suriye-levant", "misir"), ("suriye-levant", "bagdat"),
               ("misir", "trablusgarp-ana"), ("misir", "hicaz"), ("romanya", "rusya-avrupa")]
            : [("TUR", "GRC"), ("TUR", "BGR"), ("TUR", "GEO"), ("TUR", "CYP"), ("GBR", "FRA"),
               ("FRA", "DEU"), ("EGY", "SAU"), ("USA", "CUB"), ("JPN", "KOR")]
        for (a, b) in gates {
            if let from = ids[a], let to = ids[b] { connect(from, to) }
        }
        // Isolated islands have an abstract sea passage to the closest mapped territory.
        for seed in seeds where links[seed.territory.id, default: []].isEmpty {
            let close = seeds.filter { $0.territory.id != seed.territory.id }.min {
                distance($0.territory.center, seed.territory.center) < distance($1.territory.center, seed.territory.center)
            }
            if let close { connect(seed.territory.id, close.territory.id) }
        }
        return MilitaryTheater(era: era, territories: Dictionary(uniqueKeysWithValues: seeds.map {
            ($0.territory.id, $0.territory)
        }), links: links, provinceIDsByKey: ids)
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = abs(a.x - b.x)
        return hypot(min(dx, MapProjection.bounds.width - dx), a.y - b.y)
    }

    static func terrain(for key: String, center: CGPoint) -> MilitaryTerrain {
        if ["hicaz", "trablusgarp-ana", "SAU", "LBY", "OMN", "ARE"].contains(key) { return .desert }
        if ["CHE", "NPL", "AFG", "GEO", "afgan", "isvicre", "karadag"].contains(key) { return .mountains }
        if ["anadolu", "osmanli-rumeli", "TUR", "GRC", "yunan", "iran"].contains(key) || abs(center.y) > 240 {
            return .hills
        }
        return .plains
    }
}
