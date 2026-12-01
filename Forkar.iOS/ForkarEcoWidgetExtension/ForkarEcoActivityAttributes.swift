import Foundation
#if canImport(ActivityKit)
import ActivityKit

// MARK: - Attributes struct for Dynamic Island & Lock Screen Live Activity
@available(iOS 16.1, *)
nonisolated public struct ForkarEcoActivityAttributes: ActivityAttributes, Sendable {
    nonisolated public struct ContentState: Codable, Hashable, Sendable {
        public var co2Saved: Double
        public var ecoPoints: Int
        public var statusMessage: String
        public var dailyGoalProgress: Double
        public var treesPreserved: Double
        public var lastUpdated: Date

        enum CodingKeys: String, CodingKey {
            case co2Saved
            case ecoPoints
            case statusMessage
            case dailyGoalProgress
            case treesPreserved
            case lastUpdated
        }

        public init(
            co2Saved: Double,
            ecoPoints: Int,
            statusMessage: String,
            dailyGoalProgress: Double = 0.65,
            treesPreserved: Double? = nil,
            lastUpdated: Date = Date()
        ) {
            self.co2Saved = co2Saved
            self.ecoPoints = ecoPoints
            self.statusMessage = statusMessage
            self.dailyGoalProgress = min(max(dailyGoalProgress, 0.05), 1.0)
            self.treesPreserved = treesPreserved ?? max(0.1, co2Saved / 21.77)
            self.lastUpdated = lastUpdated
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.co2Saved = (try? container.decode(Double.self, forKey: .co2Saved)) ?? 0.0
            self.ecoPoints = (try? container.decode(Int.self, forKey: .ecoPoints)) ?? 0
            self.statusMessage = (try? container.decode(String.self, forKey: .statusMessage)) ?? "Monitoreo Eco Activo"
            let rawProgress = (try? container.decode(Double.self, forKey: .dailyGoalProgress)) ?? 0.25
            self.dailyGoalProgress = min(max(rawProgress, 0.05), 1.0)
            self.treesPreserved = (try? container.decode(Double.self, forKey: .treesPreserved)) ?? max(0.1, self.co2Saved / 21.77)
            self.lastUpdated = (try? container.decode(Date.self, forKey: .lastUpdated)) ?? Date()
        }
    }

    public var userName: String

    public init(userName: String) {
        self.userName = userName
    }
}
#endif
