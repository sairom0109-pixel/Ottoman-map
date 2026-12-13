import Foundation
import CoreGraphics

struct HistoricalAtlas: Decodable {
    private let regions: [Area]
    private let groups: [Group]

    var displayedRegions: [Area] {
        let byID = Dictionary(uniqueKeysWithValues: regions.map { ($0.id, $0) })
        let groupedIDs = Set(groups.flatMap(\.members))
        return groups.map { group in
            var area = group.area
            let capital = area.capital
            var names = Set<String>()
            area.cities = group.members.compactMap { byID[$0] }.flatMap(\.cities).filter {
                names.insert($0.name).inserted
            }.map { city in
                city.name == capital ? city : City(name: city.name, coordinate: city.coordinate, zoom: max(7, city.zoom))
            }
            return area
        } + regions.filter { !groupedIDs.contains($0.id) }
    }

    private struct Group: Decodable {
        let area: Area
        let members: [String]
    }

    struct Area: Decodable {
        let id: String
        let name: String
        let power: String
        let capital: String
        let center: [Double]
        let boundary: Bool
        let status: String?
        var cities: [City]
    }

    struct City: Decodable {
        let name: String
        let coordinate: [Double]
        let zoom: CGFloat
    }

    struct Geometry: Decodable {
        let terrain: [[[[Double]]]]
        let shoreline: [[[Double]]]
        let internalLines: [[[Double]]]?
        let regions: [String: [[[Double]]]]
    }

    static func path(_ rings: [[[Double]]]) -> CGPath {
        let path = CGMutablePath()
        for ring in rings {
            path.addLines(between: ring.map { MapProjection.point(longitude: $0[0], latitude: $0[1]) })
            path.closeSubpath()
        }
        return path.copy() ?? path
    }
}

struct HistoricalCityAtlas: Decodable {
    struct City: Decodable, Identifiable {
        let id: String
        let name: String
        let province: String
        let center: [Double]
        let selection: [Double]
        let zoom: CGFloat
        let source: String
        let member: String?
        let method: String
        let terrain: MilitaryTerrain?
        let glacial: Bool?
        let rings: [[[Double]]]

        var selectionPoint: CGPoint {
            MapProjection.point(longitude: selection[0], latitude: selection[1])
        }
    }

    static let bundled: Self? = {
        guard let url = Bundle.module.url(forResource: "historical_city_regions_1877", withExtension: "json") else { return nil }
        return try? JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }()
    static let citiesByID = Dictionary(uniqueKeysWithValues: (bundled?.cities ?? []).map { ($0.id, $0) })
    static let citiesByProvince = Dictionary(grouping: (bundled?.cities ?? []).sorted { $0.id < $1.id }, by: \.province)

    let sources: [String: String]
    let cities: [City]
    let internalLinesByProvince: [String: [[[Double]]]]
    // Her iç çizginin ayırdığı iki şehir, aynı sırayla.
    let lineCitiesByProvince: [String: [[String]]]

    var internalLines: [[[Double]]] { internalLinesByProvince.keys.sorted().flatMap { internalLinesByProvince[$0] ?? [] } }
}
