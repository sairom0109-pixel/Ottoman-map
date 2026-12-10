#if DEBUG
import AppKit
import CryptoKit
import Foundation
import Testing
@testable import OttomanMap

@MainActor
struct StateAIBalanceTests {
    private struct CountryTotals {
        var projects: [String: Int] = [:]
        var completions = 0
        var recruits = 0
        var reinforcements = 0
        var soldiersRestored = 0
        var negativeDays = 0
        var wars = 0
        var warDays = 0
        var longestWar = 0
        var peace = 0
        var declaredAtPlayer = 0
        var marches = 0
        var oscillations = 0
        var diplomacy = 0
    }

    private struct Run {
        let engine: MilitaryEngine
        let decisions: [String]
        let countries: [String]
        let timings: [String]
        let actions: [String]
        let wars: [String]
    }

    @Test func profilesUseTheDefaultOutside1877() {
        #expect(StateAI.Profile.forOwner("ottoman", era: .historical).building == .trade)
        #expect(StateAI.Profile.forOwner("russia", era: .historical).building == .production)
        #expect(StateAI.Profile.forOwner("austria-hungary", era: .historical).tradeThreshold == 8)
        #expect(StateAI.Profile.forOwner("serbia", era: .historical).defenseBonus == 10)
        #expect(StateAI.Profile.forOwner("swiss", era: .historical) == .standard)
        #expect(StateAI.Profile.forOwner("ottoman", era: .modern) == .standard)
        #expect(StateAI.Profile.forOwner("RUS", era: .modern) == .standard)
    }

    @Test func changingThePlayerClearsRolePlansWithoutResettingTheWorld() throws {
        var (engine, _, _) = try laboratory("tension")
        for _ in 1...5 { engine.advanceDay(aiPolicy: .economy, diplomacy: true, warAI: true, distributedAI: true) }
        let pair = CountryPair("russia", "serbia")
        try #require(engine.state.wars.contains(pair) && engine.relationRecord(pair).warPlan != nil)
        let gold = engine.state.treasuries["russia"]?.gold
        engine.switchPlayer(to: "russia")
        #expect(engine.aiMemory?["russia"] == nil && engine.aiMemory?["ottoman"] == nil)
        #expect(engine.relationRecord(pair).warPlan == nil && engine.state.wars.contains(pair))
        #expect(engine.state.treasuries["russia"]?.gold == gold)
        var actions: [StateAI.Action] = []
        engine.advanceDay(aiPolicy: .economy, diplomacy: true, warAI: true, distributedAI: true, trace: { actions.append($0) })
        #expect(actions.allSatisfy { $0.owner != "russia" })
        let fresh = MilitaryEngine(theater: engine.theater)
        #expect(fresh.state.day == 0 && fresh.aiMemory == nil && fresh.state.wars.isEmpty)
        #expect(fresh.relationRecord(pair).warPlan == nil)
    }

    @Test func anIdenticalClaimDoesNotPreferTheHumanTarget() throws {
        let (opening, _, _) = try laboratory("tension")
        var aiTarget = opening
        var humanTarget = opening
        humanTarget.switchPlayer(to: "serbia")
        let pair = CountryPair("russia", "serbia")
        for _ in 1...4 {
            aiTarget.advanceDay(aiPolicy: .economy, diplomacy: true, warAI: true, distributedAI: true)
            humanTarget.advanceDay(aiPolicy: .economy, diplomacy: true, warAI: true, distributedAI: true)
        }
        let plan = try #require(aiTarget.relationRecord(pair).warPlan)
        #expect(aiTarget.state.wars.contains(pair) && humanTarget.state.wars.contains(pair))
        #expect(humanTarget.relationRecord(pair).warPlan == plan)
        #expect(plan.openedDay == 4 && plan.province == 3 && plan.firstOrderDay == 4)
    }

    @Test func longStateAIBalance() async throws {
        guard let path = ProcessInfo.processInfo.environment["OTTOMAN_AI_BALANCE"], !path.isEmpty else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var theaters: [(MapScenario, MilitaryEngine)] = []
        for era in MapScenario.allCases {
            let scene = MapScene(size: CGSize(width: 1100, height: 680))
            scene.baselineUseBundledMapData()
            scene.restoreSession(.init(scenario: era, center: .zero, zoom: 1, selection: nil))
            scene.prepareMap()
            // Drain initial map loading before measuring any simulation work.
            for _ in 0..<2500 {
                if scene.baselineDetailFilesReady && scene.baselineSurface.baselineTileState.running == 0 { break }
                try await Task.sleep(nanoseconds: 8_000_000)
            }
            try #require(scene.baselineDetailFilesReady && scene.baselineSurface.baselineTileState.running == 0)
            var engine = try #require(scene.military.engine)
            let player = era == .historical ? "swiss" : "CHE"
            try #require(engine.state.treasuries[player] != nil)
            engine.switchPlayer(to: player)
            if era == .historical {
                let territory = try #require(engine.held(by: player).first)
                _ = engine.construct(.trade, in: territory.id)
                engine.commitRegionalPriority(.investment, province: territory.id, as: player)
                let army = try #require(engine.state.armies.values.first { $0.owner == player })
                if let target = engine.scoutTargets(for: army).first {
                    _ = engine.orderScout(army: army.id, target: target, campaign: nil)
                }
            }
            theaters.append((era, engine))
        }

        var countries: [String] = []
        var timings: [String] = []
        var actions: [String] = []
        var wars: [String] = []
        var verification: [String] = []
        var signatures: [String] = []
        for (era, opening) in theaters {
            try snapshot(opening).write(to: directory.appendingPathComponent("\(era.rawValue)-start.json"))
            let short = try simulate(opening, until: 180, name: "\(era.rawValue)-180")
            let long = try simulate(opening, until: 365, name: "\(era.rawValue)-365")
            #expect(short.decisions == Array(long.decisions.prefix(180)))
            let checkpoint = try simulate(opening, until: 120, name: "checkpoint")
            let save = try snapshot(checkpoint.engine)
            try save.write(to: directory.appendingPathComponent("\(era.rawValue)-day120.json"))
            let loaded = try GameSnapshot.decode(save)
            let restored = MilitaryEngine(theater: opening.theater, saved: loaded.military?[era])
            try #require(restored.restoredFromSave)
            let replay = try simulate(restored, until: 365, name: "replay")
            #expect(replay.decisions == Array(long.decisions.suffix(245)))
            signatures += zip(long.decisions.suffix(245), replay.decisions).enumerated().map { index, pair in
                "\(era.rawValue),\(index + 121),\(pair.0),\(pair.1)"
            }
            try snapshot(long.engine).write(to: directory.appendingPathComponent("\(era.rawValue)-day365.json"))
            verification.append("\(era.rawValue),\(opening.state.player),\(opening.state.treasuries.count),\(opening.state.owners.count),\(replay.decisions == Array(long.decisions.suffix(245)))")
            for run in [short, long] {
                countries += run.countries
                timings += run.timings
                actions += run.actions
                wars += run.wars
            }
        }
        for name in ["growth", "tension", "scarcity", "modern-breach"] {
            let (opening, end, subject) = try laboratory(name)
            try snapshot(opening).write(to: directory.appendingPathComponent("\(name)-start.json"))
            let run = try simulate(opening, until: end, name: name)
            countries += run.countries
            timings += run.timings
            actions += run.actions
            wars += run.wars
            let row = try #require(run.countries.first { $0.hasPrefix("\(name),\(subject),") })
            print("AI LAB \(row)")
            if name == "growth" { #expect(run.actions.contains { $0.contains(",serbia,building,") }) }
            if name == "tension" {
                let plan = try #require(run.engine.relationRecord(CountryPair("russia", "serbia")).warPlan)
                #expect(plan.objectiveDay != nil && plan.endedDay != nil)
            }
            if name == "scarcity" { #expect(!run.actions.contains { $0.contains(",serbia,") }) }
            if name == "modern-breach" {
                let plan = try #require(run.engine.relationRecord(CountryPair("RUS", "UKR")).warPlan)
                #expect(plan.objectiveDay != nil && plan.endedDay != nil)
            }
        }
        func write(_ name: String, _ header: String, _ rows: [String]) throws {
            try ([header] + rows).joined(separator: "\n").appending("\n")
                .write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try write("countries.csv", "run,owner,role,opening_gold,closing_gold,tax_started,trade_started,production_started,buildings_completed,recruits,reinforcement_orders,soldiers_restored,negative_days,wars,war_days,longest_war,peaces,declarations_at_player,marches,unchanged_front_oscillations,diplomatic_changes,last_evaluated,last_order", countries)
        try write("ticks.csv", "run,day,total_ns,economy_ns,diplomacy_ns,war_ns,economies_reviewed,notices,player_request", timings)
        try write("orders.csv", "run,day,owner,kind,detail,province", actions)
        try write("wars.csv", "run,day,first,second,event,initiator,objective,province,assessment", wars)
        try write("replays.csv", "scenario,player,countries,territories,replay_matches_every_day_121_365", verification)
        try write("replay-signatures.csv", "scenario,day,continuous_sha256,reloaded_sha256", signatures)
        print("AI BALANCE \(path) \(verification)")
    }

    private func laboratory(_ name: String) throws -> (MilitaryEngine, Int, String) {
        if name == "modern-breach" {
            let territories = ["TUR", "RUS", "UKR"].enumerated().map { index, owner in
                MilitaryTerritory(id: index + 1, name: owner, owner: owner, ownerName: owner,
                                  center: CGPoint(x: index * 8, y: 0), population: 3_000_000,
                                  income: 18, terrain: .plains, fort: 0, isCapital: true)
            }
            let theater = MilitaryTheater(era: .modern, territories: Dictionary(uniqueKeysWithValues: territories.map { ($0.id, $0) }),
                                          links: [2: [3], 3: [2]])
            var state = MilitaryEngine(theater: theater).state
            state.armies = state.armies.filter { $0.value.owner != "UKR" }
            let breach = RelationChange(id: "fixture-breach", day: 0, reason: .breached, change: -12)
            state.relations = [CountryPair("RUS", "UKR"): .init(score: -85, nextActionDay: 0, lastChange: breach)]
            return (MilitaryEngine(theater: theater, saved: state), 35, "RUS")
        }
        let provinces: [(String, Double, Bool)] = [("ottoman", 12, true), ("russia", 18, true),
            ("russia", 18, false), ("serbia", name == "scarcity" ? 0 : 9, true)]
        let territories = provinces.enumerated().map { index, item in
            MilitaryTerritory(id: index + 1, name: item.0, owner: item.0, ownerName: item.0,
                              center: CGPoint(x: index * 8, y: 0), population: 3_000_000, income: item.1,
                              terrain: .plains, fort: 0, isCapital: item.2)
        }
        let theater = MilitaryTheater(era: .historical,
                                      territories: Dictionary(uniqueKeysWithValues: territories.map { ($0.id, $0) }),
                                      links: [2: [3], 3: [2]])
        var state = MilitaryEngine(theater: theater).state
        if name == "tension" {
            state.owners[3] = "serbia"
            state.relations = [CountryPair("russia", "serbia"): .init(score: -72, nextActionDay: 0)]
        } else if name == "scarcity" {
            state.treasuries["serbia"]?.gold = 5
        }
        let engine = MilitaryEngine(theater: theater, saved: state)
        try #require(engine.restoredFromSave)
        return (engine, name == "tension" ? 35 : 28, name == "tension" ? "russia" : "serbia")
    }

    private func snapshot(_ engine: MilitaryEngine) throws -> Data {
        let era = engine.theater.era
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let date = try #require(calendar.date(from: DateComponents(year: era == .historical ? 1877 : 2026, month: 1, day: 1)))
        return try GameSnapshot(map: .init(scenario: era, center: .zero, zoom: 1, selection: nil),
                                turn: engine.state.day + 1, speed: 1, startDate: date,
                                military: [era: engine.state]).encoded()
    }

    private func simulate(_ opening: MilitaryEngine, until end: Int, name: String) throws -> Run {
        var engine = opening
        var totals: [String: CountryTotals] = [:]
        var decisions: [String] = [], timings: [String] = [], rows: [String] = [], wars: [String] = []
        var started: [CountryPair: Int] = [:]
        var routes: [Int: [Int]] = [:]
        for pair in opening.state.wars { started[pair] = opening.state.day }
        let player = opening.state.player
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for day in (opening.state.day + 1)...end {
            let previous = engine
            var actions: [StateAI.Action] = []
            var phase = StateAI.Timing(economy: 0, diplomacy: 0, war: 0)
            let start = DispatchTime.now().uptimeNanoseconds
            engine.advanceDay(aiPolicy: .economy, diplomacy: true, warAI: true, distributedAI: true,
                              trace: { actions.append($0) }, measureAI: { phase = $0 })
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            let notices = DispatchNotice.issued(between: previous, and: engine).count
            let request = engine.playerRequest?.id == previous.playerRequest?.id ? 0 : engine.playerRequest == nil ? 0 : 1
            let reviewed = engine.state.stateAI?.values.filter { $0.lastEvaluatedDay == day }.count ?? 0
            timings.append("\(name),\(day),\(elapsed),\(phase.economy),\(phase.diplomacy),\(phase.war),\(reviewed),\(notices + request),\(request)")
            for action in actions {
                switch action.kind {
                case .building: totals[action.owner, default: .init()].projects[action.detail, default: 0] += 1
                case .recruit: totals[action.owner, default: .init()].recruits += 1
                case .reinforce:
                    totals[action.owner, default: .init()].reinforcements += 1
                    totals[action.owner, default: .init()].soldiersRestored += Int(action.detail) ?? 0
                case .supplyHold: break
                case .march: totals[action.owner, default: .init()].marches += 1
                }
                rows.append("\(name),\(day),\(action.owner),\(action.kind.rawValue),\(action.detail),\(action.province)")
            }
            let current = engine.state
            for (owner, funds) in current.treasuries where funds.gold < 0 { totals[owner, default: .init()].negativeDays += 1 }
            for province in current.owners.keys {
                let levels = engine.buildingLevels(in: province)
                guard let owner = current.owners[province] else { continue }
                for (building, level) in levels {
                    totals[owner, default: .init()].completions += max(0, level - (previous.buildingLevels(in: province)[building] ?? 0))
                }
            }
            let frontChanged = current.owners != previous.state.owners
            for (id, army) in current.armies {
                if frontChanged { routes.removeValue(forKey: id) }
                guard let old = previous.state.armies[id], army.province != old.province else { continue }
                let moves = Array(((routes[id] ?? [old.province]) + [army.province]).suffix(4))
                routes[id] = moves
                if moves.count == 4 && moves[0] == moves[2] && moves[1] == moves[3] {
                    totals[army.owner, default: .init()].oscillations += 1
                }
            }
            for pair in current.wars {
                if started[pair] == nil { started[pair] = day }
                for owner in [pair.first, pair.second] {
                    totals[owner, default: .init()].warDays += 1
                    totals[owner, default: .init()].longestWar = max(totals[owner]?.longestWar ?? 0, day - (started[pair] ?? day) + 1)
                }
            }
            let orderedPairs = (current.relations ?? [:]).keys.sorted { ($0.first, $0.second) < ($1.first, $1.second) }
            for pair in orderedPairs {
                let relation = engine.relationRecord(pair)
                let earlier = previous.relationRecord(pair)
                let priorIDs = Set(earlier.recentChanges?.map(\.id) ?? [])
                let new = (relation.recentChanges ?? []).filter { $0.day == day && !priorIDs.contains($0.id) }
                for change in new {
                    if change.reason == .war || change.reason == .peace {
                        let plan = relation.warPlan
                        let event = change.reason == .war ? "war" : "peace"
                        wars.append("\(name),\(day),\(pair.first),\(pair.second),\(event),\(plan?.attacker ?? ""),\(plan?.objective.rawValue ?? ""),\(plan?.province ?? 0),\(plan?.assessment.rawValue ?? "")")
                        for owner in [pair.first, pair.second] {
                            if event == "war" { totals[owner, default: .init()].wars += 1 }
                            else { totals[owner, default: .init()].peace += 1 }
                        }
                        if event == "peace" { started.removeValue(forKey: pair) }
                        if event == "war", let attacker = plan?.attacker, attacker != player,
                           pair.first == player || pair.second == player {
                            totals[attacker, default: .init()].declaredAtPlayer += 1
                        }
                    } else {
                        for owner in [pair.first, pair.second] { totals[owner, default: .init()].diplomacy += 1 }
                    }
                }
                if relation.warPlan?.objectiveDay == day && earlier.warPlan?.objectiveDay != day, let plan = relation.warPlan {
                    wars.append("\(name),\(day),\(pair.first),\(pair.second),objective,\(plan.attacker),\(plan.objective.rawValue),\(plan.province),\(plan.assessment.rawValue)")
                }
            }

            // A canonical per-day signature covers decisions and state touched by the policies.
            var digest = SHA256()
            func add(_ text: String) { digest.update(data: Data(text.utf8)) }
            func encode<T: Encodable>(_ value: T) throws { digest.update(data: try encoder.encode(value)) }
            for action in actions { add("\(action.owner)|\(action.kind.rawValue)|\(action.detail)|\(action.province);") }
            try encode(current.treasuries)
            try encode(current.owners)
            try encode(current.armies)
            try encode(current.supplyCenters)
            try encode(current.intelligence)
            try encode(current.scouts)
            try encode(current.regionalCommitments)
            try encode(current.regionalAdvanceAfter)
            try encode(current.regionalOutcomes)
            try encode(current.stateAI)
            for pair in orderedPairs {
                add("\(pair.first)|\(pair.second);")
                try encode(engine.relationRecord(pair))
                add(current.wars.contains(pair) ? "war" : "peace")
            }
            for province in Set((current.buildings ?? [:]).keys).union((current.construction ?? [:]).keys).sorted() {
                add("\(province):")
                for building in EconomicBuilding.allCases {
                    try encode(current.buildings?[province]?[building])
                    try encode(current.construction?[province]?[building])
                }
            }
            decisions.append(digest.finalize().description)
        }
        let countries = engine.state.treasuries.keys.sorted().map { owner -> String in
            let total = totals[owner] ?? .init()
            let start = opening.state.treasuries[owner]?.gold ?? 0
            let end = engine.state.treasuries[owner]?.gold ?? 0
            let memory = engine.state.stateAI?[owner]
            let fields: [String] = [name, owner, owner == player ? "player" : "ai", String(start), String(end)]
            let counters: [Int] = [total.projects["tax"] ?? 0, total.projects["trade"] ?? 0, total.projects["production"] ?? 0,
                                   total.completions, total.recruits, total.reinforcements, total.soldiersRestored,
                                   total.negativeDays, total.wars, total.warDays, total.longestWar, total.peace,
                                   total.declaredAtPlayer, total.marches, total.oscillations, total.diplomacy,
                                   memory?.lastEvaluatedDay ?? 0, memory?.lastOrderDay ?? 0]
            return (fields + counters.map { String($0) }).joined(separator: ",")
        }
        return .init(engine: engine, decisions: decisions, countries: countries, timings: timings, actions: rows, wars: wars)
    }
}
#endif
