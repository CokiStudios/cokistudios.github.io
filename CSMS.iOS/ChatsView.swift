import SwiftUI

struct ChatsView: View {
    @EnvironmentObject var authManager: SupabaseManager

    @State private var rooms: [ChatRoom] = []
    @State private var isLoading = false
    @State private var showCreateGroup = false
    @State private var showNewDirectMessage = false
    @State private var activeDirectRoom: ChatRoom? = nil
    @State private var navigateToDirectRoom = false
    @State private var newGroupName = ""
    @State private var isCreatingGroup = false
    @State private var showLogin = false
    @ObservedObject private var securityManager = SecurityAndNotificationManager.shared

    private var isUnlocked: Bool {
        securityManager.isUnlocked
    }

    var body: some View {
        MultiplatformNavigationStack {
            ZStack {
                ForkarTheme.bg
                    .ignoresSafeArea()
                XtrapsBackground(strokeColor: ForkarTheme.accent, opacity: 0.65)
                    .ignoresSafeArea()

                if authManager.isLoggedIn {
                    if isUnlocked {
                        ScrollView {
                            VStack(spacing: 16) {
                                // Barra rápida: Nuevo Mensaje Directo (DM) + Nuevo Grupo
                                HStack(spacing: 10) {
                                    Button(action: {
                                        showNewDirectMessage = true
                                    }) {
                                        HStack(spacing: 6) {
                                            Image(systemName: "square.and.pencil")
                                                .font(.system(size: 13, weight: .bold))
                                            Text("Nuevo Chat DM")
                                                .font(.system(size: 13, weight: .bold))
                                        }
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(ForkarTheme.primaryGradient)
                                        .cornerRadius(12)
                                    }
                                    .buttonStyle(PlainButtonStyle())

                                    Button(action: {
                                        showCreateGroup = true
                                    }) {
                                        HStack(spacing: 6) {
                                            Image(systemName: "person.3.fill")
                                                .font(.system(size: 12, weight: .bold))
                                            Text("Nuevo Grupo")
                                                .font(.system(size: 13, weight: .bold))
                                        }
                                        .foregroundColor(ForkarTheme.text)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(ForkarTheme.card)
                                        .cornerRadius(12)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12)
                                                .stroke(ForkarTheme.border, lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                }
                                .padding(.horizontal)

                                if isLoading && rooms.isEmpty {
                                    HStack {
                                        Spacer()
                                        ProgressView()
                                            .progressViewStyle(CircularProgressViewStyle(tint: ForkarTheme.accent))
                                        Spacer()
                                    }
                                    .padding()
                                } else if rooms.isEmpty {
                                    VStack(spacing: 20) {
                                        Image(systemName: "message.and.waveform.fill")
                                            .font(.system(size: 64))
                                            .foregroundColor(ForkarTheme.textSub)
                                        Text("Bandeja de Entrada Vacía")
                                            .font(.title3.bold())
                                            .foregroundColor(ForkarTheme.text)
                                        Text("Inicia un chat directo cifrado (DM) con cualquier miembro o crea un grupo nuevo.")
                                            .font(.subheadline)
                                            .foregroundColor(ForkarTheme.textSub)
                                            .multilineTextAlignment(.center)
                                            .padding(.horizontal, 40)
                                    }
                                    .padding(.vertical, 60)
                                } else {
                                    ForEach(rooms) { room in
                                        NavigationLink(destination: NavigationLazyView(ChatRoomDetailView(room: room).environmentObject(authManager))) {
                                            ChatRoomRowView(room: room)
                                                .environmentObject(authManager)
                                        }
                                        .buttonStyle(PlainButtonStyle())
                                        .padding(.horizontal)
                                        .contextMenu {
                                            if room.created_by == authManager.currentUser?.id && !CSMSCanonicalRooms.isProtected(roomId: room.id) {
                                                Button(role: .destructive) {
                                                    deleteRoom(room)
                                                } label: {
                                                    Label("Eliminar Conversación", systemImage: "trash")
                                                }
                                            }
                                        }
                                        #if os(iOS)
                                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                            if room.created_by == authManager.currentUser?.id && !CSMSCanonicalRooms.isProtected(roomId: room.id) {
                                                Button(role: .destructive) {
                                                    deleteRoom(room)
                                                } label: {
                                                    Label("Eliminar", systemImage: "trash")
                                                }
                                            }
                                        }
                                        #endif
                                    }
                                }
                            }
                            .padding(.vertical)
                        }
                        .refreshable {
                            await loadRooms()
                        }
                    } else {
                        // Biometric Locked State Overlay (Adaptive Touch ID / Face ID)
                        VStack(spacing: 24) {
                            Image(systemName: securityManager.biometryIcon)
                                .font(.system(size: 72))
                                .foregroundColor(ForkarTheme.accent)

                            VStack(spacing: 8) {
                                Text("Chats Privados Protegidos")
                                    .font(.title2.bold())
                                    .foregroundColor(ForkarTheme.text)
                                Text("Se requiere \(securityManager.biometryName) para ver tus conversaciones cifradas en CSMS.")
                                    .font(.subheadline)
                                    .foregroundColor(ForkarTheme.textSub)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 32)
                            }

                            Button(action: unlockChats) {
                                HStack {
                                    Image(systemName: "lock.open.fill")
                                    Text("Desbloquear con \(securityManager.biometryName)")
                                }
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.vertical, 14)
                                .padding(.horizontal, 28)
                                .background(ForkarTheme.primaryGradient)
                                .cornerRadius(14)
                                .shadow(color: ForkarTheme.accent.opacity(0.4), radius: 10, y: 4)
                            }
                        }
                        .padding(32)
                        .liquidGlass(cornerRadius: 20, glowColor: ForkarTheme.accent)
                        .padding(.horizontal, 20)
                        .onAppear {
                            if !securityManager.isUnlocked {
                                unlockChats()
                            }
                        }
                    }
                } else {
                    VStack(spacing: 24) {
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 72))
                            .foregroundColor(ForkarTheme.textSub)

                        VStack(spacing: 8) {
                            Text("Mensajería Privada CSMS")
                                .font(.title2.bold())
                                .foregroundColor(ForkarTheme.text)

                            Text("Inicia sesión con tu CS ID para enviar mensajes directos cifrados y crear grupos.")
                                .font(.subheadline)
                                .foregroundColor(ForkarTheme.textSub)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }

                        Button(action: {
                            showLogin = true
                        }) {
                            Text("Iniciar Sesión / Registrarse")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.horizontal, 32)
                    }
                    .sheet(isPresented: $showLogin, onDismiss: {
                        if authManager.isLoggedIn {
                            Task {
                                await loadRooms()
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
                }
            }
            .navigationTitle("CSMS")
            .navigationDestination(isPresented: $navigateToDirectRoom) {
                if let room = activeDirectRoom {
                    ChatRoomDetailView(room: room)
                        .environmentObject(authManager)
                }
            }
            .toolbar {
                if authManager.isLoggedIn && isUnlocked {
                    #if os(iOS)
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button(action: {
                            showNewDirectMessage = true
                        }) {
                            Image(systemName: "square.and.pencil")
                        }
                        .foregroundColor(ForkarTheme.accent)
                        .accessibilityLabel("Nuevo mensaje directo")

                        Button(action: {
                            showCreateGroup = true
                        }) {
                            Image(systemName: "plus.circle.fill")
                        }
                        .foregroundColor(ForkarTheme.accent)
                        .accessibilityLabel("Crear grupo")
                    }
                    #else
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button(action: {
                            showNewDirectMessage = true
                        }) {
                            Label("Nuevo DM", systemImage: "square.and.pencil")
                        }
                        .foregroundColor(ForkarTheme.accent)

                        Button(action: {
                            showCreateGroup = true
                        }) {
                            Label("Crear Grupo", systemImage: "plus.circle.fill")
                        }
                        .foregroundColor(ForkarTheme.accent)
                    }
                    #endif
                }
            }
            .sheet(isPresented: $showNewDirectMessage) {
                NewDirectMessageSheetView(
                    isPresented: $showNewDirectMessage,
                    onRoomReady: { room in
                        self.activeDirectRoom = room
                        Task {
                            await loadRooms()
                            await MainActor.run {
                                self.navigateToDirectRoom = true
                            }
                        }
                    }
                )
                .environmentObject(authManager)
            }
            .sheet(isPresented: $showCreateGroup) {
                CreateGroupSheetView(
                    isPresented: $showCreateGroup,
                    groupName: $newGroupName,
                    isCreating: $isCreatingGroup,
                    onCreate: {
                        createGroup()
                    }
                )
            }
            .onAppear {
                if authManager.isLoggedIn && isUnlocked {
                    Task {
                        await loadRooms()
                    }
                }
            }
        }
    }

    private func unlockChats() {
        if securityManager.isUnlocked {
            Task {
                await loadRooms()
            }
            return
        }
        securityManager.authenticateBiometrics(reason: "Autentícate para acceder a tus mensajes cifrados en CSMS") { success in
            if success {
                Task {
                    await loadRooms()
                }
            }
        }
    }

    private func loadRooms() async {
        await MainActor.run {
            self.isLoading = true
        }

        do {
            let fetched = try await authManager.fetchChatRooms()
            await MainActor.run {
                self.rooms = fetched
                self.isLoading = false
            }
        } catch {
            print("Error loading chat rooms: \(error.localizedDescription)")
            await MainActor.run {
                self.isLoading = false
            }
        }
    }

    private func deleteRoom(_ room: ChatRoom) {
        Task {
            do {
                try await authManager.deleteChatRoom(roomId: room.id)
                await MainActor.run {
                    withAnimation {
                        self.rooms.removeAll { $0.id == room.id }
                    }
                }
            } catch {
                print("Error deleting room: \(error.localizedDescription)")
            }
        }
    }

    private func createGroup() {
        let name = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        isCreatingGroup = true
        Task {
            do {
                let _ = try await authManager.createGroupChat(name: name)
                await MainActor.run {
                    self.newGroupName = ""
                    self.isCreatingGroup = false
                    self.showCreateGroup = false
                }
                await loadRooms()
            } catch {
                print("Error creating group: \(error.localizedDescription)")
                await MainActor.run {
                    self.isCreatingGroup = false
                }
            }
        }
    }
}

// MARK: - Nuevo Mensaje Directo (DM) Sheet
struct NewDirectMessageSheetView: View {
    @EnvironmentObject var authManager: SupabaseManager
    @Binding var isPresented: Bool
    let onRoomReady: (ChatRoom) -> Void

    @State private var searchQuery: String = ""
    @State private var directoryUsers: [SupabaseManager.CSMSDirectoryUser] = []
    @State private var isSearching: Bool = true
    @State private var isOpeningDM: Bool = false
    @State private var errorMessage: String? = nil

    private var filteredUsers: [SupabaseManager.CSMSDirectoryUser] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return directoryUsers }
        return directoryUsers.filter { u in
            u.name.lowercased().contains(q) || (u.email?.lowercased().contains(q) == true)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ForkarTheme.bg.ignoresSafeArea()
                XtrapsBackground(strokeColor: ForkarTheme.accent.opacity(0.12)).ignoresSafeArea()

                VStack(spacing: 14) {
                    // Buscador por nombre o correo
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(ForkarTheme.textSub)
                        TextField("Buscar por nombre o correo CS ID...", text: $searchQuery)
                            .foregroundColor(ForkarTheme.text)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                            .onSubmit {
                                startDirectByManualQuery()
                            }
                        if !searchQuery.isEmpty {
                            Button(action: { searchQuery = "" }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(ForkarTheme.textSub)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(12)
                    .background(ForkarTheme.card)
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(ForkarTheme.border, lineWidth: 1))
                    .padding(.horizontal)

                    if let errorMessage = errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.red)
                            .padding(.horizontal)
                    }

                    if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button(action: startDirectByManualQuery) {
                            HStack(spacing: 8) {
                                if isOpeningDM {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "paperplane.fill")
                                    Text("Iniciar DM con \"\(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))\"")
                                        .lineLimit(1)
                                }
                            }
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(ForkarTheme.primaryGradient)
                            .cornerRadius(12)
                        }
                        .disabled(isOpeningDM)
                        .padding(.horizontal)
                    }

                    if isSearching {
                        Spacer()
                        ProgressView("Buscando miembros CS...")
                            .tint(ForkarTheme.accent)
                            .foregroundColor(ForkarTheme.textSub)
                        Spacer()
                    } else if filteredUsers.isEmpty {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "person.crop.circle.badge.magnifyingglass")
                                .font(.system(size: 38))
                                .foregroundColor(ForkarTheme.textSub)
                            Text("Escribe el correo o nombre del miembro arriba para abrir un chat directo.")
                                .font(.system(size: 13))
                                .foregroundColor(ForkarTheme.textSub)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 10) {
                                ForEach(filteredUsers) { candidate in
                                    Button(action: {
                                        openDM(with: candidate.id, name: candidate.name, avatar: candidate.avatar)
                                    }) {
                                        HStack(spacing: 12) {
                                            if let avatar = candidate.avatar, let url = URL(string: avatar) {
                                                AsyncImage(url: url) { img in
                                                    img.resizable().scaledToFill()
                                                } placeholder: {
                                                    CircleAvatarPlaceholder(initials: candidate.initials)
                                                }
                                                .frame(width: 42, height: 42)
                                                .clipShape(Circle())
                                            } else {
                                                CircleAvatarPlaceholder(initials: candidate.initials)
                                                    .frame(width: 42, height: 42)
                                            }

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(candidate.name)
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundColor(ForkarTheme.text)
                                                if let email = candidate.email, !email.isEmpty {
                                                    Text(email)
                                                        .font(.system(size: 12))
                                                        .foregroundColor(ForkarTheme.textSub)
                                                } else {
                                                    Text("Cifrado E2EE Directo")
                                                        .font(.system(size: 11, weight: .semibold))
                                                        .foregroundColor(.emerald)
                                                }
                                            }

                                            Spacer()

                                            Image(systemName: "bubble.right.fill")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundColor(ForkarTheme.accent)
                                        }
                                        .padding(12)
                                        .background(ForkarTheme.card)
                                        .cornerRadius(14)
                                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(ForkarTheme.border, lineWidth: 1))
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                    .disabled(isOpeningDM)
                                }
                            }
                            .padding(.horizontal)
                            .padding(.bottom, 16)
                        }
                    }
                }
                .padding(.top, 12)
            }
            .navigationTitle("Nuevo Chat Directo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") {
                        isPresented = false
                    }
                    .foregroundColor(ForkarTheme.textSub)
                }
            }
            .task {
                isSearching = true
                directoryUsers = await authManager.searchDirectoryUsers()
                isSearching = false
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 520, minHeight: 460, idealHeight: 540)
        #endif
    }

    private func openDM(with targetId: UUID, name: String, avatar: String?) {
        guard !isOpeningDM else { return }
        isOpeningDM = true
        errorMessage = nil
        Task {
            do {
                let room = try await authManager.getOrCreateDirectChat(
                    with: targetId,
                    targetUserName: name,
                    targetUserAvatar: avatar
                )
                await MainActor.run {
                    isOpeningDM = false
                    isPresented = false
                    onRoomReady(room)
                }
            } catch {
                await MainActor.run {
                    isOpeningDM = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func startDirectByManualQuery() {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isOpeningDM else { return }

        if let exact = filteredUsers.first {
            openDM(with: exact.id, name: exact.name, avatar: exact.avatar)
            return
        }

        isOpeningDM = true
        errorMessage = nil
        Task {
            do {
                if let found = try await authManager.findUserByEmail(email: q) {
                    let room = try await authManager.getOrCreateDirectChat(
                        with: found.id,
                        targetUserName: found.name,
                        targetUserAvatar: found.avatar
                    )
                    await MainActor.run {
                        isOpeningDM = false
                        isPresented = false
                        onRoomReady(room)
                    }
                } else {
                    await MainActor.run {
                        isOpeningDM = false
                        errorMessage = "No se encontró ningún usuario con \"\(q)\"."
                    }
                }
            } catch {
                await MainActor.run {
                    isOpeningDM = false
                    errorMessage = "No se encontró ningún usuario con \"\(q)\"."
                }
            }
        }
    }
}

struct ChatRoomRowView: View {
    @EnvironmentObject var authManager: SupabaseManager
    let room: ChatRoom
    @State private var displayName: String = ""
    @State private var initials: String = "?"
    @State private var avatarUrl: String? = nil

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                if room.is_group {
                    Circle()
                        .fill(ForkarTheme.card)
                        .frame(width: 48, height: 48)
                        .overlay(
                            Circle()
                                .stroke(ForkarTheme.border, lineWidth: 1.5)
                        )

                    Image(systemName: "person.3.fill")
                        .foregroundColor(ForkarTheme.accent)
                        .font(.system(size: 18, weight: .bold))
                } else {
                    if let urlString = avatarUrl ?? room.directContactAvatar,
                       let url = URL(string: urlString), !urlString.isEmpty {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 48, height: 48)
                                    .clipShape(Circle())
                            default:
                                fallbackAvatarView
                            }
                        }
                    } else {
                        fallbackAvatarView
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(displayName.isEmpty ? room.displayName : displayName)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(ForkarTheme.text)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9))
                        .foregroundColor(.emerald)
                    Text(room.is_group ? "Grupo E2EE" : "Chat Directo E2EE")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(ForkarTheme.textSub)
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(ForkarTheme.textSub)
        }
        .padding(16)
        .liquidGlass(cornerRadius: 16, glowColor: room.is_group ? ForkarTheme.accent : Color.purple)
        .onAppear {
            if !room.is_group {
                if let resolved = room.directContactName, !resolved.isEmpty {
                    self.displayName = resolved
                    self.avatarUrl = room.directContactAvatar
                    let parts = resolved.components(separatedBy: " ")
                    if parts.count >= 2, let f = parts.first?.first, let s = parts[1].first {
                        self.initials = "\(f)\(s)".uppercased()
                    } else {
                        self.initials = String(resolved.prefix(1)).uppercased()
                    }
                } else {
                    Task {
                        await loadPartnerInfo()
                    }
                }
            }
        }
    }

    private var fallbackAvatarView: some View {
        ZStack {
            Circle()
                .fill(ForkarTheme.primaryGradient)
                .frame(width: 48, height: 48)

            Text(initials.isEmpty ? room.initials : initials)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.white)
        }
    }

    private func loadPartnerInfo() async {
        do {
            let members = try await authManager.fetchRoomMembers(roomId: room.id)
            if let partner = members.first(where: { $0.user_id != authManager.currentUser?.id }),
               !partner.user_name.isEmpty {
                await MainActor.run {
                    self.displayName = partner.user_name
                    self.initials = partner.initials
                    self.avatarUrl = partner.user_avatar
                }
            }
        } catch {
            print("Error loading partner info: \(error.localizedDescription)")
        }
    }
}

struct CreateGroupSheetView: View {
    @Binding var isPresented: Bool
    @Binding var groupName: String
    @Binding var isCreating: Bool
    let onCreate: () -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                ForkarTheme.bg
                    .ignoresSafeArea()
                XtrapsBackground(strokeColor: ForkarTheme.accent.opacity(0.12))
                    .ignoresSafeArea()

                VStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Nombre del Grupo")
                            .font(.headline)
                            .foregroundColor(ForkarTheme.text)

                        TextField("Ej. Club de Lectura, Hacks, etc.", text: $groupName)
                            .padding()
                            .background(ForkarTheme.card)
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(ForkarTheme.border, lineWidth: 1)
                            )
                            .disabled(isCreating)
                    }
                    .padding(.horizontal)

                    Button(action: {
                        onCreate()
                    }) {
                        if isCreating {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        } else {
                            Text("Crear Grupo")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isCreating)
                    .padding(.horizontal)

                    Spacer()
                }
                .padding(.top, 24)
            }
            .navigationTitle("Nuevo Grupo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") {
                        isPresented = false
                    }
                    .foregroundColor(ForkarTheme.textSub)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 340, idealHeight: 380)
        #endif
    }
}

// MARK: - NavigationLazyView for On-Demand Detail Loading
struct NavigationLazyView<Content: View>: View {
    let build: () -> Content
    init(_ build: @autoclosure @escaping () -> Content) {
        self.build = build
    }
    var body: Content {
        build()
    }
}
