import Foundation

struct TreasuryDayReport: Codable, Equatable {
    struct Movement: Codable, Equatable {
        let title: String
        var gold: Double
    }

    let day: Int
    let owner: String
    let opening: Double
    var movements: [Movement]
    var closing: Double

    var reconciles: Bool {
        opening.isFinite && closing.isFinite && movements.allSatisfy { $0.gold.isFinite }
            && abs(movements.reduce(opening) { $0 + $1.gold } - closing) < 0.00001
    }

    struct Presentation {
        let opening: Double
        let movements: [Movement]
        let closing: Double
        var change: Double { closing - opening }
    }

    var presentation: Presentation {
        func cents(_ gold: Double) -> Int { Int((gold * 100).rounded()) }
        let first = cents(opening)
        let last = cents(closing)
        let parts = movements.map { cents($0.gold) }
        let rounding = last - first - parts.reduce(0, +)
        var rows = zip(movements, parts).map { Movement(title: $0.title, gold: Double($1) / 100) }
        if rounding != 0 {
            rows.append(.init(title: "Gösterim yuvarlama farkı", gold: Double(rounding) / 100))
        }
        return .init(opening: Double(first) / 100, movements: rows, closing: Double(last) / 100)
    }

    struct Pending: Codable {
        let owner: String
        let opening: Double
        var movements: [Movement] = []

        mutating func add(_ gold: Double, title: String) {
            if let index = movements.firstIndex(where: { $0.title == title }) {
                movements[index].gold += gold
            } else if movements.count < 63 {
                movements.append(.init(title: title, gold: gold))
            } else if let index = movements.firstIndex(where: { $0.title == "Diğer tek seferlik işlemler" }) {
                movements[index].gold += gold
            } else {
                movements.append(.init(title: "Diğer tek seferlik işlemler", gold: gold))
            }
        }
    }
}

extension TreasuryDay {
    func cashMovements() -> [TreasuryDayReport.Movement] {
        [
            .init(title: "Yerel üretimden merkez payı", gold: centerShare),
            .init(title: "Gümrük", gold: customs),
            .init(title: "Ticaret ortağına pay", gold: -partnerSharePaid),
            .init(title: "Ticaret ortağından pay", gold: partnerShareReceived),
            .init(title: "Ordu bakımı", gold: -upkeep),
            .init(title: "Borç anaparası", gold: -principal),
            .init(title: "Vade faizi", gold: -interest),
            .init(title: "Rezervden karşılanan ödeme", gold: reserveUsed),
            .init(title: "Barış tazminatı", gold: indemnity),
            .init(title: "Hazine sınırı düzeltmesi", gold: limitAdjustment),
        ].filter { $0.gold != 0 } + regionalMovements
    }
}
