import Foundation

// MARK: - Antlaşma maddeleri

/// Bir barış antlaşmasının bütün maddeleri. Tarihî örneklerden (Ayastefanos 1878, Berlin 1878, Paris 1856,
/// Frankfurt 1871) derlenen başlıklar: toprak devri, savaş tazminatı, tabiiyet (vasallık), ordunun terhisi,
/// ticaret ayrıcalığı (kapitülasyon benzeri gümrük payı), dostluk antlaşması ve ateşkes süresi.
struct PeaceTreaty: Codable, Equatable {
    /// Toprak: anahtar (şehir kimliği veya "p<vilayet>") → barıştan sonra sahibi.
    var land: [String: String] = [:]
    var indemnity: Indemnity?
    /// Tabi olacak taraf; metbuu karşı taraftır.
    var vassal: String?
    var disarmament: Disarmament?
    /// Gümrük ve ticaret gelirinden pay veren taraf (60 gün, gelirin %8'i).
    var tradeConcession: String?
    var friendship = false
    var truceDays = 12

    struct Indemnity: Codable, Equatable {
        var payer: String
        var total: Double
        /// 1 = peşin; aksi halde 7 günde bir taksit.
        var installments: Int
    }

    struct Disarmament: Codable, Equatable {
        var side: String
        /// Terhis edilecek alay oranı: 0,25 veya 0,5.
        var share: Double
    }

    static let truceChoices = [12, 30, 60, 120]
    static let installmentChoices = [1, 4, 8, 12]
    static let tradeDays = 60
    static let tradeShare = 0.08
    static let tributeShare = 0.12
}

/// Barıştan sonra süren yükümlülük: tazminat taksiti veya ticaret payı.
struct TreatyObligation: Codable, Equatable {
    enum Kind: String, Codable { case indemnity, trade }
    let kind: Kind
    let payer: String
    let recipient: String
    /// Tazminatta taksit tutarı; ticarette günlük gelir payı oranı.
    let amount: Double
    var remaining: Int
    let interval: Int
    var nextDay: Int
}

/// Masadaki bir toprak parçası.
struct NegotiationLand: Identifiable, Equatable {
    let id: String
    let name: String
    let region: String
    /// Savaştan önceki sahibi.
    let rightful: String
    let holder: String
    let value: Int
    let isSeat: Bool
    var occupied: Bool { rightful != holder }
}

/// Müzakere masasının durumu: savaş skoru, etkenler ve pazarlık konusu topraklar.
struct NegotiationTable {
    let player: String
    let other: String
    /// Oyuncunun gözünden savaş skoru: −100 (yenik) … +100 (galip).
    let score: Int
    let factors: [(title: String, value: Int)]
    /// Karşı tarafın barışa yatkınlığı (yorgunluk, hazine, cephe).
    let willingness: Int
    let willingnessReasons: [String]
    /// Bu savaşta el değiştirmiş topraklar.
    let occupied: [NegotiationLand]
    /// Karşı tarafın henüz işgal edilmemiş, talep edilebilecek sınır toprakları.
    let demandable: [NegotiationLand]
    /// Oyuncunun barışı satın almak için verebileceği sınır toprakları.
    let offerable: [NegotiationLand]
    let otherIncome: Double
    let playerIncome: Double
    let otherGold: Double
    let playerGold: Double

    var allLand: [NegotiationLand] { occupied + demandable + offerable }
}

/// Karşı tarafın bir teklife cevabı.
struct NegotiationVerdict {
    /// Pozitifse kabul eder.
    let margin: Int
    /// Karşı tarafın gözünden maddelerin ağırlığı (pozitif = karşı tarafın kaybı).
    let cost: Int
    let items: [(title: String, cost: Int)]
    var accepts: Bool { margin >= 0 }

    var mood: String {
        switch margin {
        case 15...: "Teklife sıcak bakıyor"
        case 0..<15: "Kabule yakın, ama pazarlık payı az"
        case -15..<0: "Kararsız; birkaç maddeyi hafifletmek gerekiyor"
        case -40 ..< -15: "Şartları ağır buluyor"
        default: "Şartları kesinlikle reddediyor"
        }
    }
}

extension MilitaryEngine {
    // MARK: Masa

    func negotiationIssue(with other: String, campaign: CampaignRun?) -> String? {
        let owner = state.player
        let pair = CountryPair(owner, other)
        guard owner != other, state.wars.contains(pair) else { return "Bu devletle savaşta değilsin." }
        if let issue = commandIssue(as: owner, campaign: campaign, settlingPeace: true) { return issue }
        let record = relationRecord(pair)
        if record.request != nil { return "Bu cephede yanıt bekleyen bir teklif var." }
        if record.nextActionDay > state.day { return "Elçi masadan kalktı. Yeni görüşme için \(record.nextActionDay). günü bekle." }
        return nil
    }

    func negotiationTable(with other: String) -> NegotiationTable {
        let player = state.player
        let lands = contestedLand(between: player, and: other)
        let occupied = lands.filter(\.occupied).sorted { ($0.holder, -$0.value, $0.name) < ($1.holder, -$1.value, $1.name) }
        let taken = Set(occupied.map(\.id))
        let demandable = borderLand(of: other, facing: player).filter { !taken.contains($0.id) }
        let offerable = borderLand(of: player, facing: other).filter { !taken.contains($0.id) }

        var factors: [(String, Int)] = []
        let gained = occupied.filter { $0.holder == player }.reduce(0) { $0 + $1.value }
        let lost = occupied.filter { $0.holder == other }.reduce(0) { $0 + $1.value }
        if gained > 0 { factors.append(("İşgal ettiğin topraklar", min(50, gained))) }
        if lost > 0 { factors.append(("Düşmanın işgalindeki toprakların", -min(50, lost))) }

        let ours = armyStrength(of: player), theirs = armyStrength(of: other)
        if ours + theirs > 0 {
            let balance = Int((Double(ours - theirs) / Double(max(ours, theirs, 1)) * 20).rounded())
            if balance != 0 { factors.append(("Ordu dengesi", balance)) }
        }
        if capitalHeld(of: other, by: player) { factors.append(("Düşman başkenti elinde", 25)) }
        if capitalHeld(of: player, by: other) { factors.append(("Başkentin düşman elinde", -25)) }
        if limitedGoal(as: player, against: other)?.achieved == true { factors.append(("Savaş hedefin tamamlandı", 15)) }
        if limitedGoal(as: other, against: player)?.achieved == true { factors.append(("Düşman hedefini tamamladı", -15)) }
        let score = max(-100, min(100, factors.reduce(0) { $0 + $1.1 }))

        // Karşı tarafın barışa yatkınlığı.
        var willingness = 4
        var reasons: [String] = []
        let pair = CountryPair(player, other)
        if let opened = relationRecord(pair).warPlan?.openedDay {
            let weariness = min(15, max(0, (state.day - opened) / 4))
            if weariness >= 3 {
                willingness += weariness
                reasons.append("\(state.day - opened) gündür süren savaş halkı yordu")
            }
        }
        let funds = (state.treasuries[other]?.gold ?? 0) - cashObligations(for: other, through: state.day + 7)
        if funds < max(10, -dailyBalance(for: other) * 7) {
            willingness += 10
            reasons.append("hazinesi sıkışık")
        }
        if negotiationReasons(as: other, against: player).0 != nil {
            willingness += 6
            reasons.append("cephede ilerleyemiyor")
        }
        if relationRecord(pair).warPlan?.attacker == other, score < 0 {
            willingness -= 8
            reasons.append("savaşı kendisi başlattı ve kazandığını düşünüyor")
        }

        let ledger = treasuryProjection().accounts
        return NegotiationTable(player: player, other: other, score: score, factors: factors,
                                willingness: willingness, willingnessReasons: reasons,
                                occupied: occupied, demandable: demandable, offerable: offerable,
                                otherIncome: max(1, ledger[other]?.centerShare ?? 1),
                                playerIncome: max(1, ledger[player]?.centerShare ?? 1),
                                otherGold: max(0, state.treasuries[other]?.gold ?? 0),
                                playerGold: max(0, state.treasuries[player]?.gold ?? 0))
    }

    /// Statüko: her toprak şu anki sahibinde kalır (uti possidetis).
    func statusQuoTreaty(_ table: NegotiationTable) -> PeaceTreaty {
        PeaceTreaty(land: Dictionary(uniqueKeysWithValues: table.occupied.map { ($0.id, $0.holder) }))
    }

    /// Beyaz barış: savaş öncesi sınırlar (işgal edilen her yer eski sahibine döner).
    func whitePeaceTreaty(_ table: NegotiationTable) -> PeaceTreaty {
        PeaceTreaty(land: Dictionary(uniqueKeysWithValues: table.occupied.map { ($0.id, $0.rightful) }))
    }

    // MARK: Değerlendirme

    /// Karşı tarafın teklifi tartması. Maddeler karşı tarafın kaybı olarak puanlanır;
    /// kabul için toplam, savaş skoru + barışa yatkınlıktan fazla olmamalı.
    func evaluate(_ treaty: PeaceTreaty, table: NegotiationTable) -> NegotiationVerdict {
        let player = table.player, other = table.other
        var items: [(String, Int)] = []
        for land in table.allLand {
            let after = treaty.land[land.id] ?? land.holder
            guard after != land.holder || land.occupied else { continue }
            var cost = 0
            if land.holder == other && after == player {
                cost = Int((Double(land.value) * (land.occupied ? 1.0 : 1.7)).rounded())
            } else if land.holder == player && after == other {
                cost = -Int((Double(land.value) * (land.rightful == other ? 1.0 : 0.8)).rounded())
            } else if land.holder == player && after == player && land.rightful == other {
                // İşgal edilmiş toprağı bırakmamak: karşı taraf için bir kayıp, ama zaten elinden çıkmış.
                cost = Int((Double(land.value) * 0.6).rounded())
            } else if land.holder == other && after == other && land.rightful == player {
                cost = -Int((Double(land.value) * 0.6).rounded())
            }
            if cost != 0 {
                let verb = after == player ? (land.holder == player ? "elinde kalır" : "sana geçer")
                    : (land.holder == other ? "onlarda kalır" : "onlara geçer")
                items.append(("\(land.name) \(verb)", cost))
            }
        }
        if let money = treaty.indemnity, money.total > 0 {
            let income = money.payer == other ? table.otherIncome : table.playerIncome
            let weight = Int((money.total / max(30, income * 12) * 10).rounded())
            let spread = money.installments > 1 ? 0.85 : 1
            let cost = Int((Double(weight) * spread).rounded())
            items.append(("Savaş tazminatı · \(Int(money.total)) altın", money.payer == other ? cost : -cost))
        }
        if let vassal = treaty.vassal {
            let size = held(by: vassal).count
            let cost = 40 + min(30, size * 3)
            items.append((vassal == other ? "Tabiiyet: metbuu sen olursun" : "Tabiiyet: onlara tabi olursun",
                          vassal == other ? cost : -cost))
        }
        if let cut = treaty.disarmament {
            let cost = cut.share >= 0.5 ? 20 : 9
            items.append(("Ordunun %\(Int(cut.share * 100)) terhisi", cut.side == other ? cost : -cost))
        }
        if let giver = treaty.tradeConcession {
            items.append(("Ticaret ayrıcalığı · \(PeaceTreaty.tradeDays) gün", giver == other ? 10 : -10))
        }
        if treaty.friendship {
            items.append(("Dostluk antlaşması", table.score > 30 ? 2 : -3))
        }
        if treaty.truceDays > 12 {
            // Uzun ateşkes yenik tarafın işine gelir.
            let weight = treaty.truceDays / 30
            items.append(("Ateşkes · \(treaty.truceDays) gün", table.score >= 0 ? -weight : weight))
        }
        let cost = items.reduce(0) { $0 + $1.1 }
        let margin = table.score + table.willingness - cost
        return NegotiationVerdict(margin: margin, cost: cost, items: items)
    }

    /// Karşı tarafın karşı teklifi: kendi gözünden kabul edilebilir en iyi antlaşma.
    func counterOffer(to proposal: PeaceTreaty, table: NegotiationTable) -> PeaceTreaty {
        let player = table.player, other = table.other
        var treaty = proposal
        // 1) Oyuncunun ağır taleplerini en pahalıdan başlayarak sil.
        func margin() -> Int { evaluate(treaty, table: table).margin }
        if margin() < 0 {
            if treaty.vassal == other { treaty.vassal = nil }
        }
        if margin() < 0, treaty.disarmament?.side == other { treaty.disarmament = nil }
        if margin() < 0, treaty.tradeConcession == other { treaty.tradeConcession = nil }
        while margin() < 0, var money = treaty.indemnity, money.payer == other, money.total > 0 {
            money.total = (money.total * 0.6 / 10).rounded(.down) * 10
            treaty.indemnity = money.total >= 10 ? money : nil
        }
        let claims = table.allLand.filter { (treaty.land[$0.id] ?? $0.holder) == player && $0.rightful == other }
            .sorted { ($0.occupied ? 1 : 0, -$0.value) < ($1.occupied ? 1 : 0, -$1.value) }
        for land in claims where margin() < 0 {
            treaty.land[land.id] = other
        }
        // 2) Karşı taraf üstünse kendi taleplerini ekler.
        if margin() > 25 {
            let gap = Double(margin() - 10)
            let indemnity = (gap / 10 * max(30, table.playerIncome * 12) / 10).rounded(.down) * 10
            let affordable = min(indemnity, table.playerGold + table.playerIncome * 30)
            if affordable >= 20, treaty.indemnity == nil {
                treaty.indemnity = .init(payer: player, total: affordable, installments: affordable > table.playerGold ? 8 : 1)
            }
        }
        if margin() > 60, table.score <= -60, treaty.vassal == nil, evaluateWith({ $0.vassal = player }, treaty, table) >= 5 {
            treaty.vassal = player
        }
        for land in table.offerable.sorted(by: { $0.value > $1.value }) where margin() > 18 {
            treaty.land[land.id] = other
        }
        if table.score < -20 { treaty.truceDays = max(treaty.truceDays, 12) }
        return treaty
    }

    private func evaluateWith(_ change: (inout PeaceTreaty) -> Void, _ treaty: PeaceTreaty, _ table: NegotiationTable) -> Int {
        var copy = treaty
        change(&copy)
        return evaluate(copy, table: table).margin
    }

    // MARK: İmza

    /// Antlaşmayı uygular: topraklar el değiştirir, savaş biter, tazminat ve diğer maddeler yürürlüğe girer.
    mutating func signTreaty(_ treaty: PeaceTreaty, with other: String, campaign: CampaignRun?) -> String {
        if let issue = negotiationIssue(with: other, campaign: campaign) { return issue }
        let player = state.player
        let table = negotiationTable(with: other)
        let known = Dictionary(uniqueKeysWithValues: table.allLand.map { ($0.id, $0) })
        var moved: [String] = []
        for (key, owner) in treaty.land.sorted(by: { $0.key < $1.key }) {
            guard let land = known[key], owner == player || owner == other, owner != land.holder else { continue }
            transferLand(key, to: owner)
            moved.append("\(land.name) → \(ownerName(owner))")
        }
        let pair = CountryPair(player, other)
        var record = relationRecord(pair)
        record.occupations = nil
        setRelation(record, for: pair)
        _ = setWar(with: other, declared: false, as: player, campaign: campaign)
        guard !state.wars.contains(pair) else { return "Antlaşma imzalanamadı." }

        record = relationRecord(pair)
        record.armisticeUntil = state.day + max(12, treaty.truceDays)
        setRelation(record, for: pair)

        var summary = ["\(ownerName(other)) ile barış antlaşması imzalandı."]
        if !moved.isEmpty { summary.append("Toprak devri: \(moved.joined(separator: ", ")).") }
        if let money = treaty.indemnity, money.total > 0, money.payer == player || money.payer == other {
            let recipient = money.payer == player ? other : player
            if money.installments <= 1 {
                _ = adjustGold(for: money.payer, by: -money.total, title: "Savaş tazminatı")
                _ = adjustGold(for: recipient, by: money.total, title: "Savaş tazminatı")
                summary.append("\(ownerName(money.payer)) \(Int(money.total)) altın tazminatı peşin ödedi.")
            } else {
                let part = (money.total / Double(money.installments) * 10).rounded() / 10
                addObligation(.init(kind: .indemnity, payer: money.payer, recipient: recipient, amount: part,
                                    remaining: money.installments, interval: 7, nextDay: state.day + 1))
                summary.append("Tazminat: \(money.installments) × \(Int(part)) altın, 7 günde bir.")
            }
        }
        if let vassal = treaty.vassal, vassal == player || vassal == other {
            let overlord = vassal == player ? other : player
            if state.vassals == nil { state.vassals = [:] }
            state.vassals?[vassal] = overlord
            summary.append("\(ownerName(vassal)) artık \(ownerName(overlord)) devletine tabi; gelirinin %\(Int(PeaceTreaty.tributeShare * 100))'si vergi olarak ödenir.")
        }
        if let cut = treaty.disarmament, cut.side == player || cut.side == other {
            let removed = disband(cut.side, share: cut.share)
            summary.append("\(ownerName(cut.side)) \(removed) alayı terhis etti.")
        }
        if let giver = treaty.tradeConcession, giver == player || giver == other {
            addObligation(.init(kind: .trade, payer: giver, recipient: giver == player ? other : player,
                                amount: PeaceTreaty.tradeShare, remaining: PeaceTreaty.tradeDays, interval: 1, nextDay: state.day + 1))
            summary.append("Ticaret ayrıcalığı \(PeaceTreaty.tradeDays) gün yürürlükte.")
        }
        if treaty.friendship {
            recordRelationChange(pair, id: "friendship:\(state.day)", reason: .peace, delta: 30)
            summary.append("Dostluk antlaşması ilişkileri ısıttı.")
        }
        summary.append("Ateşkes \(state.day + max(12, treaty.truceDays)). günün sonuna kadar geçerli.")
        return summary.joined(separator: " ")
    }

    /// Masadan kalkan elçi: bir hafta yeni görüşme yok.
    mutating func endNegotiation(with other: String, cooldown: Int = 7) {
        let pair = CountryPair(state.player, other)
        var record = relationRecord(pair)
        record.nextActionDay = max(record.nextActionDay, state.day + cooldown)
        setRelation(record, for: pair)
    }

    // MARK: Günlük yükümlülükler

    /// Her gün: tazminat taksitleri, ticaret payları ve tabi devletlerin vergisi.
    mutating func settleTreatyObligations(income: [String: Double]) {
        for (vassal, overlord) in (state.vassals ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard state.treasuries[vassal] != nil, state.treasuries[overlord] != nil, !held(by: vassal).isEmpty else {
                state.vassals?.removeValue(forKey: vassal)
                continue
            }
            let tribute = max(0, (income[vassal] ?? 0) * PeaceTreaty.tributeShare)
            guard tribute > 0.05 else { continue }
            _ = adjustGold(for: vassal, by: -tribute, title: "Metbuuya vergi")
            _ = adjustGold(for: overlord, by: tribute, title: "Tabi devletin vergisi")
        }
        var kept: [TreatyObligation] = []
        for var duty in state.treatyObligations ?? [] {
            guard state.treasuries[duty.payer] != nil, state.treasuries[duty.recipient] != nil else { continue }
            if duty.nextDay <= state.day {
                let amount = duty.kind == .trade ? max(0, (income[duty.payer] ?? 0) * duty.amount) : duty.amount
                let title = duty.kind == .trade ? "Ticaret ayrıcalığı payı" : "Savaş tazminatı taksiti"
                _ = adjustGold(for: duty.payer, by: -amount, title: title)
                _ = adjustGold(for: duty.recipient, by: amount, title: title)
                duty.remaining -= 1
                duty.nextDay = state.day + duty.interval
            }
            if duty.remaining > 0 { kept.append(duty) }
        }
        state.treatyObligations = kept.isEmpty ? nil : kept
    }

    func overlord(of owner: String) -> String? { state.vassals?[owner] }

    // MARK: Yardımcılar

    private mutating func addObligation(_ duty: TreatyObligation) {
        state.treatyObligations = (state.treatyObligations ?? []) + [duty]
    }

    /// Bu savaşta el değiştirmiş topraklar: kayıtlı işgaller ve senaryo başındaki sahibi karşı taraf olan yerler.
    private func contestedLand(between player: String, and other: String) -> [NegotiationLand] {
        let pair = CountryPair(player, other)
        let recorded = relationRecord(pair).occupations ?? [:]
        var result: [String: NegotiationLand] = [:]
        if theater.era == .historical {
            for area in theater.territories.values {
                for city in theater.cities(in: area.id) {
                    guard let holder = cityOwner(city.id), holder == player || holder == other else { continue }
                    let rightful = recorded[city.id] ?? (area.owner == player || area.owner == other ? area.owner : holder)
                    guard rightful != holder, rightful == player || rightful == other else { continue }
                    result[city.id] = land(city: city, in: area, holder: holder, rightful: rightful)
                }
            }
        } else {
            for area in theater.territories.values {
                guard let holder = state.owners[area.id], holder == player || holder == other else { continue }
                let rightful = recorded["p\(area.id)"] ?? area.owner
                guard rightful != holder, rightful == player || rightful == other else { continue }
                result["p\(area.id)"] = land(province: area, holder: holder, rightful: rightful)
            }
        }
        return Array(result.values)
    }

    /// Bir tarafın öbür tarafa komşu (veya komşu vilayetteki) toprakları; değeri yüksekten düşüğe, en çok 10.
    private func borderLand(of owner: String, facing rival: String) -> [NegotiationLand] {
        let rivalLand = Set(state.owners.filter { $0.value == rival }.map(\.key))
        let rivalCities = Set(theater.era == .historical
            ? theater.territories.keys.flatMap { theater.cities(in: $0) }.filter { cityOwner($0.id) == rival }.map { theater.province(forCity: $0.id) ?? -1 }
            : [])
        let near = rivalLand.union(rivalCities)
        var lands: [NegotiationLand] = []
        for area in theater.territories.values.sorted(by: { $0.id < $1.id }) {
            let links = Set(theater.links[area.id] ?? [])
            guard links.contains(where: near.contains) || near.contains(area.id) else { continue }
            if theater.era == .historical {
                for city in theater.cities(in: area.id) where cityOwner(city.id) == owner {
                    lands.append(land(city: city, in: area, holder: owner, rightful: owner))
                }
            } else if state.owners[area.id] == owner, !area.isCapital {
                lands.append(land(province: area, holder: owner, rightful: owner))
            }
        }
        // Cepheye en yakın olanlar önce: rakibin elindeki en yakın şehre/vilayete uzaklık.
        var front = near.compactMap { theater.territories[$0]?.center }
        if theater.era == .historical {
            front += HistoricalCityAtlas.citiesByID.values.filter { cityOwner($0.id) == rival }.map(\.selectionPoint)
        }
        func point(_ land: NegotiationLand) -> CGPoint? {
            if let city = HistoricalCityAtlas.citiesByID[land.id] { return city.selectionPoint }
            return Int(land.id.dropFirst()).flatMap { theater.territories[$0]?.center }
        }
        func distance(_ land: NegotiationLand) -> CGFloat {
            guard let at = point(land) else { return .greatestFiniteMagnitude }
            return front.reduce(.greatestFiniteMagnitude) { min($0, hypot($1.x - at.x, $1.y - at.y)) }
        }
        let ranked = lands.map { ($0, distance($0)) }.sorted { ($0.1, $0.0.name) < ($1.1, $1.0.name) }
        return Array(ranked.prefix(10).map(\.0))
    }

    private func land(city: HistoricalCityAtlas.City, in area: MilitaryTerritory, holder: String, rightful: String) -> NegotiationLand {
        let cities = max(1, theater.cities(in: area.id).count)
        let seat = theater.defaultCity(in: area.id) == city.id
        var value = 3 + min(12, area.population / cities / 150_000)
        if seat { value += 3 }
        if seat && area.isCapital { value += 12 }
        return NegotiationLand(id: city.id, name: city.name, region: territoryName(in: area.id) ?? area.name,
                               rightful: rightful, holder: holder, value: value, isSeat: seat)
    }

    private func land(province area: MilitaryTerritory, holder: String, rightful: String) -> NegotiationLand {
        let value = min(30, 5 + area.population / 1_000_000) + (area.isCapital ? 15 : 0)
        return NegotiationLand(id: "p\(area.id)", name: territoryName(in: area.id) ?? area.name, region: area.name,
                               rightful: rightful, holder: holder, value: value, isSeat: area.isCapital)
    }

    private mutating func transferLand(_ key: String, to owner: String) {
        if key.hasPrefix("p"), let province = Int(key.dropFirst()) {
            state.owners[province] = owner
            state.sieges.removeValue(forKey: province)
            return
        }
        guard let province = theater.province(forCity: key) else { return }
        if state.cityOwners == nil { state.cityOwners = [:] }
        state.cityOwners?[key] = owner
        state.citySieges?.removeValue(forKey: key)
        state.cityFortProjects?.removeValue(forKey: key)
        state.cityConstruction?.removeValue(forKey: key)
        if fullyControls(province, as: owner) {
            state.owners[province] = owner
            for member in theater.cities(in: province) { state.cityOwners?.removeValue(forKey: member.id) }
        } else if state.owners[province] == owner {
            state.cityOwners?.removeValue(forKey: key)
        }
    }

    /// Bir tarafın alaylarının belli oranını (en zayıflardan başlayarak) terhis eder.
    private mutating func disband(_ owner: String, share: Double) -> Int {
        let regiments = state.armies.values.filter { $0.owner == owner }
            .flatMap { army in army.regiments.indices.map { (army.id, $0, army.regiments[$0].strength) } }
            .sorted { ($0.2, $0.0, $0.1) < ($1.2, $1.0, $1.1) }
        let count = Int((Double(regiments.count) * share).rounded(.down))
        let removal = Dictionary(grouping: regiments.prefix(count), by: \.0).mapValues { Set($0.map(\.1)) }
        for (id, slots) in removal {
            guard var army = state.armies[id] else { continue }
            army.regiments = army.regiments.enumerated().filter { !slots.contains($0.offset) }.map(\.element)
            if army.regiments.isEmpty { state.armies.removeValue(forKey: id) } else { state.armies[id] = army }
        }
        return count
    }

    private func armyStrength(of owner: String) -> Int {
        state.armies.values.reduce(0) { $0 + ($1.owner == owner ? $1.strength : 0) }
    }

    private func capitalHeld(of owner: String, by holder: String) -> Bool {
        theater.territories.values.contains { area in
            guard area.isCapital, area.owner == owner else { return false }
            if theater.era == .historical, let seat = theater.defaultCity(in: area.id) { return cityOwner(seat) == holder }
            return state.owners[area.id] == holder
        }
    }

    /// İşgal kaydı: savaşta el değiştiren toprağın savaştan önceki sahibini saklar.
    mutating func recordOccupation(_ key: String, from holder: String, by attacker: String) {
        guard holder != attacker else { return }
        let pair = CountryPair(holder, attacker)
        guard state.wars.contains(pair) else { return }
        var record = relationRecord(pair)
        var occupations = record.occupations ?? [:]
        if let original = occupations[key] {
            if original == attacker { occupations.removeValue(forKey: key) }
        } else {
            occupations[key] = holder
        }
        record.occupations = occupations.isEmpty ? nil : occupations
        setRelation(record, for: pair)
    }
}
