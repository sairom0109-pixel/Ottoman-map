import Foundation

extension StateAI {
    struct Action: Equatable {
        enum Kind: String { case building, recruit, reinforce, march, supplyHold }
        let owner: String
        let kind: Kind
        let detail: String
        let province: Int
    }

    typealias TraceSink = (Action) -> Void

    struct Timing {
        let economy: UInt64
        let diplomacy: UInt64
        let war: UInt64
    }
}
