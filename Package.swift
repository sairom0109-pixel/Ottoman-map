// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OttomanMap",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "OttomanMap", targets: ["OttomanMap"])],
    targets: [
        .executableTarget(
            name: "OttomanMap",
            path: ".",
            exclude: ["generate_map_data.mjs", "generate_historical_geography.swift",
                      "generate_historical_cities.swift", "historical_city_centers_1877.json", "land_1877.json",
                      "map_preview.html", "Screenshot 2026-11-25 at 20.19.11.png", "Tests", "GraphicsBaseline"],
            sources: ["Sources"],
            resources: [.copy("map_data.json"), .copy("map_data_medium.json"),
                        .copy("map_data_high.json"), .copy("map_data_coast.json"), .copy("scenario_1877.json"),
                        .copy("economy_2026.json"), .copy("historical_geography_1877.json"),
                        .copy("historical_shapes_1877.json"), .copy("historical_city_regions_1877.json"), .copy("modern_city_regions_2026.json"), .copy("menu_cover.jpg"), .copy("military_capitals.json"),
                        .copy("military_flag_codes.json"), .copy("campaigns.json"), .copy("country_relations.json"),
                        .copy("firman_paper.png"), .copy("ai_profiles_1877.json"), .copy("ai_ambitions_1877.json"), .copy("reforms_1877.json"),
                        .copy("events.json"), .copy("national_goals.json"), .copy("rivers_1877.json"), .copy("scenery_1877.json"), .copy("Relief"), .copy("Fonts"), .copy("Portraits"), .copy("ocean_depth.jpg")]
        ),
        .testTarget(name: "CampaignTests", dependencies: ["OttomanMap"], path: "Tests")
    ]
)
