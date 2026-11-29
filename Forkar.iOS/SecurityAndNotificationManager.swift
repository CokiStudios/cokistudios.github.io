import Foundation
import LocalAuthentication
import UserNotifications
internal import Combine

class SecurityAndNotificationManager: ObservableObject {
    static let shared = SecurityAndNotificationManager()
    
    @Published var isUnlocked: Bool = false
    @Published var authError: String? = nil
    private var isAuthenticating: Bool = false
    
    private init() {
        requestNotificationPermission()
    }
    
    // MARK: - Biometry Properties (Adaptive for iOS & macOS)
    var biometryType: LABiometryType {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType
    }
    
    var biometryName: String {
        #if os(macOS)
        return "Touch ID"
        #else
        switch biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Código / Biometría"
        }
        #endif
    }
    
    var biometryIcon: String {
        #if os(macOS)
        return "touchid"
        #else
        switch biometryType {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default: return "lock.open.fill"
        }
        #endif
    }
    
    // MARK: - Face ID / Touch ID Authentication
    func authenticateBiometrics(reason: String = "Autentícate para acceder a los chats privados de Forkar", completion: @escaping (Bool) -> Void) {
        if isUnlocked {
            completion(true)
            return
        }
        guard !isAuthenticating else { return }
        isAuthenticating = true
        
        Task { [weak self] in
            let result = await Self.evaluateDeviceOwnerAuth(reason: reason)
            guard let self = self else { return }
            self.isAuthenticating = false
            self.isUnlocked = result.unlocked
            self.authError = result.errorMessage
            completion(result.unlocked)
        }
    }
    
    nonisolated private static func evaluateDeviceOwnerAuth(reason: String) async -> (unlocked: Bool, errorMessage: String?) {
        let context = LAContext()
        var policyError: NSError?
        
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError) else {
            // Fallback si el dispositivo físico no tiene Face ID/Touch ID ni código configurado
            return (true, nil)
        }
        
        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return (success, success ? nil : "Autenticación cancelada o fallida")
        } catch {
            return (false, error.localizedDescription)
        }
    }
    
    // MARK: - Push Notifications
    func requestNotificationPermission() {
        Task {
            await Self.requestNotificationsAsync()
        }
    }
    
    nonisolated private static func requestNotificationsAsync() async {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            if granted {
                print("Permisos de notificaciones concedidos en Forkar.")
            }
        } catch {
            print("Error solicitando permisos de notificaciones: \(error.localizedDescription)")
        }
    }
    
    func sendLocalChatNotification(title: String, body: String, roomID: String) {
        Task {
            await Self.deliverLocalNotificationAsync(title: title, body: body, roomID: roomID)
        }
    }
    
    nonisolated private static func deliverLocalNotificationAsync(title: String, body: String, roomID: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["room_id": roomID]
        
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)
        
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            print("Error al enviar notificación local: \(error.localizedDescription)")
        }
    }
}
