import Foundation

struct ArmySupply {
    let source: Int?
    let route: [Int]
    let demand: Double
    let received: Double
    let stock: Double

    var deficit: Double { max(0, demand - received) }
    var coverage: Double { demand > 0 ? min(1, (received + stock) / demand) : 1 }
    var remainingDays: Double? { deficit > 0.000001 ? stock / deficit : nil }
    var supportsAdvance: Bool { coverage >= 0.75 && (remainingDays ?? .infinity) >= 2 }
    var dailyChange: Double { received - demand }
}

extension MilitaryArmy {
    // One ration unit feeds one hundred soldiers for a day.
    var supplyDemand: Double { Double(strength) / 100 }
}

extension MilitaryEngine {
    private func supplyTree(owner: String, source: Int?, excluding excluded: Int? = nil) -> [Int: Int] {
        var parent: [Int: Int] = [:]
        if let source, source != excluded, state.owners[source] == owner {
            parent[source] = source
            var queue = [source]
            var index = 0
            while index < queue.count {
                let from = queue[index]
                index += 1
                for next in (theater.links[from] ?? []).sorted() where next != excluded && parent[next] == nil && state.owners[next] == owner {
                    parent[next] = from
                    queue.append(next)
                }
            }
        }
        return parent
    }

    // The last delivery may cross a front. An enemy province can never relay it.
    private func deliveryEnd(at province: Int, owner: String, parent: [Int: Int]) -> Int? {
        if parent[province] != nil { return province }
        guard let holder = state.owners[province], hostile(owner, holder) else { return nil }
        return (theater.links[province] ?? []).filter { parent[$0] != nil }.min()
    }

    func criticalProvinces(for army: MilitaryArmy, report: ArmySupply) -> [Int] {
        report.route.dropFirst().dropLast().filter { province in
            let parent = supplyTree(owner: army.owner, source: report.source, excluding: province)
            return deliveryEnd(at: army.province, owner: army.owner, parent: parent) == nil
        }
    }

    /// Opening positions and reserves are held fixed throughout this allocation.
    /// An arrival preview relocates exactly one existing army in the same calculation.
    func supply(for owner: String, moving armyID: Int? = nil, to destination: Int? = nil) -> [Int: ArmySupply] {
        guard theater.era == .historical else { return [:] }
        let armies = state.armies.values.filter { $0.owner == owner }.sorted { $0.id < $1.id }
        guard !armies.isEmpty else { return [:] }
        let source = state.supplyCenters?[owner]
        let parent = supplyTree(owner: owner, source: source)
        var routes: [Int: [Int]] = [:]
        var dailyRequests: [Int: Double] = [:]
        var requests: [Int: Double] = [:]
        var totalDemand = 0.0
        var totalRefill = 0.0
        for army in armies {
            let province = army.id == armyID ? destination ?? army.province : army.province
            guard var node = deliveryEnd(at: province, owner: owner, parent: parent) else { continue }
            let frontline = node != province
            var path = frontline ? [province, node] : [node]
            while let previous = parent[node], previous != node {
                path.append(previous)
                node = previous
            }
            routes[army.id] = path.reversed()
            let need = army.supplyDemand
            let daily = frontline ? need / 2 : need
            dailyRequests[army.id] = daily
            let refill = frontline ? 0 : min(need / 2, max(0, 5 * need - (army.supplyStock ?? 0)))
            requests[army.id] = refill
            totalDemand += daily
            totalRefill += refill
        }
        let capacity = source.flatMap { theater.territories[$0] }.map { max(20, 4 * $0.income) } ?? 0
        let ration = totalDemand > 0 ? min(1, capacity / totalDemand) : 0
        let refillShare = totalRefill > 0 ? min(1, max(0, capacity - totalDemand) / totalRefill) : 0
        var reports: [Int: ArmySupply] = [:]
        for army in armies {
            let need = army.supplyDemand
            let delivery = (dailyRequests[army.id] ?? 0) * ration + (requests[army.id] ?? 0) * refillShare
            reports[army.id] = ArmySupply(source: source, route: routes[army.id] ?? [], demand: need,
                                          received: delivery, stock: min(5 * need, army.supplyStock ?? 0))
        }
        return reports
    }
}
