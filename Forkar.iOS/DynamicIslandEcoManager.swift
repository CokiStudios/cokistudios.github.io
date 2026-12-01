import SwiftUI
internal import Combine

#if canImport(ActivityKit) && os(iOS)
import ActivityKit
import WidgetKit
import UIKit

// MARK: - Attributes struct for Dynamic Island & Lock Screen Live Activity (iOS 16.1+)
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

// MARK: - Dynamic Island Eco Manager (iOS 16.1+)
@available(iOS 16.1, *)
@MainActor
class DynamicIslandEcoManager: ObservableObject {
    static let shared = DynamicIslandEcoManager()

    private let enabledPrefKey = "forkar_dynamic_island_enabled"

    @Published var isLiveActivityActive: Bool = false
    @Published var lastStatusMessage: String? = nil
    private var currentActivity: Activity<ForkarEcoActivityAttributes>? = nil
    private var stateObservationTask: Task<Void, Never>? = nil
    private var isStopping: Bool = false

    init() {
        syncWithSystemActivities()
    }

    func syncWithSystemActivities() {
        if isStopping { return }

        let userWantsEnabled = UserDefaults.standard.object(forKey: enabledPrefKey) as? Bool ?? false
        let runningActivities = Activity<ForkarEcoActivityAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }

        // Si el usuario la desactivó explícitamente pero quedó alguna actividad colgada, cerrarla de inmediato
        if !userWantsEnabled {
            self.currentActivity = nil
            self.isLiveActivityActive = false
            if !runningActivities.isEmpty {
                Task {
                    for activity in runningActivities {
                        await activity.end(nil, dismissalPolicy: .immediate)
                    }
                }
            }
            return
        }

        if let active = runningActivities.first {
            self.currentActivity = active
            self.isLiveActivityActive = true
            observeActivityState(active)
        } else {
            self.currentActivity = nil
            self.isLiveActivityActive = false
        }
    }

    private func observeActivityState(_ activity: Activity<ForkarEcoActivityAttributes>) {
        stateObservationTask?.cancel()
        stateObservationTask = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                await MainActor.run {
                    guard let self = self, !self.isStopping else { return }
                    switch state {
                    case .active, .stale:
                        if UserDefaults.standard.bool(forKey: self.enabledPrefKey) {
                            self.isLiveActivityActive = true
                        }
                    case .ended, .dismissed:
                        if self.currentActivity?.id == activity.id {
                            self.currentActivity = nil
                            self.isLiveActivityActive = false
                            UserDefaults.standard.set(false, forKey: self.enabledPrefKey)
                        }
                    @unknown default:
                        break
                    }
                }
            }
        }
    }

    func startEcoLiveActivity(co2: Double, pts: Int, userName: String = "Miembro CS") {
        let authInfo = ActivityAuthorizationInfo()
        guard authInfo.areActivitiesEnabled else {
            lastStatusMessage = "Activa 'Actividades en vivo' para Forkar en Ajustes de iOS."
            isLiveActivityActive = false
            UserDefaults.standard.set(false, forKey: enabledPrefKey)
            return
        }

        isStopping = false
        UserDefaults.standard.set(true, forKey: enabledPrefKey)

        if let existing = Activity<ForkarEcoActivityAttributes>.activities.first(where: {
            $0.activityState == .active || $0.activityState == .stale
        }) {
            self.currentActivity = existing
            self.isLiveActivityActive = true
            self.lastStatusMessage = nil
            observeActivityState(existing)
            updateEcoLiveActivity(co2: co2, pts: pts, message: "Monitoreo Eco en Tiempo Real")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return
        }

        let cleanName = userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Miembro CS" : userName
        let attributes = ForkarEcoActivityAttributes(userName: cleanName)
        let state = ForkarEcoActivityAttributes.ContentState(
            co2Saved: co2,
            ecoPoints: pts,
            statusMessage: "Monitoreo Eco en Tiempo Real",
            dailyGoalProgress: min(1.0, max(0.15, co2 / 20.0)),
            lastUpdated: Date()
        )

        do {
            let staleDate = Calendar.current.date(byAdding: .hour, value: 4, to: Date())
            let content = ActivityContent(state: state, staleDate: staleDate)
            let activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
            self.currentActivity = activity
            self.isLiveActivityActive = true
            self.lastStatusMessage = nil
            observeActivityState(activity)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            self.isLiveActivityActive = false
            UserDefaults.standard.set(false, forKey: enabledPrefKey)
            self.lastStatusMessage = "No se pudo iniciar Dynamic Island: \(error.localizedDescription)"
            print("DynamicIslandEcoManager error: \(error)")
        }
    }

    func updateEcoLiveActivity(co2: Double, pts: Int, message: String = "Impacto Eco Actualizado") {
        guard !isStopping,
              UserDefaults.standard.bool(forKey: enabledPrefKey),
              isLiveActivityActive else {
            return
        }

        if currentActivity == nil || (currentActivity?.activityState != .active && currentActivity?.activityState != .stale) {
            currentActivity = Activity<ForkarEcoActivityAttributes>.activities.first(where: {
                $0.activityState == .active || $0.activityState == .stale
            })
        }

        guard let activity = currentActivity else { return }

        Task {
            guard !self.isStopping, UserDefaults.standard.bool(forKey: self.enabledPrefKey) else { return }
            let updatedState = ForkarEcoActivityAttributes.ContentState(
                co2Saved: co2,
                ecoPoints: pts,
                statusMessage: message,
                dailyGoalProgress: min(1.0, max(0.15, co2 / 20.0)),
                lastUpdated: Date()
            )
            let staleDate = Calendar.current.date(byAdding: .hour, value: 4, to: Date())
            let content = ActivityContent(state: updatedState, staleDate: staleDate)
            await activity.update(content)
        }
    }

    func stopEcoLiveActivity(finalCo2: Double = 0, finalPts: Int = 0) {
        UserDefaults.standard.set(false, forKey: enabledPrefKey)
        isStopping = true
        stateObservationTask?.cancel()
        stateObservationTask = nil
        currentActivity = nil
        isLiveActivityActive = false
        lastStatusMessage = nil
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        let allActivities = Activity<ForkarEcoActivityAttributes>.activities
        Task {
            for activity in allActivities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            await MainActor.run {
                self.isStopping = false
                self.currentActivity = nil
                self.isLiveActivityActive = false
            }
        }
    }

    func toggleEcoLiveActivity(co2: Double, pts: Int, userName: String = "Miembro CS") {
        let hasRunning = isLiveActivityActive || Activity<ForkarEcoActivityAttributes>.activities.contains(where: {
            $0.activityState == .active || $0.activityState == .stale
        })

        if hasRunning {
            stopEcoLiveActivity(finalCo2: co2, finalPts: pts)
        } else {
            startEcoLiveActivity(co2: co2, pts: pts, userName: userName)
        }
    }
}
#else
// MARK: - macOS Fallback
class DynamicIslandEcoManager: ObservableObject {
    static let shared = DynamicIslandEcoManager()
    @Published var isLiveActivityActive: Bool = false
    @Published var lastStatusMessage: String? = nil

    func syncWithSystemActivities() {}
    func startEcoLiveActivity(co2: Double, pts: Int, userName: String = "Miembro CS") {}
    func updateEcoLiveActivity(co2: Double, pts: Int, message: String = "Impacto Eco Actualizado") {}
    func stopEcoLiveActivity(finalCo2: Double = 0, finalPts: Int = 0) {}
    func toggleEcoLiveActivity(co2: Double, pts: Int, userName: String = "Miembro CS") {}
}
#endif
