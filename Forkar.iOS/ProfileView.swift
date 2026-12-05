import SwiftUI

struct ProfileView: View {
    @EnvironmentObject var authManager: SupabaseManager
    
    @State private var userPosts: [Post] = []
    @State private var followersCount = 0
    @State private var followingCount = 0
    @State private var isLoading = false
    @State private var showLogin = false
    @State private var showSetupWizard = false
    @State private var showLogoutConfirmation = false
    @State private var showDeleteAccountConfirmation = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountMessage: String? = nil
    @State private var showDeleteResultAlert = false
    @State private var showMyQRCode = false
    @State private var showWatchPairing = false
    
    var body: some View {
        MultiplatformNavigationStack {
            ZStack {
                ForkarTheme.bg
                    .ignoresSafeArea()
                XtrapsBackground(strokeColor: ForkarTheme.accent, opacity: 0.65)
                    .ignoresSafeArea()
                
                if authManager.isLoggedIn, let user = authManager.currentUser {
                    ScrollView {
                        VStack(spacing: 24) {
                            
                            // User Info Card
                            VStack(spacing: 16) {
                                // Avatar
                                let displayName = user.resolvedName
                                let avatarURL = user.resolvedAvatarUrl
                                let initials = user.initials
                                
                                if let avatar = avatarURL, let url = URL(string: avatar) {
                                    AsyncImage(url: url) { image in
                                        image.resizable()
                                    } placeholder: {
                                        CircleAvatarPlaceholder(initials: initials)
                                            .frame(width: 80, height: 80)
                                            .font(.system(size: 28, weight: .bold))
                                    }
                                    .frame(width: 80, height: 80)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(ForkarTheme.accent, lineWidth: 2))
                                } else {
                                    CircleAvatarPlaceholder(initials: initials)
                                        .frame(width: 80, height: 80)
                                        .font(.system(size: 28, weight: .bold))
                                        .overlay(Circle().stroke(ForkarTheme.accent, lineWidth: 2))
                                }
                                
                                VStack(spacing: 6) {
                                    Text(displayName)
                                        .font(.title2.bold())
                                        .foregroundColor(ForkarTheme.text)
                                    
                                    if let bio = user.user_metadata?.company, !bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Text(bio)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundColor(ForkarTheme.accent)
                                            .multilineTextAlignment(.center)
                                            .padding(.horizontal, 24)
                                    }
                                    
                                    Text(user.email ?? "")
                                        .font(.system(size: 12))
                                        .foregroundColor(ForkarTheme.textSub)
                                    
                                    HStack(spacing: 12) {
                                        Button(action: {
                                            showMyQRCode = true
                                        }) {
                                            HStack(spacing: 6) {
                                                Image(systemName: "qrcode")
                                                Text("Mi Código QR")
                                            }
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(Color.emerald)
                                            .padding(.vertical, 6)
                                            .padding(.horizontal, 14)
                                            .background(Color.emerald.opacity(0.12))
                                            .cornerRadius(10)
                                        }
                                        
                                        Button(action: {
                                            showWatchPairing = true
                                        }) {
                                            HStack(spacing: 6) {
                                                Image(systemName: "applewatch")
                                                Text("Apple Watch")
                                            }
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(ForkarTheme.accent)
                                            .padding(.vertical, 6)
                                            .padding(.horizontal, 14)
                                            .background(ForkarTheme.accent.opacity(0.12))
                                            .cornerRadius(10)
                                        }
                                    }
                                    .padding(.top, 4)
                                }
                                
                                // Stats Row
                                HStack(spacing: 40) {
                                    VStack(spacing: 4) {
                                        Text("\(followersCount)")
                                            .font(.headline)
                                            .foregroundColor(ForkarTheme.text)
                                        Text("Seguidores")
                                            .font(.caption)
                                            .foregroundColor(ForkarTheme.textSub)
                                    }
                                    
                                    VStack(spacing: 4) {
                                        Text("\(followingCount)")
                                            .font(.headline)
                                            .foregroundColor(ForkarTheme.text)
                                        Text("Siguiendo")
                                            .font(.caption)
                                            .foregroundColor(ForkarTheme.textSub)
                                    }
                                    
                                    VStack(spacing: 4) {
                                        Text("\(userPosts.count)")
                                            .font(.headline)
                                            .foregroundColor(ForkarTheme.text)
                                        Text("Publicaciones")
                                            .font(.caption)
                                            .foregroundColor(ForkarTheme.textSub)
                                    }
                                }
                                .padding(.top, 8)
                            }
                            .padding(20)
                            .frame(maxWidth: .infinity)
                            .liquidGlass(cornerRadius: 20, glowColor: ForkarTheme.accent)
                            .padding(.horizontal)
                            
                            // User's Posts list
                            VStack(alignment: .leading, spacing: 14) {
                                Text("Mis Publicaciones")
                                    .font(.headline)
                                    .foregroundColor(ForkarTheme.text)
                                    .padding(.horizontal)
                                
                                if isLoading {
                                    HStack {
                                        Spacer()
                                        ProgressView()
                                            .progressViewStyle(CircularProgressViewStyle(tint: ForkarTheme.accent))
                                        Spacer()
                                    }
                                    .padding()
                                } else if userPosts.isEmpty {
                                    Text("No has publicado nada aún.")
                                        .font(.subheadline)
                                        .foregroundColor(ForkarTheme.textSub)
                                        .frame(maxWidth: .infinity, alignment: .center)
                                        .padding(.vertical, 30)
                                        .liquidGlass(cornerRadius: 16, glowColor: ForkarTheme.accent)
                                        .padding(.horizontal)
                                } else {
                                    ForEach(userPosts) { post in
                                        NavigationLink(destination: PostDetailView(post: post).environmentObject(authManager)) {
                                            PostCardView(post: post)
                                        }
                                        .buttonStyle(PlainButtonStyle())
                                        .padding(.horizontal)
                                    }
                                }
                            }

                            // Privacidad, Soporte y Gestión de Cuenta (Apple Guidelines 5.1.1(i), 5.1.1(v), 1.2)
                            VStack(alignment: .leading, spacing: 14) {
                                Text("Privacidad, Soporte y Cuenta")
                                    .font(.headline)
                                    .foregroundColor(ForkarTheme.text)

                                Link(destination: SupabaseManager.privacyPolicyURL) {
                                    HStack {
                                        Label("Política de Privacidad", systemImage: "hand.raised.fill")
                                            .foregroundColor(ForkarTheme.text)
                                        Spacer()
                                        Image(systemName: "arrow.up.right.square")
                                            .foregroundColor(ForkarTheme.textSub)
                                            .accessibilityHidden(true)
                                    }
                                    .font(.subheadline)
                                    .padding(.vertical, 6)
                                }
                                .accessibilityIdentifier("profile_privacy_policy_link")

                                Divider().background(ForkarTheme.border)

                                Link(destination: SupabaseManager.termsOfUseURL) {
                                    HStack {
                                        Label("Términos y Condiciones", systemImage: "doc.text.fill")
                                            .foregroundColor(ForkarTheme.text)
                                        Spacer()
                                        Image(systemName: "arrow.up.right.square")
                                            .foregroundColor(ForkarTheme.textSub)
                                            .accessibilityHidden(true)
                                    }
                                    .font(.subheadline)
                                    .padding(.vertical, 6)
                                }
                                .accessibilityIdentifier("profile_terms_link")

                                Divider().background(ForkarTheme.border)

                                Link(destination: SupabaseManager.moderationSupportURL) {
                                    HStack {
                                        Label("Centro de Seguridad y Soporte", systemImage: "checkmark.shield.fill")
                                            .foregroundColor(ForkarTheme.text)
                                        Spacer()
                                        Image(systemName: "arrow.up.right.square")
                                            .foregroundColor(ForkarTheme.textSub)
                                            .accessibilityHidden(true)
                                    }
                                    .font(.subheadline)
                                    .padding(.vertical, 6)
                                }

                                if !authManager.blockedUserIds.isEmpty {
                                    Divider().background(ForkarTheme.border)
                                    HStack {
                                        Label("Usuarios bloqueados: \(authManager.blockedUserIds.count)", systemImage: "person.slash.fill")
                                            .font(.subheadline)
                                            .foregroundColor(ForkarTheme.textSub)
                                        Spacer()
                                        Button("Desbloquear todos") {
                                            for blockedId in Array(authManager.blockedUserIds) {
                                                authManager.unblockUser(targetUserId: blockedId)
                                            }
                                        }
                                        .font(.caption.bold())
                                        .foregroundColor(ForkarTheme.accent)
                                    }
                                    .padding(.vertical, 4)
                                }

                                Divider().background(ForkarTheme.border)

                                Button(role: .destructive) {
                                    showDeleteAccountConfirmation = true
                                } label: {
                                    HStack(spacing: 8) {
                                        if isDeletingAccount {
                                            ProgressView()
                                                .tint(.red)
                                        } else {
                                            Image(systemName: "trash.fill")
                                                .accessibilityHidden(true)
                                        }
                                        Text(isDeletingAccount ? "Eliminando cuenta..." : "Eliminar Cuenta Permanentemente")
                                            .font(.subheadline.bold())
                                        Spacer()
                                    }
                                    .foregroundColor(.red)
                                    .padding(.vertical, 6)
                                }
                                .disabled(isDeletingAccount)
                                .accessibilityLabel("Eliminar cuenta permanentemente")
                                .accessibilityIdentifier("delete_account_button")
                            }
                            .padding(20)
                            .frame(maxWidth: .infinity)
                            .liquidGlass(cornerRadius: 20, glowColor: ForkarTheme.accent)
                            .padding(.horizontal)
                        }
                        .padding(.vertical)
                    }
                    .refreshable {
                        await loadProfileData(userId: user.id)
                    }
                    .toolbar {
                        #if os(iOS)
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button(action: {
                                showSetupWizard = true
                            }) {
                                Image(systemName: "gearshape")
                                    .foregroundColor(ForkarTheme.textSub)
                            }
                        }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button(action: {
                                showLogoutConfirmation = true
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "power")
                                    Text("Salir")
                                }
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.red)
                            }
                        }
                        #else
                        ToolbarItem(placement: .navigation) {
                            Button(action: {
                                showSetupWizard = true
                            }) {
                                Image(systemName: "gearshape")
                                    .foregroundColor(ForkarTheme.textSub)
                            }
                        }
                        ToolbarItem(placement: .primaryAction) {
                            Button(action: {
                                showLogoutConfirmation = true
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "power")
                                    Text("Salir")
                                }
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.red)
                            }
                        }
                        #endif
                    }
                    .sheet(isPresented: $showSetupWizard) {
                        SetupWizardView()
                            .environmentObject(authManager)
                            #if os(macOS)
                            .frame(minWidth: 560, idealWidth: 640, maxWidth: 720, minHeight: 640, idealHeight: 740)
                            #endif
                    }
                    .sheet(isPresented: $showMyQRCode) {
                        MyEcoQRCodeSheet(
                            userId: user.id.uuidString,
                            userName: user.resolvedName,
                            points: UserDefaults.standard.integer(forKey: "forkar_eco_points")
                        )
                        #if os(macOS)
                        .frame(minWidth: 420, idealWidth: 480, minHeight: 480, idealHeight: 540)
                        #endif
                    }
                    .sheet(isPresented: $showWatchPairing) {
                        ForkarWatchPairingView()
                            .environmentObject(authManager)
                            #if os(macOS)
                            .frame(minWidth: 500, idealWidth: 600, minHeight: 600, idealHeight: 700)
                            #endif
                    }
                } else {
                    // Not logged in view
                    VStack(spacing: 24) {
                        Image(systemName: "person.circle.fill")
                            .font(.system(size: 72))
                            .foregroundColor(ForkarTheme.textSub)
                        
                        VStack(spacing: 8) {
                            Text("Tu Perfil en Forkar")
                                .font(.title2.bold())
                                .foregroundColor(ForkarTheme.text)
                            
                            Text("Inicia sesión para ver tu actividad, seguidores y publicaciones.")
                                .font(.subheadline)
                                .foregroundColor(ForkarTheme.textSub)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }
                        
                        Button(action: {
                            showLogin = true
                        }) {
                            Text("Iniciar Sesión / Registrarse")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.horizontal, 32)

                        HStack(spacing: 16) {
                            Link("Política de Privacidad", destination: SupabaseManager.privacyPolicyURL)
                            Text("·")
                                .foregroundColor(ForkarTheme.textSub)
                                .accessibilityHidden(true)
                            Link("Términos de Uso", destination: SupabaseManager.termsOfUseURL)
                        }
                        .font(.footnote)
                        .foregroundColor(ForkarTheme.accent)
                    }
                }
            }
            .alert("¿Cerrar Sesión?", isPresented: $showLogoutConfirmation) {
                Button("Cancelar", role: .cancel) { }
                Button("Cerrar Sesión", role: .destructive) {
                    Task {
                        await authManager.signOutFromCSID()
                    }
                }
            } message: {
                Text("¿Estás seguro de que quieres salir de tu cuenta de Coki Studios?")
            }
            .alert("¿Eliminar Cuenta Permanentemente?", isPresented: $showDeleteAccountConfirmation) {
                Button("Cancelar", role: .cancel) { }
                Button("Eliminar Cuenta", role: .destructive) {
                    Task {
                        await performAccountDeletion()
                    }
                }
            } message: {
                Text("Esta acción es irreversible. Se eliminarán tus publicaciones, comentarios, impacto Eco, membresías de chat y sesiones vinculadas en Coki Studios.")
            }
            .alert("Estado de la Cuenta", isPresented: $showDeleteResultAlert) {
                Button("Entendido", role: .cancel) { }
            } message: {
                Text(deleteAccountMessage ?? "")
            }
            .navigationTitle("Mi Perfil")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .sheet(isPresented: $showLogin, onDismiss: {
                if authManager.isLoggedIn, let user = authManager.currentUser {
                    Task {
                        await loadProfileData(userId: user.id)
                    }
                }
            }) {
                NavigationStack {
                    LoginView()
                        .environmentObject(authManager)
                }
                #if os(macOS)
                .frame(minWidth: 460, idealWidth: 500, maxWidth: 600, minHeight: 560, idealHeight: 640)
                #endif
            }
            .onAppear {
                if authManager.isLoggedIn, let user = authManager.currentUser {
                    Task {
                        await loadProfileData(userId: user.id)
                    }
                }
            }
        }
    }
    
    private func loadProfileData(userId: UUID) async {
        isLoading = true
        do {
            // Load stats
            let stats = try await authManager.getFollowStats(userId: userId)
            followersCount = stats.followers
            followingCount = stats.following
            
            // Load user posts
            userPosts = try await authManager.fetchPosts(userId: userId)
        } catch {
            print("Error loading profile data: \(error)")
        }
        isLoading = false
    }

    private func performAccountDeletion() async {
        isDeletingAccount = true
        do {
            try await authManager.deleteAccount()
            userPosts = []
            followersCount = 0
            followingCount = 0
            deleteAccountMessage = "Tu cuenta y tus datos asociados se han eliminado permanentemente."
            showDeleteResultAlert = true
        } catch {
            deleteAccountMessage = "No se pudo completar la eliminación: \(error.localizedDescription)"
            showDeleteResultAlert = true
        }
        isDeletingAccount = false
    }
}
