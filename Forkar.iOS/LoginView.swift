import SwiftUI
import AuthenticationServices
#if canImport(LogtoClient)
import LogtoClient
#endif

struct LoginView: View {
    @EnvironmentObject var authManager: SupabaseManager
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isRegistering = false
    @State private var email = ""
    @State private var errorMessage = ""
    @State private var isLoading = false

    var body: some View {
        ZStack {
            ForkarTheme.bg
                .ignoresSafeArea()
            XtrapsBackground(strokeColor: ForkarTheme.accent.opacity(0.12), rainbow: true)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 28) {
                    Spacer()
                        .frame(height: 32)

                    // Logo Branding
                    VStack(spacing: 12) {
                        Text("F")
                            .font(.system(size: 32, weight: .black))
                            .foregroundColor(.white)
                            .frame(width: 64, height: 64)
                            .background(ForkarTheme.accent)
                            .cornerRadius(16)
                            .shadow(color: ForkarTheme.accent.opacity(0.4), radius: 15, y: 5)

                        Text("Forkar")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundColor(ForkarTheme.text)

                        Text("Tu cuenta CS ID unificada para todo el ecosistema Coki Studios")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(ForkarTheme.textSub)
                            .multilineTextAlignment(.center)
                    }

                    // Unified CS ID Card (Logto Swift SDK v2 + ASWebAuthenticationSession Passkeys)
                    VStack(spacing: 18) {
                        // Mode Segmented Switch
                        HStack(spacing: 8) {
                            Button(action: { setMode(registering: false) }) {
                                Text("Iniciar sesión")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(!isRegistering ? .white : ForkarTheme.textSub)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(!isRegistering ? AnyShapeStyle(ForkarTheme.primaryGradient) : AnyShapeStyle(Color.clear))
                                    .cornerRadius(10)
                            }
                            .buttonStyle(PlainButtonStyle())

                            Button(action: { setMode(registering: true) }) {
                                Text("Crear cuenta")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(isRegistering ? .white : ForkarTheme.textSub)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(isRegistering ? AnyShapeStyle(ForkarTheme.primaryGradient) : AnyShapeStyle(Color.clear))
                                    .cornerRadius(10)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        .padding(4)
                        .background(ForkarTheme.card.opacity(0.8))
                        .cornerRadius(12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(ForkarTheme.border, lineWidth: 1)
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text(isRegistering ? "Correo electrónico (se verificará con código)" : "Correo electrónico (opcional)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(ForkarTheme.textSub)

                            CustomTextField(
                                icon: "envelope.fill",
                                placeholder: "tu@email.com",
                                text: $email,
                                keyboardType: .emailAddress,
                                autocapitalization: .never
                            )
                        }

                        VStack(spacing: 12) {
                            Button(action: {
                                Task {
                                    await handleOAuth(provider: isRegistering ? "register" : "logto")
                                }
                            }) {
                                HStack(spacing: 10) {
                                    if isLoading {
                                        ProgressView()
                                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                    } else {
                                        Image(systemName: isRegistering ? "person.badge.plus" : "shield.checkered")
                                            .accessibilityHidden(true)
                                        Text(isRegistering ? "Crear CS ID con Correo y Código" : "Continuar con Correo o Passkey")
                                            .font(.system(size: 14, weight: .bold))
                                    }
                                }
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(ForkarTheme.primaryGradient)
                                .cornerRadius(12)
                                .shadow(color: ForkarTheme.accent.opacity(0.35), radius: 10, y: 4)
                            }
                            .buttonStyle(PlainButtonStyle())
                            .disabled(isLoading)
                            .accessibilityLabel(isRegistering ? "Crear CS ID con Correo y Código" : "Continuar con Correo o Passkey")

                            Button(action: {
                                Task {
                                    await handleOAuth(provider: "google")
                                }
                            }) {
                                HStack(spacing: 10) {
                                    Image(systemName: "globe")
                                        .accessibilityHidden(true)
                                    Text(isRegistering ? "Registrarse con Google" : "Continuar con Google")
                                        .font(.system(size: 13.5, weight: .bold))
                                }
                                .foregroundColor(ForkarTheme.text)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(ForkarTheme.card)
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(ForkarTheme.border, lineWidth: 1))
                            }
                            .buttonStyle(PlainButtonStyle())
                            .disabled(isLoading)

                            Button(action: {
                                Task {
                                    await handleOAuth(provider: "azure")
                                }
                            }) {
                                HStack(spacing: 10) {
                                    Image(systemName: "square.grid.2x2.fill")
                                        .foregroundColor(.blue)
                                        .accessibilityHidden(true)
                                    Text(isRegistering ? "Registrarse con Microsoft" : "Continuar con Microsoft")
                                        .font(.system(size: 13.5, weight: .bold))
                                }
                                .foregroundColor(ForkarTheme.text)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(ForkarTheme.card)
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(ForkarTheme.border, lineWidth: 1))
                            }
                            .buttonStyle(PlainButtonStyle())
                            .disabled(isLoading)
                        }

                        if !isRegistering {
                            Button(action: {
                                Task {
                                    await handleOAuth(provider: "reset_password")
                                }
                            }) {
                                Text("¿Olvidaste tu contraseña? Recibir código por correo")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(ForkarTheme.accent)
                            }
                            .buttonStyle(PlainButtonStyle())
                            .disabled(isLoading)
                            .padding(.top, 2)
                        }

                        if !errorMessage.isEmpty {
                            Text(errorMessage)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                                .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: 460)
                    .padding(24)
                    .liquidGlass(cornerRadius: 24, glowColor: ForkarTheme.accent)
                    .padding(.horizontal)

                    // Legal & Privacy Policy Links (Apple Guideline 5.1.1(i))
                    HStack(spacing: 14) {
                        Link("Política de Privacidad", destination: SupabaseManager.privacyPolicyURL)
                            .accessibilityIdentifier("login_privacy_policy_link")
                        Text("·")
                            .foregroundColor(ForkarTheme.textMuted)
                            .accessibilityHidden(true)
                        Link("Términos de Uso", destination: SupabaseManager.termsOfUseURL)
                            .accessibilityIdentifier("login_terms_link")
                    }
                    .font(.caption)
                    .foregroundColor(ForkarTheme.textSub)

                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding()
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func setMode(registering: Bool) {
        if reduceMotion {
            isRegistering = registering
            errorMessage = ""
        } else {
            withAnimation(.easeInOut(duration: 0.18)) {
                isRegistering = registering
                errorMessage = ""
            }
        }
    }

    private func isUserCancelledAuth(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == ASWebAuthenticationSessionErrorDomain &&
            nsError.code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
            return true
        }
        #if canImport(LogtoClient)
        if let signInErr = error as? LogtoClientErrors.SignIn,
           let innerNs = signInErr.innerError as NSError?,
           innerNs.domain == ASWebAuthenticationSessionErrorDomain &&
            innerNs.code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
            return true
        }
        #endif
        return false
    }

    private func handleOAuth(provider: String) async {
        isLoading = true
        errorMessage = ""
        let hint = email.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await authManager.signInWithOAuth(
                provider: provider,
                loginHint: hint.isEmpty ? nil : hint
            )
            dismiss()
        } catch {
            if isUserCancelledAuth(error) {
                isLoading = false
                return
            }
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Custom Native Field Components
struct CustomTextField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    #if os(iOS)
    var keyboardType: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .sentences
    #else
    var keyboardType: DummyKeyboardType = .default
    var autocapitalization: DummyAutocapitalization = .sentences

    enum DummyKeyboardType {
        case `default`, emailAddress
    }
    enum DummyAutocapitalization {
        case sentences, never
    }
    #endif

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(ForkarTheme.textSub)
                .frame(width: 20)

            #if os(iOS)
            TextField(placeholder, text: $text)
                .foregroundColor(ForkarTheme.text)
                .keyboardType(keyboardType)
                .textInputAutocapitalization(autocapitalization)
                .disableAutocorrection(true)
            #else
            TextField(placeholder, text: $text)
                .foregroundColor(ForkarTheme.text)
                .disableAutocorrection(true)
            #endif
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .background(ForkarTheme.card)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(ForkarTheme.border, lineWidth: 1)
        )
    }
}

struct CustomSecureField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(ForkarTheme.textSub)
                .frame(width: 20)

            #if os(iOS)
            SecureField(placeholder, text: $text)
                .foregroundColor(ForkarTheme.text)
                .disableAutocorrection(true)
                .textInputAutocapitalization(.none)
            #else
            SecureField(placeholder, text: $text)
                .foregroundColor(ForkarTheme.text)
                .disableAutocorrection(true)
            #endif
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .background(ForkarTheme.card)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(ForkarTheme.border, lineWidth: 1)
        )
    }
}
