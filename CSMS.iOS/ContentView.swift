import SwiftUI
internal import Combine

enum CSMSNavItem: String, CaseIterable, Identifiable {
    case chats = "Mensajes"
    case account = "CS ID"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .chats: return "bubble.left.and.bubble.right.fill"
        case .account: return "person.badge.shield.checkmark.fill"
        }
    }

    var tag: Int {
        switch self {
        case .chats: return 0
        case .account: return 1
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var authManager: SupabaseManager
    @State private var selectedTab: Int = 0
    @State private var selectedItem: CSMSNavItem? = .chats
    @State private var deepLinkedRoom: ChatRoom? = nil
    @State private var showDeepLinkRoom: Bool = false

    #if os(macOS)
    var body: some View {
        splitLayout
            .frame(minWidth: 880, minHeight: 600)
            .tint(ForkarTheme.accent)
            .onOpenURL { url in
                handleIncomingDeepLink(url)
            }
            .sheet(isPresented: $showDeepLinkRoom) {
                if let room = deepLinkedRoom {
                    NavigationStack {
                        ChatRoomDetailView(room: room)
                            .environmentObject(authManager)
                    }
                    .frame(minWidth: 640, minHeight: 540)
                }
            }
    }
    #else
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                splitLayout
            } else {
                TabView(selection: $selectedTab) {
                    ChatsView()
                        .environmentObject(authManager)
                        .tabItem {
                            Label("Mensajes", systemImage: "bubble.left.and.bubble.right.fill")
                        }
                        .tag(0)

                    CSMSProfileView()
                        .environmentObject(authManager)
                        .tabItem {
                            Label("CS ID", systemImage: "person.badge.shield.checkmark.fill")
                        }
                        .tag(1)
                }
            }
        }
        .tint(ForkarTheme.accent)
        .onOpenURL { url in
            handleIncomingDeepLink(url)
        }
        .sheet(isPresented: $showDeepLinkRoom) {
            if let room = deepLinkedRoom {
                NavigationStack {
                    ChatRoomDetailView(room: room)
                        .environmentObject(authManager)
                }
            }
        }
    }
    #endif

    private var splitLayout: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9)
                            .fill(ForkarTheme.primaryGradient)
                            .frame(width: 32, height: 32)
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("CSMS")
                            .font(.system(size: 15, weight: .black))
                            .foregroundColor(ForkarTheme.text)
                        Text("E2EE Hardware")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.emerald)
                    }
                    Spacer()
                }
                .padding(16)

                Divider().background(ForkarTheme.border.opacity(0.5))

                List(selection: $selectedItem) {
                    ForEach(CSMSNavItem.allCases) { item in
                        NavigationLink(value: item) {
                            Label(item.rawValue, systemImage: item.icon)
                        }
                        .tag(item)
                    }
                }
                .listStyle(.sidebar)
            }
            .background(ForkarTheme.bg)
            .navigationSplitViewColumnWidth(min: 200, ideal: 225, max: 260)
        } detail: {
            switch selectedItem ?? .chats {
            case .chats:
                ChatsView()
                    .environmentObject(authManager)
            case .account:
                CSMSProfileView()
                    .environmentObject(authManager)
            }
        }
    }

    private func handleIncomingDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "csms" else { return }
        selectedTab = 0
        selectedItem = .chats

        let host = url.host?.lowercased() ?? ""
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)

        if host == "dm" {
            let userIdStr = components?.queryItems?.first(where: { $0.name == "userId" })?.value ?? ""
            let targetName = components?.queryItems?.first(where: { $0.name == "name" })?.value ?? "Contacto CS"
            let avatar = components?.queryItems?.first(where: { $0.name == "avatar" })?.value

            Task {
                guard authManager.isLoggedIn else { return }
                if let targetUUID = UUID(uuidString: userIdStr) {
                    if let room = try? await authManager.getOrCreateDirectChat(
                        with: targetUUID,
                        targetUserName: targetName,
                        targetUserAvatar: avatar
                    ) {
                        self.deepLinkedRoom = room
                        self.showDeepLinkRoom = true
                    }
                } else if !targetName.isEmpty, let found = try? await authManager.findUserByName(name: targetName) {
                    if let room = try? await authManager.getOrCreateDirectChat(
                        with: found.id,
                        targetUserName: targetName,
                        targetUserAvatar: found.avatar
                    ) {
                        self.deepLinkedRoom = room
                        self.showDeepLinkRoom = true
                    }
                }
            }
        } else if host == "room" {
            let roomIdStr = url.lastPathComponent
            guard let roomUUID = UUID(uuidString: roomIdStr) else { return }
            Task {
                if let rooms = try? await authManager.fetchChatRooms(),
                   let found = rooms.first(where: { $0.id == roomUUID }) {
                    self.deepLinkedRoom = found
                    self.showDeepLinkRoom = true
                }
            }
        }
    }
}
