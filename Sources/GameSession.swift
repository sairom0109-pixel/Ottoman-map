import Foundation
import Combine

struct MapSessionState: Codable {
    let scenario: MapScenario
    let center: CGPoint
    let zoom: CGFloat
    let selection: CGPoint?
    let selectedArmy: Int?
    let selectedCityID: String?

    init(scenario: MapScenario, center: CGPoint, zoom: CGFloat, selection: CGPoint?, selectedArmy: Int? = nil, selectedCityID: String? = nil) {
        self.scenario = scenario
        self.center = center
        self.zoom = zoom
        self.selection = selection
        self.selectedArmy = selectedArmy
        self.selectedCityID = selectedCityID
    }

    var isValid: Bool {
        center.x.isFinite && center.y.isFinite && (1...192).contains(zoom)
            && (selectedCityID.map { scenario == .historical && !$0.isEmpty && $0.count <= 64 } ?? true)
            && (selectedArmy.map { $0 > 0 } ?? true)
            && (selection.map { $0.x.isFinite && $0.y.isFinite } ?? true)
    }
}

struct GameSnapshot: Codable {
    static let maximumBytes = 4 * 1024 * 1024
    let version: Int
    let map: MapSessionState
    let turn: Int
    let speed: Int
    let startDate: Date
    let military: [MapScenario: MilitaryState]?
    let confirmedEras: Set<MapScenario>?
    let campaign: CampaignProgress?
    let continuedCampaignID: String?
    let dispatches: [MapScenario: [DispatchNotice]]?
    let dayProgress: Double?

    init(map: MapSessionState, turn: Int, speed: Int, startDate: Date, military: [MapScenario: MilitaryState]? = nil,
         confirmedEras: Set<MapScenario>? = nil, campaign: CampaignProgress? = nil, continuedCampaignID: String? = nil,
         dispatches: [MapScenario: [DispatchNotice]]? = nil, dayProgress: Double? = nil) {
        version = 1
        self.map = map
        self.turn = turn
        self.speed = speed
        self.startDate = startDate
        self.military = military
        self.confirmedEras = confirmedEras
        self.campaign = campaign
        self.continuedCampaignID = continuedCampaignID
        self.dispatches = dispatches
        self.dayProgress = dayProgress
    }

    func continuingAfterCampaign() -> Self? {
        guard let campaign, campaign.outcome != nil, var states = military, var state = states[map.scenario],
              state.finance.map({ $0.campaignID == campaign.id && $0.owner == state.player }) ?? true else { return nil }
        if let definition = try? CampaignDefinition.load(id: campaign.id), state.day <= definition.deadlineDay {
            for other in definition.pledgedPartners(in: campaign).sorted()
            where other != state.player && state.treasuries[other] != nil {
                let pair = CountryPair(state.player, other)
                var record = state.relations?[pair] ?? CountryRelation(
                    score: CountryRelationBaselines.score(for: pair, in: map.scenario), nextActionDay: 0)
                record.campaignTruceUntil = definition.deadlineDay
                if state.relations == nil { state.relations = [:] }
                state.relations?[pair] = record
            }
        }
        states[map.scenario] = state
        return GameSnapshot(map: map, turn: turn, speed: speed, startDate: startDate, military: states,
                            confirmedEras: (confirmedEras ?? []).union([map.scenario]), continuedCampaignID: campaign.id,
                            dispatches: dispatches, dayProgress: dayProgress)
    }

    static func decode(_ data: Data) throws -> GameSnapshot {
        guard data.count <= maximumBytes else { throw CocoaError(.fileReadCorruptFile) }
        let snapshot = try JSONDecoder().decode(Self.self, from: data)
        guard snapshot.version == 1, snapshot.map.isValid,
              (1...1_000_000).contains(snapshot.turn), (1...3).contains(snapshot.speed),
              snapshot.startDate.timeIntervalSinceReferenceDate.isFinite,
              snapshot.dayProgress.map({ (0...1).contains($0) }) ?? true,
              snapshot.campaign == nil || snapshot.continuedCampaignID == nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let campaignID = snapshot.campaign?.id ?? snapshot.continuedCampaignID
        for (era, state) in snapshot.military ?? [:] {
            if let finance = state.finance {
                guard era == .historical, finance.campaignID == campaignID, finance.owner == state.player else {
                    throw CocoaError(.fileReadCorruptFile)
                }
            }
        }
        return snapshot
    }

    func encoded() throws -> Data {
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.maximumBytes else { throw CocoaError(.fileWriteOutOfSpace) }
        return data
    }
}

struct GameSaves {
    private let defaults: UserDefaults
    private let saveKey = "OttomanMap.savedGame.v1"
    private let recentKey = "OttomanMap.lastSession.v1"

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var saved: GameSnapshot? { read(saveKey) }
    var recent: GameSnapshot? { read(recentKey) }

    func campaignSession(_ id: String) -> GameSnapshot? {
        [read("\(recentKey).\(id)"), read("\(saveKey).\(id)"), recent, saved]
            .compactMap { $0 }.first { campaignID($0) == id }
    }

    func save(_ snapshot: GameSnapshot) throws {
        if let id = campaignID(snapshot) {
            try write(snapshot, to: "\(saveKey).\(id)")
            try write(snapshot, to: "\(recentKey).\(id)")
        } else {
            try write(snapshot, to: saveKey)
        }
    }

    func remember(_ snapshot: GameSnapshot) {
        try? write(snapshot, to: recentKey)
        if let id = campaignID(snapshot) { try? write(snapshot, to: "\(recentKey).\(id)") }
    }

    private func campaignID(_ snapshot: GameSnapshot) -> String? {
        snapshot.campaign?.id ?? snapshot.continuedCampaignID
    }

    private func read(_ key: String) -> GameSnapshot? {
        defaults.data(forKey: key).flatMap { try? GameSnapshot.decode($0) }
    }

    private func write(_ snapshot: GameSnapshot, to key: String) throws {
        defaults.set(try snapshot.encoded(), forKey: key)
    }
}

final class StrategyClock: ObservableObject {
    @Published private(set) var scenario: MapScenario
    @Published var playing = false
    @Published private(set) var speed: Int
    @Published private(set) var turn: Int
    private(set) var startDate: Date
    private var dayElapsed: TimeInterval = 0
    let secondsPerDay: TimeInterval
    var dayProgress: Double { dayElapsed / secondsPerDay }
    var onDay: (() -> Void)?
    var canAdvance: (() -> Bool)?
    var resolveDay: ((@escaping () -> Bool, @escaping (Bool) -> Void) -> Void)?
    private var resolvingDay = false
    private var scenarioRevision = 0

    init(snapshot: GameSnapshot? = nil, scenario startingScenario: MapScenario = .modern, secondsPerDay: TimeInterval = 2) {
        let initialScenario = snapshot?.map.scenario ?? startingScenario
        scenario = initialScenario
        speed = snapshot?.speed ?? 1
        turn = snapshot?.turn ?? 1
        startDate = snapshot?.startDate ?? initialScenario.startDate(calendar: Calendar(identifier: .gregorian))
        self.secondsPerDay = secondsPerDay
        dayElapsed = (snapshot?.dayProgress ?? 0) * secondsPerDay
    }

    func switchTo(_ option: MapScenario, turn: Int = 1) {
        startDate = option.startDate(calendar: Calendar(identifier: .gregorian))
        scenario = option
        playing = false
        self.turn = turn
        dayElapsed = 0
        resolvingDay = false
        scenarioRevision += 1
    }

    func cycleSpeed() {
        speed = speed == 3 ? 1 : speed + 1
    }

    func date(on day: Int) -> Date {
        Calendar(identifier: .gregorian).date(byAdding: .day, value: day, to: startDate) ?? startDate
    }

    func tick(elapsed: TimeInterval = 0.25) {
        guard playing, !resolvingDay, turn < 1_000_000 else { return }
        guard canAdvance?() ?? true else {
            playing = false
            dayElapsed = 0
            return
        }
        dayElapsed += max(0, min(0.25, elapsed)) * Double(speed)
        guard dayElapsed >= secondsPerDay else { return }
        let overshoot = dayElapsed - secondsPerDay
        dayElapsed = secondsPerDay
        resolvingDay = true
        let revision = scenarioRevision
        let canCommit = { [weak self] in
            guard let self else { return false }
            return scenarioRevision == revision && playing
        }
        let finish = { [weak self] (committed: Bool) in
            guard let self, scenarioRevision == revision else { return }
            resolvingDay = false
            if committed {
                dayElapsed = overshoot
                turn += 1
            }
            if canAdvance?() == false {
                playing = false
                dayElapsed = 0
            }
            if committed { onDay?() }
        }
        if let resolveDay {
            resolveDay(canCommit, finish)
        } else {
            finish(true)
        }
    }
}
