import SwiftUI

@main
struct CSMSApp: App {
    @StateObject private var authManager = SupabaseManager.shared
    @StateObject private var securityManager = SecurityAndNotificationManager.shared
    @AppStorage("csms_biometric_lock") private var biometricLockEnabled: Bool = false
    @State private var isUnlocked: Bool = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                ContentView()
                    .environmentObject(authManager)

                if biometricLockEnabled && !isUnlocked {
                    ZStack {
                        ForkarTheme.bg.ignoresSafeArea()
                        VStack(spacing: 18) {
                            Image(systemName: securityManager.biometryIcon)
                                .font(.system(size: 46, weight: .semibold))
                                .foregroundColor(ForkarTheme.accent)
                            Text("CSMS Protegido")
                                .font(.system(size: 20, weight: .black))
                                .foregroundColor(ForkarTheme.text)
                            Text("Desbloquea tus mensajes cifrados con hardware Secure Enclave.")
                                .font(.system(size: 13))
                                .foregroundColor(ForkarTheme.textSub)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 36)
                            Button(action: unlockWithBiometrics) {
                                Label("Desbloquear con \(securityManager.biometryName)", systemImage: "lock.open.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 24)
                                    .padding(.vertical, 12)
                                    .background(ForkarTheme.primaryGradient)
                                    .cornerRadius(12)
                            }
                        }
                    }
                    .onAppear(perform: unlockWithBiometrics)
                }
            }
        }
        #if os(macOS)
        .defaultSize(width: 980, height: 680)
        .commands {
            SidebarCommands()
        }
        #endif
    }

    private func unlockWithBiometrics() {
        securityManager.authenticateBiometrics(
            reason: "Autentícate para acceder a tus mensajes cifrados en CSMS"
        ) { success in
            if success {
                isUnlocked = true
            }
        }
    }
}
