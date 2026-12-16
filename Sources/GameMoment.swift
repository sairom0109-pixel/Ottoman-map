import Foundation

/// Oyuncunun yaşadığı büyük anlar: savaşın başlaması, fetih ve barış.
/// Ekrandaki kısa gösteri (`GameMomentLayerView`), ses (`GameSounds`) ve haritadaki parıltı bundan beslenir.
struct GameMoment: Identifiable, Equatable {
    enum Kind: Equatable {
        case war, conquest, peace, triumph
        /// Altın ışıklı, defne çelenkli gösteri (fetih ve millî hedef).
        var glorious: Bool { self == .conquest || self == .triumph }
    }

    let id = UUID()
    let kind: Kind
    /// Üstteki küçük başlık: "SAVAŞ İLANI", "FETİH", "BARIŞ".
    let kicker: String
    let headline: String
    let detail: String
    /// Bayrağı gösterilecek karşı taraf (savaş ve barışta) ya da oyuncu (fetihte).
    let flagOwner: String?
    let era: MapScenario
    /// Fetihte haritada parlayacak şehir ve vilayetler.
    var cityIDs: [String] = []
    var provinces: [Int] = []
    /// Kısa sürede art arda gelen fetihlerin sayısı (2'den itibaren gösterilir).
    var streak = 1
    /// Oyuncu kendisi mi savaş ilan etti?
    var playerInitiated = false

    /// Fetih serisi için gün penceresi: bu kadar gün içindeki fetihler seriyi sürdürür.
    static let streakWindow = 10

    var duration: Double {
        switch kind {
        case .war: 3.6
        case .conquest: 3.4
        case .triumph: 3.6
        case .peace: 3.2
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    /// İki motor durumu arasındaki farktan oyuncuyu ilgilendiren anları sırayla çıkarır:
    /// önce savaş, sonra fetih, en son barış.
    static func between(_ previous: MilitaryEngine, and current: MilitaryEngine) -> [GameMoment] {
        let player = current.state.player
        guard previous.state.player == player else { return [] }
        let era = current.theater.era
        let changed = previous.state.wars.symmetricDifference(current.state.wars)
            .filter { $0.first == player || $0.second == player }
            .sorted { ($0.first, $0.second) < ($1.first, $1.second) }
        var wars: [GameMoment] = []
        var peaces: [GameMoment] = []
        for pair in changed {
            let other = pair.first == player ? pair.second : pair.first
            let name = current.ownerName(other)
            if current.state.wars.contains(pair) {
                let attacker = current.relationRecord(pair).warPlan?.attacker
                let ours = attacker == player
                wars.append(GameMoment(
                    kind: .war, kicker: "SAVAŞ İLANI",
                    headline: ours ? "\(name) üzerine sefer" : "\(name) savaş ilan etti",
                    detail: ours ? "Davullar çalındı. Ordular cepheye yürüyor."
                                 : "Sınırlar tehlikede. Orduları topla, cepheyi tut.",
                    flagOwner: other, era: era, playerInitiated: ours))
            } else {
                let until = current.relationRecord(pair).armisticeUntil
                peaces.append(GameMoment(
                    kind: .peace, kicker: "BARIŞ",
                    headline: "\(name) ile barış imzalandı",
                    detail: until.map { "Ateşkes \($0). günün sonuna kadar sürecek." } ?? "Ordular kışlalarına dönüyor.",
                    flagOwner: other, era: era))
            }
        }

        var conquests: [GameMoment] = []
        var cityNames: [String] = []
        var cityIDs: [String] = []
        if era == .historical {
            let keys = Set((current.state.cityOwners ?? [:]).keys).union((previous.state.cityOwners ?? [:]).keys)
            for id in keys.sorted() {
                guard let city = HistoricalCityAtlas.citiesByID[id],
                      current.cityOwner(id) == player, previous.cityOwner(id) != player else { continue }
                cityNames.append(city.name)
                cityIDs.append(id)
            }
        }
        var provinceIDs: [Int] = []
        var provinceNames: [String] = []
        for (province, owner) in current.state.owners.sorted(by: { $0.key < $1.key })
        where owner == player && previous.state.owners[province] != nil && previous.state.owners[province] != player {
            provinceIDs.append(province)
            provinceNames.append(current.territoryName(in: province) ?? "Vilayet")
        }
        if !cityNames.isEmpty || !provinceNames.isEmpty {
            let names = cityNames.isEmpty ? provinceNames : cityNames
            let headline = names.count == 1 ? "\(names[0]) fethedildi"
                : "\(names[0]) ve \(names.count - 1) \(cityNames.isEmpty ? "vilayet" : "şehir") daha fethedildi"
            let total: String
            if era == .historical {
                let count = HistoricalCityAtlas.citiesByID.keys.reduce(0) { $0 + (current.cityOwner($1) == player ? 1 : 0) }
                total = "Sancağımız surlarda. Artık \(count) şehir senin."
            } else {
                let count = current.state.owners.values.reduce(0) { $0 + ($1 == player ? 1 : 0) }
                total = "Sancağımız dalgalanıyor. Artık \(count) vilayet senin."
            }
            conquests.append(GameMoment(kind: .conquest, kicker: "FETİH", headline: headline, detail: total,
                                        flagOwner: player, era: era, cityIDs: cityIDs, provinces: provinceIDs))
        }
        return wars + conquests + peaces
    }
}
