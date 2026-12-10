import Foundation

struct AdministrativeBoundaries: Decodable {
    let type: String
    let features: [Feature]

    struct Feature: Decodable {
        let properties: Properties?
        let geometry: Geometry?
    }

    struct Properties: Decodable {
        let name: String?
        let name_en: String?
        let name_tr: String?
        let shapeName: String?
        let longitude: Double?
        let latitude: Double?
        let label_x: Double?
        let label_y: Double?

        var displayName: String? { name_tr ?? name ?? shapeName ?? name_en }
        var labelCoordinate: [Double]? {
            guard let x = label_x ?? longitude, let y = label_y ?? latitude,
                  x.isFinite, y.isFinite, abs(x) <= 180, abs(y) <= 90 else { return nil }
            return [x, y]
        }
    }

    struct Geometry: Decodable {
        let polygons: [[[[Double]]]]
        private enum CodingKeys: CodingKey { case type, coordinates }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try container.decode(String.self, forKey: .type) {
            case "Polygon":
                polygons = [try container.decode([[[Double]]].self, forKey: .coordinates)]
            case "MultiPolygon":
                polygons = try container.decode([[[[Double]]]].self, forKey: .coordinates)
            default:
                polygons = []
            }
        }
    }
}

// Natural Earth Admin 1 boundary lines contain interior linework without polygon coastlines.
struct AdministrativeLinework: Decodable {
    let type: String
    let features: [Feature]

    struct Feature: Decodable {
        let geometry: Geometry?
    }

    struct Geometry: Decodable {
        let lines: [[[Double]]]
        private enum CodingKeys: CodingKey { case type, coordinates }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            switch try values.decode(String.self, forKey: .type) {
            case "LineString":
                lines = [try values.decode([[Double]].self, forKey: .coordinates)]
            case "MultiLineString":
                lines = try values.decode([[[Double]]].self, forKey: .coordinates)
            default:
                lines = []
            }
        }
    }
}
