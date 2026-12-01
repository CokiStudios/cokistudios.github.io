import SwiftUI

struct CSMSProfileView: View {
    @EnvironmentObject var authManager: SupabaseManager
    @AppStorage("csms_biometric_lock") private var biometricLockEnabled: Bool = false
    @Environment(\.openURL) private var openURL

    @State private var showLogin = false
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var statusAlertMessage: String? = nil
    @State private var showStatusAlert = false

    var body: some View {
        MultiplatformNavigationStack {
            ZStack {
                ForkarTheme.bg.ignoresSafeArea()
                XtrapsBackground(strokeColor: ForkarTheme.accent.opacity(0.16)).ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        // Identidad CS ID
                        VStack(spacing: 14) {
                            if let user = authManager.currentUser {
                                CircleAvatarPlaceholder(initials: user.initials)
                                    .frame(width: 68, height: 68)

                                Text(user.resolvedName)
                                    .font(.system(size: 20, weight: .black))
                                    .foregroundColor(ForkarTheme.text)

                                if let email = user.email, !email.isEmpty {
                                    Text(email)
                                        .font(.system(size: 13))
                                        .foregroundColor(ForkarTheme.textSub)
                                }

                                HStack(spacing: 6) {
                                    Image(systemName: "lock.shield.fill")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.emerald)
                                    Text(CSMSEncryption.shared.hardwareSecurityBadge)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.emerald)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.emerald.opacity(0.14))
                                .cornerRadius(10)
                            } else {
                                Image(systemName: "bubble.left.and.exclamationmark.bubble.right.fill")
                                    .font(.system(size: 38, weight: .bold))
                                    .foregroundColor(ForkarTheme.accent)

                                Text("CSMS • Coki Studios Messaging")
                                    .font(.system(size: 18, weight: .black))
                                    .foregroundColor(ForkarTheme.text)

                                Text("Inicia sesión con tu CS ID para sincronizar tus salas cifradas de extremo a extremo en todos tus dispositivos.")
                                    .font(.system(size: 13))
                                    .foregroundColor(ForkarTheme.textSub)
                                    .multilineTextAlignment(.center)

                                Button(action: { showLogin = true }) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "person.badge.key.fill")
                                        Text("Iniciar Sesión con CS ID")
                                    }
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(ForkarTheme.primaryGradient)
                                    .cornerRadius(12)
                                }
                            }
                        }
                        .padding(22)
                        .frame(maxWidth: .infinity)
                        .liquidGlass(cornerRadius: 20, glowColor: ForkarTheme.accent)

                        // Seguridad y Ecosistema CS
                        VStack(alignment: .leading, spacing: 14) {
                            Text("SEGURIDAD Y ECOSISTEMA CS")
                                .font(.system(size: 11, weight: .black))
                                .foregroundColor(ForkarTheme.textSub)
                                .tracking(1.1)

                            Toggle(isOn: $biometricLockEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Bloqueo Biométrico")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(ForkarTheme.text)
                                    Text("Proteger tus conversaciones con Face ID / Touch ID")
                                        .font(.system(size: 12))
                                        .foregroundColor(ForkarTheme.textSub)
                                }
                            }
                            .tint(ForkarTheme.accent)

                            Divider().background(ForkarTheme.border)

                            Button(action: {
                                if let url = URL(string: "forkar://app") {
                                    openURL(url)
                                }
                            }) {
                                HStack {
                                    Image(systemName: "leaf.circle.fill")
                                        .font(.system(size: 18))
                                        .foregroundColor(.emerald)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Abrir Forkar")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundColor(ForkarTheme.text)
                                        Text("Comunidad y Eco Hub de Coki Studios")
                                            .font(.system(size: 12))
                                            .foregroundColor(ForkarTheme.textSub)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(ForkarTheme.textSub)
                                }
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ForkarTheme.card)
                        .cornerRadius(16)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ForkarTheme.border, lineWidth: 1))

                        // Legal & Privacidad
                        VStack(alignment: .leading, spacing: 12) {
                            Text("PRIVACIDAD Y CUENTA")
                                .font(.system(size: 11, weight: .black))
                                .foregroundColor(ForkarTheme.textSub)
                                .tracking(1.1)

                            Link(destination: SupabaseManager.privacyPolicyURL) {
                                HStack {
                                    Label("Política de Privacidad", systemImage: "hand.raised.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(ForkarTheme.text)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12))
                                        .foregroundColor(ForkarTheme.textSub)
                                }
                            }

                            Divider().background(ForkarTheme.border)

                            Link(destination: SupabaseManager.termsOfUseURL) {
                                HStack {
                                    Label("Términos de Uso", systemImage: "doc.text.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(ForkarTheme.text)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12))
                                        .foregroundColor(ForkarTheme.textSub)
                                }
                            }

                            if authManager.isLoggedIn {
                                Divider().background(ForkarTheme.border)

                                Button(action: {
                                    authManager.logout()
                                }) {
                                    HStack {
                                        Label("Cerrar Sesión", systemImage: "rectangle.portrait.and.arrow.right")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundColor(.orange)
                                        Spacer()
                                    }
                                }
                                .buttonStyle(PlainButtonStyle())

                                Divider().background(ForkarTheme.border)

                                Button(role: .destructive, action: {
                                    showDeleteConfirm = true
                                }) {
                                    HStack {
                                        if isDeleting {
                                            ProgressView()
                                                .padding(.trailing, 6)
                                        }
                                        Label("Eliminar Cuenta Permanentemente", systemImage: "trash.fill")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundColor(.red)
                                        Spacer()
                                    }
                                }
                                .buttonStyle(PlainButtonStyle())
                                .disabled(isDeleting)
                            }
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ForkarTheme.card)
                        .cornerRadius(16)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(ForkarTheme.border, lineWidth: 1))
                    }
                    .padding()
                }
            }
            .navigationTitle("CS ID & Seguridad")
            .sheet(isPresented: $showLogin) {
                NavigationStack {
                    LoginView()
                        .environmentObject(authManager)
                }
            }
            .confirmationDialog(
                "¿Eliminar permanentemente tu cuenta CS ID y datos de CSMS?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Eliminar Cuenta Permanentemente", role: .destructive) {
                    Task {
                        isDeleting = true
                        do {
                            try await authManager.deleteAccount()
                            statusAlertMessage = "Tu cuenta y datos asociados han sido eliminados permanentemente."
                            showStatusAlert = true
                        } catch {
                            statusAlertMessage = error.localizedDescription
                            showStatusAlert = true
                        }
                        isDeleting = false
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Esta acción es irreversible y eliminará tus mensajes, membresías y credenciales asociadas.")
            }
            .alert("CSMS", isPresented: $showStatusAlert) {
                Button("Aceptar", role: .cancel) {}
            } message: {
                Text(statusAlertMessage ?? "")
            }
        }
    }
}
