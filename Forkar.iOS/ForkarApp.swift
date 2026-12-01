import SwiftUI
internal import Combine

#if canImport(FirebaseCore)
import FirebaseCore
#endif

// MARK: - Gestor de Acciones Rápidas y Deep Links Validados (Universal Links: apple-app-site-association)
enum ForkarHaptics {
    static func lightImpact() {
        #if os(iOS)
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        #endif
    }
}

enum ForkarDeepLinkValidator {
    static let siteAssociationURL = "https://cokistudios.com/.well-known/apple-app-site-association"
    private static let allowedUniversalHosts: Set<String> = ["cokistudios.com", "www.cokistudios.com"]
    private static let allowedShortcutRoutes: [String: String] = [
        "ecoscan": "com.cokistudios.forkar.ecoscan",
        "dynamicisland": "com.cokistudios.forkar.dynamicisland",
        "stopisland": "com.cokistudios.forkar.stopisland",
        "ecohub": "com.cokistudios.forkar.ecohub"
    ]

    static func resolveQuickAction(from url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "https" {
            // Verified via https://cokistudios.com/.well-known/apple-app-site-association
            guard let host = url.host?.lowercased(), allowedUniversalHosts.contains(host) else { return nil }
            let cleanKey = url.lastPathComponent.lowercased().filter { $0.isLetter || $0.isNumber }
            return allowedShortcutRoutes[cleanKey]
        } else if scheme == "forkar" {
            let routeKey = (url.host ?? url.lastPathComponent).lowercased().filter { $0.isLetter || $0.isNumber }
            return allowedShortcutRoutes[routeKey]
        }
        return nil
    }
}

class QuickActionManager: ObservableObject {
    static let shared = QuickActionManager()
    @Published var actionType: String? = nil
}

#if os(macOS)
class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if canImport(FirebaseCore)
        FirebaseApp.configure()
        #endif
    }
}
#else
class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        #if canImport(FirebaseCore)
        FirebaseApp.configure()
        #endif
        
        if let shortcutItem = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
            QuickActionManager.shared.actionType = shortcutItem.type
        }
        return true
    }
}
#endif

@main
struct ForkarApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    #else
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    #endif

    @StateObject private var authManager = SupabaseManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(authManager)
                .onOpenURL { incomingURL in
                    if let action = ForkarDeepLinkValidator.resolveQuickAction(from: incomingURL) {
                        ForkarHaptics.lightImpact()
                        QuickActionManager.shared.actionType = action
                    }
                }
                .onAppear {
                    #if os(iOS)
                    ForkarWatchSyncManager.shared.activate()
                    if let user = authManager.currentUser {
                        let displayName = user.email?.components(separatedBy: "@").first?.capitalized ?? "Miembro Coki"
                        ForkarWatchSyncManager.shared.syncUserProfile(
                            name: displayName,
                            email: user.email ?? "",
                            userId: user.id.uuidString
                        )
                    }
                    #endif
                }
        }
        #if os(macOS)
        .defaultSize(width: 1080, height: 720)
        .commands {
            SidebarCommands()
        }
        #endif
    }
}
