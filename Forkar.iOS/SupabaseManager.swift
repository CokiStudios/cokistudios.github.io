import Foundation
internal import Combine
import AuthenticationServices
import CryptoKit
import Security
#if canImport(Logto) && canImport(LogtoClient)
import Logto
import LogtoClient
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Keychain Secure Token Helper
enum ForkarKeychainHelper {
    private static let service = "com.cokistudios.Forkar.auth"

    static func save(_ value: String, account: String) {
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Auth Response Structs
struct SupabaseAuthResponse: Codable {
    let access_token: String
    let token_type: String
    let expires_in: Int
    let refresh_token: String
    let user: SupabaseUser
}

struct LogtoBridgeAuthResponse: Codable {
    let success: Bool
    let bridge_mode: String?
    let warning: String?
    let access_token: String?
    let refresh_token: String?
    let token_type: String?
    let expires_in: Int?
    let user: SupabaseUser?
    let logto_sub: String?
    let error: String?
}

struct LogtoOIDCTokenResponse: Codable {
    let access_token: String?
    let id_token: String?
    let refresh_token: String?
    let expires_in: Int?
    let token_type: String?
    let error: String?
    let error_description: String?
}

struct SupabaseUser: Codable, Identifiable {
    let id: UUID
    let email: String?
    let user_metadata: UserMetadata?
    
    struct UserMetadata: Codable {
        let full_name: String?
        let name: String?
        let avatar_url: String?
        let picture: String?
        let company: String?
        let role: String?
    }
    
    var resolvedName: String {
        if let fullName = user_metadata?.full_name?.trimmingCharacters(in: .whitespacesAndNewlines), !fullName.isEmpty {
            return fullName
        }
        if let name = user_metadata?.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        if let rawEmail = email?.lowercased(),
           rawEmail.hasSuffix("@privaterelay.appleid.com") || rawEmail.hasSuffix("@private.icloud.com") {
            return "Miembro CS"
        }
        if let emailName = email?.components(separatedBy: "@").first, !emailName.isEmpty {
            return emailName.capitalized
        }
        return ""
    }
    
    var resolvedAvatarUrl: String? {
        user_metadata?.avatar_url ?? user_metadata?.picture
    }
    
    var initials: String {
        let name = resolvedName
        if name.isEmpty { return "?" }
        let parts = name.components(separatedBy: " ")
        if parts.count >= 2, let first = parts.first?.first, let second = parts[1].first {
            return "\(first)\(second)".uppercased()
        }
        return String(name.prefix(1)).uppercased()
    }
}

// MARK: - Supabase Manager
class SupabaseManager: ObservableObject {
    static let shared = SupabaseManager()
    static let appVersion = "2.0"
    static let buildNumber = "2"
    static let privacyPolicyURL = URL(string: "https://cokistudios.com/privacy.html")!
    static let termsOfUseURL = URL(string: "https://cokistudios.com/terms.html")!
    static let accountDeletionWebURL = URL(string: "https://cokistudios.com/privacy.html#delete-account")!
    static let moderationSupportURL = URL(string: "https://cokistudios.com/moderation.html")!
    
    let baseURL = "https://cmkumxprmmhuinxfppxl.supabase.co"
    let anonKey = "sb_publishable_DTeo6ttcqArlWidsQPN46g_Xl2yhD59"
    let logtoEndpoint = "https://lz8zq0.logto.app"
    let logtoAppId = "hpfvd713gykmase1zikrz"
    let logtoRedirectURI = "forkar://auth-callback"
    let logtoPostLogoutURI = "forkar://sign-out"
    let logtoBridgeURL = URL(string: "https://cokistudios.com/api/auth/logto-bridge")!
    #if canImport(Logto) && canImport(LogtoClient)
    let logtoClient: LogtoClient?
    #endif
    private var activeWebAuthSession: ASWebAuthenticationSession? = nil
    
    @Published var blockedUserIds: Set<UUID> = [] {
        didSet {
            let raw = blockedUserIds.map { $0.uuidString.lowercased() }
            UserDefaults.standard.set(raw, forKey: "forkar_blocked_user_ids")
        }
    }

    @Published var currentUser: SupabaseUser? = nil {
        didSet {
            if let user = currentUser {
                if let data = try? JSONEncoder().encode(user) {
                    UserDefaults.standard.set(data, forKey: "supabase_current_user")
                }
            } else {
                UserDefaults.standard.removeObject(forKey: "supabase_current_user")
            }
        }
    }
    @Published var sessionToken: String? = nil {
        didSet {
            if let token = sessionToken {
                ForkarKeychainHelper.save(token, account: "supabase_session_token")
                UserDefaults.standard.removeObject(forKey: "supabase_session_token")
            } else {
                ForkarKeychainHelper.delete(account: "supabase_session_token")
                UserDefaults.standard.removeObject(forKey: "supabase_session_token")
            }
        }
    }
    
    var isLoggedIn: Bool {
        sessionToken != nil
    }

    var logtoDisplayName: String? {
        #if canImport(Logto) && canImport(LogtoClient)
        if let claimsName = try? logtoClient?.getIdTokenClaims().name,
           !claimsName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return claimsName
        }
        #endif
        return currentUser?.resolvedName
    }
    
    // MARK: - Device Hash Persistence Logic
    var deviceHash: String {
        if let existing = UserDefaults.standard.string(forKey: "forkar_device_hash") {
            return existing
        }
        let newHash = UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.prefix(8)
        UserDefaults.standard.set(newHash, forKey: "forkar_device_hash")
        return String(newHash)
    }
    
    private init() {
        #if canImport(Logto) && canImport(LogtoClient)
        if let config = try? LogtoConfig(
            endpoint: "https://lz8zq0.logto.app/",
            appId: "hpfvd713gykmase1zikrz",
            scopes: [UserScope.email.rawValue, UserScope.profile.rawValue]
        ) {
            self.logtoClient = LogtoClient(useConfig: config)
        } else {
            self.logtoClient = nil
        }
        #endif

        // 0. Cargar lista de usuarios bloqueados (UGC Guideline 1.2)
        if let savedBlocked = UserDefaults.standard.stringArray(forKey: "forkar_blocked_user_ids") {
            self.blockedUserIds = Set(savedBlocked.compactMap { UUID(uuidString: $0) })
        }

        // 1. Cargar sesión desde Keychain (con migración transparente desde UserDefaults)
        if let keychainToken = ForkarKeychainHelper.read(account: "supabase_session_token") {
            self.sessionToken = keychainToken
        } else if let legacyToken = UserDefaults.standard.string(forKey: "supabase_session_token") {
            self.sessionToken = legacyToken
            ForkarKeychainHelper.save(legacyToken, account: "supabase_session_token")
            UserDefaults.standard.removeObject(forKey: "supabase_session_token")
        }

        if let data = UserDefaults.standard.data(forKey: "supabase_current_user") {
            self.currentUser = try? JSONDecoder().decode(SupabaseUser.self, from: data)
        }
        
        // 2. Verificar restauración automática mediante Refresh Token de Logto o Device Hash si la sesión local expiró
        if self.sessionToken == nil {
            Task {
                let refreshedLogto = await self.refreshLogtoSessionIfNeeded()
                if !refreshedLogto {
                    await self.restoreSessionFromDeviceHash()
                }
            }
        }
    }
    
    // MARK: - Request Builder
    private func makeRequest(path: String, method: String = "GET", body: Data? = nil, queryItems: [URLQueryItem] = []) -> URLRequest {
        var components = URLComponents(string: "\(baseURL)\(path)")!
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        
        if let token = sessionToken, !token.hasPrefix("sb_publishable_") {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else if !anonKey.hasPrefix("sb_") {
            request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        }
        
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("return=representation", forHTTPHeaderField: "Prefer")
            request.httpBody = body
        }
        
        return request
    }
    
    private func verifyResponse(data: Data, response: URLResponse) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid server response"])
        }
        
        if !(200...299).contains(httpResponse.statusCode) {
            if let errorObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let msg = errorObj["message"] as? String ?? errorObj["msg"] as? String ?? errorObj["error_description"] as? String ?? "HTTP Error \(httpResponse.statusCode)"
                
                if httpResponse.statusCode == 401 || msg.lowercased().contains("jwt") {
                    Task {
                        let refreshed = await self.refreshLogtoSessionIfNeeded()
                        if !refreshed {
                            self.logout()
                            await self.restoreSessionFromDeviceHash()
                        }
                    }
                }
                
                throw NSError(domain: "SupabaseManager", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
            }
            
            if httpResponse.statusCode == 401 {
                Task {
                    let refreshed = await self.refreshLogtoSessionIfNeeded()
                    if !refreshed {
                        self.logout()
                        await self.restoreSessionFromDeviceHash()
                    }
                }
            }
            throw NSError(domain: "SupabaseManager", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "Request failed with status code \(httpResponse.statusCode)"])
        }
    }
    
    func bindDeviceHash(userId: UUID, email: String) async {
        let path = "/rest/v1/user_device_hashes"
        let queryItems = [URLQueryItem(name: "on_conflict", value: "device_hash")]
        let bodyJson: [String: Any] = [
            "device_hash": deviceHash,
            "user_id": userId.uuidString.lowercased(),
            "user_email": email
        ]
        if let bodyData = try? JSONSerialization.data(withJSONObject: bodyJson) {
            let request = makeRequest(path: path, method: "POST", body: bodyData, queryItems: queryItems)
            _ = try? await URLSession.shared.data(for: request)
        }
    }
    
    func unbindDeviceHash() async {
        let currentHash = deviceHash
        let path = "/rest/v1/user_device_hashes"
        let queryItems = [URLQueryItem(name: "device_hash", value: "eq.\(currentHash)")]
        let request = makeRequest(path: path, method: "DELETE", queryItems: queryItems)
        _ = try? await URLSession.shared.data(for: request)
    }
    
    func restoreSessionFromDeviceHash() async {
        let currentHash = deviceHash
        let path = "/rest/v1/user_device_hashes"
        let queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "device_hash", value: "eq.\(currentHash)")
        ]
        let request = makeRequest(path: path, queryItems: queryItems)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let record = json.first,
              let userIdStr = record["user_id"] as? String,
              let userId = UUID(uuidString: userIdStr),
              let email = record["user_email"] as? String else {
            return
        }
        
        let restoredUser = SupabaseUser(
            id: userId,
            email: email,
            user_metadata: SupabaseUser.UserMetadata(
                full_name: email.components(separatedBy: "@").first?.capitalized ?? "Usuario",
                name: email.components(separatedBy: "@").first?.capitalized ?? "Usuario",
                avatar_url: nil,
                picture: nil,
                company: "Coki Studios",
                role: "user"
            )
        )
        
        await MainActor.run {
            self.currentUser = restoredUser
            self.sessionToken = "device_hash_session_\(currentHash.prefix(16))"
        }
    }
    
    // MARK: - Authentication API
    func login(email: String, password: String) async throws {
        let path = "/auth/v1/token"
        let queryItems = [URLQueryItem(name: "grant_type", value: "password")]
        let bodyJson = ["email": email, "password": password]
        let bodyData = try JSONSerialization.data(withJSONObject: bodyJson)
        
        let request = makeRequest(path: path, method: "POST", body: bodyData, queryItems: queryItems)
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid server response"])
        }
        
        if httpResponse.statusCode != 200 {
            if let errorObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let desc = errorObj["error_description"] as? String {
                throw NSError(domain: "SupabaseManager", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: desc])
            }
            throw NSError(domain: "SupabaseManager", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "Authentication failed (\(httpResponse.statusCode))"])
        }
        
        let authResponse = try JSONDecoder().decode(SupabaseAuthResponse.self, from: data)
        await MainActor.run {
            self.currentUser = authResponse.user
            self.sessionToken = authResponse.access_token
        }
        
        // Vincular el Hash único de este dispositivo a la cuenta que acaba de iniciar sesión
        await bindDeviceHash(userId: authResponse.user.id, email: email)
    }
    
    func signUp(email: String, password: String, name: String, company: String? = nil) async throws {
        let path = "/auth/v1/signup"
        
        var metadataJson: [String: Any] = [
            "full_name": name,
            "name": name,
            "role": "user"
        ]
        
        if let comp = company, !comp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            metadataJson["company"] = comp
        } else {
            metadataJson["company"] = "Coki Studios"
        }
        
        let bodyJson: [String: Any] = [
            "email": email,
            "password": password,
            "options": [
                "data": metadataJson,
                "email_redirect_to": "https://cokistudios.github.io/coki-confirm.html"
            ]
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: bodyJson)
        
        let request = makeRequest(path: path, method: "POST", body: bodyData)
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid server response"])
        }
        
        if httpResponse.statusCode != 200 && httpResponse.statusCode != 201 {
            if let errorObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let desc = errorObj["msg"] as? String {
                throw NSError(domain: "SupabaseManager", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: desc])
            }
            throw NSError(domain: "SupabaseManager", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "Registration failed (\(httpResponse.statusCode))"])
        }
        
        try await login(email: email, password: password)
    }

    func resetPassword(email: String) async throws {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanEmail.isEmpty else {
            throw NSError(domain: "SupabaseManager", code: 400, userInfo: [NSLocalizedDescriptionKey: "Ingresa tu correo electrónico para recuperar tu contraseña."])
        }
        let bodyData = try JSONSerialization.data(withJSONObject: ["email": cleanEmail])
        let request = makeRequest(path: "/auth/v1/recover", method: "POST", body: bodyData)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
    }
    
    func logout() {
        Task {
            // Desvincular el hash del dispositivo y limpiar credenciales de Logto SDK sin abrir navegador
            await unbindDeviceHash()
            #if canImport(Logto) && canImport(LogtoClient)
            _ = await self.logtoClient?.clearCredentials()
            #endif
        }
        DispatchQueue.main.async {
            self.currentUser = nil
            self.sessionToken = nil
            ForkarKeychainHelper.delete(account: "supabase_session_token")
            ForkarKeychainHelper.delete(account: "logto_refresh_token")
            ForkarKeychainHelper.delete(account: "logto_id_token")
            UserDefaults.standard.removeObject(forKey: "supabase_session_token")
            UserDefaults.standard.removeObject(forKey: "supabase_current_user")
        }
    }

    @MainActor
    func signOutFromCSID() async {
        let idTokenHint = ForkarKeychainHelper.read(account: "logto_id_token")
        let hadKeychainLogto = (idTokenHint?.isEmpty == false) || (ForkarKeychainHelper.read(account: "logto_refresh_token")?.isEmpty == false)

        await unbindDeviceHash()

        #if canImport(Logto) && canImport(LogtoClient) && os(iOS)
        if let client = logtoClient, client.isAuthenticated {
            _ = await client.signOut(postLogoutRedirectUri: logtoPostLogoutURI)
        } else if hadKeychainLogto {
            await performFederatedBrowserSignOut(idTokenHint: idTokenHint)
        }
        #else
        #if canImport(Logto) && canImport(LogtoClient)
        _ = await logtoClient?.clearCredentials()
        #endif
        if hadKeychainLogto {
            await performFederatedBrowserSignOut(idTokenHint: idTokenHint)
        }
        #endif

        self.currentUser = nil
        self.sessionToken = nil
        ForkarKeychainHelper.delete(account: "supabase_session_token")
        ForkarKeychainHelper.delete(account: "logto_refresh_token")
        ForkarKeychainHelper.delete(account: "logto_id_token")
        UserDefaults.standard.removeObject(forKey: "supabase_session_token")
        UserDefaults.standard.removeObject(forKey: "supabase_current_user")
    }

    @MainActor
    private func performFederatedBrowserSignOut(idTokenHint: String?) async {
        var components = URLComponents(string: "\(logtoEndpoint)/oidc/session/end")
        var items: [URLQueryItem] = [
            URLQueryItem(name: "client_id", value: logtoAppId),
            URLQueryItem(name: "post_logout_redirect_uri", value: logtoPostLogoutURI)
        ]
        if let hint = idTokenHint, !hint.isEmpty {
            items.append(URLQueryItem(name: "id_token_hint", value: hint))
        }
        components?.queryItems = items
        guard let endURL = components?.url else { return }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let session = ASWebAuthenticationSession(url: endURL, callbackURLScheme: "forkar") { [weak self] _, _ in
                self?.activeWebAuthSession = nil
                continuation.resume()
            }
            session.presentationContextProvider = PresentationAnchorProvider.shared
            session.prefersEphemeralWebBrowserSession = false
            self.activeWebAuthSession = session
            if !session.start() {
                self.activeWebAuthSession = nil
                continuation.resume()
            }
        }
    }

    // MARK: - In-App Account & Data Deletion (Apple Guideline 5.1.1(v))
    @MainActor
    func deleteAccount() async throws {
        guard let user = currentUser else {
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "Inicia sesión para eliminar tu cuenta."])
        }

        let uid = user.id.uuidString.lowercased()

        // 1. Eliminar registros de dispositivo vinculados para evitar auto-restauración
        let allHashesReq = makeRequest(
            path: "/rest/v1/user_device_hashes",
            method: "DELETE",
            queryItems: [URLQueryItem(name: "user_id", value: "eq.\(uid)")]
        )
        _ = try? await URLSession.shared.data(for: allHashesReq)
        await unbindDeviceHash()

        // 2. Eliminar datos generados por el usuario en tablas de Forkar, Eco Hub y CSMS
        let userOwnedDeletions: [(path: String, field: String)] = [
            ("/rest/v1/social_likes", "user_id"),
            ("/rest/v1/social_follows", "follower_id"),
            ("/rest/v1/social_follows", "following_id"),
            ("/rest/v1/social_comments", "user_id"),
            ("/rest/v1/social_posts", "user_id"),
            ("/rest/v1/forkman_user_eco", "user_id"),
            ("/rest/v1/chat_room_members", "user_id"),
            ("/rest/v1/chat_messages", "user_id")
        ]

        for item in userOwnedDeletions {
            let delReq = makeRequest(
                path: item.path,
                method: "DELETE",
                queryItems: [URLQueryItem(name: item.field, value: "eq.\(uid)")]
            )
            _ = try? await URLSession.shared.data(for: delReq)
        }

        // 3. Invocar RPC de borrado de identidad en Supabase Auth si está habilitado en backend
        if let emptyBody = try? JSONSerialization.data(withJSONObject: [:] as [String: Any]) {
            let rpcReq = makeRequest(path: "/rest/v1/rpc/delete_user_account", method: "POST", body: emptyBody)
            _ = try? await URLSession.shared.data(for: rpcReq)
        }

        // 4. Revocar sesión activa en Supabase Auth
        let logoutReq = makeRequest(path: "/auth/v1/logout", method: "POST")
        _ = try? await URLSession.shared.data(for: logoutReq)

        // 5. Purgar credenciales seguras (Keychain + Logto SDK), caché local y rotar el Device Hash
        #if canImport(Logto) && canImport(LogtoClient)
        _ = await logtoClient?.clearCredentials()
        #endif
        ForkarKeychainHelper.delete(account: "supabase_session_token")
        ForkarKeychainHelper.delete(account: "logto_refresh_token")
        ForkarKeychainHelper.delete(account: "logto_id_token")
        let freshDeviceHash = UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.prefix(8)
        UserDefaults.standard.set(String(freshDeviceHash), forKey: "forkar_device_hash")
        UserDefaults.standard.removeObject(forKey: "supabase_session_token")
        UserDefaults.standard.removeObject(forKey: "supabase_current_user")
        UserDefaults.standard.removeObject(forKey: "forkar_eco_points")
        UserDefaults.standard.removeObject(forKey: "forkar_co2_saved")

        self.currentUser = nil
        self.sessionToken = nil
    }
    
    // MARK: - Categories API
    func fetchCategories() async throws -> [Category] {
        let path = "/rest/v1/social_categories"
        let queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "name.asc")
        ]
        
        let request = makeRequest(path: path, queryItems: queryItems)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
        return try JSONDecoder().decode([Category].self, from: data)
    }
    
    // MARK: - Posts API
    func fetchPosts(categoryId: UUID? = nil, query: String? = nil, userId: UUID? = nil) async throws -> [Post] {
        let path = "/rest/v1/social_posts"
        var queryItems = [
            URLQueryItem(name: "select", value: "*,category:social_categories(id,name,slug,color)"),
            URLQueryItem(name: "order", value: "created_at.desc")
        ]
        
        if let catId = categoryId {
            queryItems.append(URLQueryItem(name: "category_id", value: "eq.\(catId.uuidString.lowercased())"))
        }
        if let uId = userId {
            queryItems.append(URLQueryItem(name: "user_id", value: "eq.\(uId.uuidString.lowercased())"))
        }
        if let searchQuery = query, !searchQuery.isEmpty {
            queryItems.append(URLQueryItem(name: "or", value: "(title.ilike.*\(searchQuery)*,content.ilike.*\(searchQuery)*)"))
        }
        
        let request = makeRequest(path: path, queryItems: queryItems)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
        
        if let jsonStr = String(data: data, encoding: .utf8) {
            print("Posts Response JSON: \(jsonStr)")
        }
        
        let decoded = try JSONDecoder().decode([Post].self, from: data)
        guard !blockedUserIds.isEmpty else { return decoded }
        return decoded.filter { !blockedUserIds.contains($0.user_id) }
    }
    
    func createPost(title: String, content: String, categoryId: UUID, imageUrl: String? = nil, videoUrl: String? = nil) async throws -> Post {
        guard let user = currentUser else {
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "Inicia sesión para publicar"])
        }
        
        let path = "/rest/v1/social_posts"
        let authorName = user.user_metadata?.full_name ?? user.user_metadata?.name ?? user.email?.components(separatedBy: "@").first ?? "Usuario"
        let authorAvatar = user.user_metadata?.avatar_url ?? user.user_metadata?.picture
        
        var bodyJson: [String: Any] = [
            "user_id": user.id.uuidString.lowercased(),
            "author_name": authorName,
            "title": title,
            "content": content,
            "category_id": categoryId.uuidString.lowercased()
        ]
        
        if let avatar = authorAvatar {
            bodyJson["author_avatar"] = avatar
        }
        if let img = imageUrl, !img.isEmpty {
            bodyJson["image_url"] = img
        }
        if let vid = videoUrl, !vid.isEmpty {
            bodyJson["video_url"] = vid
        }
        
        let bodyData = try JSONSerialization.data(withJSONObject: bodyJson)
        let request = makeRequest(path: path, method: "POST", body: bodyData)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
        
        let posts = try JSONDecoder().decode([Post].self, from: data)
        guard let newPost = posts.first else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Error al crear la publicación"])
        }
        return newPost
    }
    
    func deletePost(postId: UUID) async throws {
        let path = "/rest/v1/social_posts"
        let queryItems = [URLQueryItem(name: "id", value: "eq.\(postId.uuidString.lowercased())")]
        
        let request = makeRequest(path: path, method: "DELETE", queryItems: queryItems)
        let (_, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Error al borrar la publicación"])
        }
    }
    
    // MARK: - Comments API
    func fetchComments(postId: UUID) async throws -> [Comment] {
        let path = "/rest/v1/social_comments"
        let queryItems = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "post_id", value: "eq.\(postId.uuidString.lowercased())"),
            URLQueryItem(name: "order", value: "created_at.asc")
        ]
        
        let request = makeRequest(path: path, queryItems: queryItems)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
        let decoded = try JSONDecoder().decode([Comment].self, from: data)
        guard !blockedUserIds.isEmpty else { return decoded }
        return decoded.filter { !blockedUserIds.contains($0.user_id) }
    }
    
    func createComment(postId: UUID, content: String) async throws -> Comment {
        guard let user = currentUser else {
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "Inicia sesión para comentar"])
        }
        
        let path = "/rest/v1/social_comments"
        let authorName = user.user_metadata?.full_name ?? user.user_metadata?.name ?? user.email?.components(separatedBy: "@").first ?? "Usuario"
        let authorAvatar = user.user_metadata?.avatar_url ?? user.user_metadata?.picture
        
        var bodyJson: [String: Any] = [
            "post_id": postId.uuidString.lowercased(),
            "user_id": user.id.uuidString.lowercased(),
            "author_name": authorName,
            "content": content
        ]
        
        if let avatar = authorAvatar {
            bodyJson["author_avatar"] = avatar
        }
        
        let bodyData = try JSONSerialization.data(withJSONObject: bodyJson)
        let request = makeRequest(path: path, method: "POST", body: bodyData)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
        
        let comments = try JSONDecoder().decode([Comment].self, from: data)
        guard let newComment = comments.first else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Error al publicar comentario"])
        }
        return newComment
    }
    
    // MARK: - Likes API
    func checkIfLiked(postId: UUID) async throws -> Bool {
        guard let user = currentUser else { return false }
        
        let path = "/rest/v1/social_likes"
        let queryItems = [
            URLQueryItem(name: "select", value: "id"),
            URLQueryItem(name: "post_id", value: "eq.\(postId.uuidString.lowercased())"),
            URLQueryItem(name: "user_id", value: "eq.\(user.id.uuidString.lowercased())")
        ]
        
        let request = makeRequest(path: path, queryItems: queryItems)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
        
        if let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            return !list.isEmpty
        }
        return false
    }
    
    func toggleLike(postId: UUID) async throws -> Bool {
        guard let user = currentUser else {
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "Inicia sesión para dar like"])
        }
        
        let alreadyLiked = try await checkIfLiked(postId: postId)
        let path = "/rest/v1/social_likes"
        
        if alreadyLiked {
            let queryItems = [
                URLQueryItem(name: "post_id", value: "eq.\(postId.uuidString.lowercased())"),
                URLQueryItem(name: "user_id", value: "eq.\(user.id.uuidString.lowercased())")
            ]
            let request = makeRequest(path: path, method: "DELETE", queryItems: queryItems)
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Error al quitar like"])
            }
            return false
        } else {
            let bodyJson = [
                "post_id": postId.uuidString.lowercased(),
                "user_id": user.id.uuidString.lowercased()
            ]
            let bodyData = try JSONSerialization.data(withJSONObject: bodyJson)
            let request = makeRequest(path: path, method: "POST", body: bodyData)
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Error al dar like"])
            }
            return true
        }
    }
    
    // MARK: - Follows API
    func checkFollowStatus(targetUserId: UUID) async throws -> Bool {
        guard let user = currentUser else { return false }
        if user.id == targetUserId { return false }
        
        let path = "/rest/v1/social_follows"
        let queryItems = [
            URLQueryItem(name: "select", value: "id"),
            URLQueryItem(name: "follower_id", value: "eq.\(user.id.uuidString.lowercased())"),
            URLQueryItem(name: "following_id", value: "eq.\(targetUserId.uuidString.lowercased())")
        ]
        
        let request = makeRequest(path: path, queryItems: queryItems)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
        
        if let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            return !list.isEmpty
        }
        return false
    }
    
    func getFollowStats(userId: UUID) async throws -> (followers: Int, following: Int) {
        let path = "/rest/v1/social_follows"
        
        // Followers count
        let followersRequest = makeRequest(path: path, queryItems: [
            URLQueryItem(name: "select", value: "id"),
            URLQueryItem(name: "following_id", value: "eq.\(userId.uuidString.lowercased())")
        ])
        let (followersData, followersResponse) = try await URLSession.shared.data(for: followersRequest)
        try verifyResponse(data: followersData, response: followersResponse)
        let followersCount = (try? JSONSerialization.jsonObject(with: followersData) as? [[String: Any]])?.count ?? 0
        
        // Following count
        let followingRequest = makeRequest(path: path, queryItems: [
            URLQueryItem(name: "select", value: "id"),
            URLQueryItem(name: "follower_id", value: "eq.\(userId.uuidString.lowercased())")
        ])
        let (followingData, followingResponse) = try await URLSession.shared.data(for: followingRequest)
        try verifyResponse(data: followingData, response: followingResponse)
        let followingCount = (try? JSONSerialization.jsonObject(with: followingData) as? [[String: Any]])?.count ?? 0
        
        return (followersCount, followingCount)
    }
    
    func toggleFollow(targetUserId: UUID) async throws -> Bool {
        guard let user = currentUser else {
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "Inicia sesión para seguir"])
        }
        if user.id == targetUserId {
            throw NSError(domain: "SupabaseManager", code: 400, userInfo: [NSLocalizedDescriptionKey: "No puedes seguirte a ti mismo"])
        }
        
        let following = try await checkFollowStatus(targetUserId: targetUserId)
        let path = "/rest/v1/social_follows"
        
        if following {
            let queryItems = [
                URLQueryItem(name: "follower_id", value: "eq.\(user.id.uuidString.lowercased())"),
                URLQueryItem(name: "following_id", value: "eq.\(targetUserId.uuidString.lowercased())")
            ]
            let request = makeRequest(path: path, method: "DELETE", queryItems: queryItems)
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Error al dejar de seguir"])
            }
            return false
        } else {
            let bodyJson = [
                "follower_id": user.id.uuidString.lowercased(),
                "following_id": targetUserId.uuidString.lowercased()
            ]
            let bodyData = try JSONSerialization.data(withJSONObject: bodyJson)
            let request = makeRequest(path: path, method: "POST", body: bodyData)
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
                throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Error al seguir"])
            }
            return true
        }
    }
    
    // MARK: - CS ID Logto OIDC PKCE + Worker Bridge API
    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func randomSecureBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        if status == errSecSuccess {
            return Data(bytes)
        }
        return Data((0..<count).map { _ in UInt8.random(in: 0...255) })
    }

    private static func formURLEncodedData(_ fields: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = fields.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }

    @MainActor
    func signInWithLogto(
        directSignIn: String? = nil,
        firstScreen: String? = nil,
        identifier: String? = nil,
        loginHint: String? = nil
    ) async throws {
        let cleanHint: String? = {
            guard let trimmed = loginHint?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
                return nil
            }
            return trimmed
        }()

        #if canImport(Logto) && canImport(LogtoClient) && os(iOS)
        if let client = logtoClient {
            var extraParams: [String: String] = [
                "confirm_redirect_policy": "password"
            ]
            if let screen = firstScreen, !screen.isEmpty {
                extraParams["first_screen"] = screen
            }
            if let ident = identifier, !ident.isEmpty {
                extraParams["identifier"] = ident
            }

            var directOptions: LogtoCore.DirectSignInOptions? = nil
            if let direct = directSignIn, direct.hasPrefix("social:") {
                let target = String(direct.dropFirst("social:".count))
                if !target.isEmpty {
                    directOptions = LogtoCore.DirectSignInOptions(method: .social, target: target)
                }
            }

            try await client.signInWithBrowser(
                redirectUri: logtoRedirectURI,
                loginHint: cleanHint,
                directSignIn: directOptions,
                extraParams: extraParams
            )

            let sdkAccessToken = try? await client.getAccessToken(for: nil)
            try await completeLogtoBridgeExchange(
                idToken: client.idToken,
                accessToken: sdkAccessToken,
                refreshToken: client.refreshToken
            )
            return
        }
        #endif

        let codeVerifier = Self.base64URLEncode(Self.randomSecureBytes(count: 32))
        let challengeDigest = SHA256.hash(data: Data(codeVerifier.utf8))
        let codeChallenge = Self.base64URLEncode(Data(challengeDigest))
        let expectedState = Self.base64URLEncode(Self.randomSecureBytes(count: 18))

        var authComponents = URLComponents(string: "\(logtoEndpoint)/oidc/auth")!
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "client_id", value: logtoAppId),
            URLQueryItem(name: "redirect_uri", value: logtoRedirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid profile email offline_access"),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: expectedState),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "confirm_redirect_policy", value: "password")
        ]
        if let direct = directSignIn, !direct.isEmpty {
            queryItems.append(URLQueryItem(name: "direct_sign_in", value: direct))
        }
        if let screen = firstScreen, !screen.isEmpty {
            queryItems.append(URLQueryItem(name: "first_screen", value: screen))
        }
        if let ident = identifier, !ident.isEmpty {
            queryItems.append(URLQueryItem(name: "identifier", value: ident))
        }
        if let hint = cleanHint {
            queryItems.append(URLQueryItem(name: "login_hint", value: hint))
        }
        authComponents.queryItems = queryItems

        guard let authURL = authComponents.url else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "URL de autorización CS ID inválida"])
        }

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: "forkar") { [weak self] returnedURL, error in
                self?.activeWebAuthSession = nil
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let returnedURL = returnedURL else {
                    continuation.resume(throwing: NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "No se recibió respuesta de autenticación"]))
                    return
                }
                continuation.resume(returning: returnedURL)
            }
            session.presentationContextProvider = PresentationAnchorProvider.shared
            session.prefersEphemeralWebBrowserSession = false
            self.activeWebAuthSession = session
            session.start()
        }

        let callbackComponents = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)
        let returnedItems = callbackComponents?.queryItems ?? []
        let queryMap = Dictionary(uniqueKeysWithValues: returnedItems.compactMap { item -> (String, String)? in
            guard let val = item.value else { return nil }
            return (item.name, val)
        })

        if let oauthError = queryMap["error"] {
            let desc = queryMap["error_description"] ?? oauthError
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: desc])
        }

        if let returnedState = queryMap["state"], returnedState != expectedState {
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "Validación de seguridad OIDC fallida (state mismatch)"])
        }

        guard let authCode = queryMap["code"], !authCode.isEmpty else {
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "No se recibió el código de autorización CS ID"])
        }

        // Exchange authorization code + PKCE verifier with Logto OIDC token endpoint
        var tokenReq = URLRequest(url: URL(string: "\(logtoEndpoint)/oidc/token")!)
        tokenReq.httpMethod = "POST"
        tokenReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        tokenReq.httpBody = Self.formURLEncodedData([
            ("grant_type", "authorization_code"),
            ("client_id", logtoAppId),
            ("redirect_uri", logtoRedirectURI),
            ("code", authCode),
            ("code_verifier", codeVerifier)
        ])

        let (tokenData, tokenRes) = try await URLSession.shared.data(for: tokenReq)
        let oidcTokens = try JSONDecoder().decode(LogtoOIDCTokenResponse.self, from: tokenData)
        guard let tokenHttp = tokenRes as? HTTPURLResponse, (200...299).contains(tokenHttp.statusCode),
              (oidcTokens.id_token != nil || oidcTokens.access_token != nil) else {
            let errMsg = oidcTokens.error_description ?? oidcTokens.error ?? "Error al obtener credenciales de Logto"
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: errMsg])
        }

        try await completeLogtoBridgeExchange(
            idToken: oidcTokens.id_token,
            accessToken: oidcTokens.access_token,
            refreshToken: oidcTokens.refresh_token
        )
    }

    private func completeLogtoBridgeExchange(idToken: String?, accessToken: String?, refreshToken: String?) async throws {
        var bridgeReq = URLRequest(url: logtoBridgeURL)
        bridgeReq.httpMethod = "POST"
        bridgeReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        bridgeReq.setValue("Forkar-Apple/\(Self.appVersion)", forHTTPHeaderField: "X-CS-Client")

        let payload: [String: String] = [
            "id_token": idToken ?? "",
            "access_token": accessToken ?? ""
        ]
        bridgeReq.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (bridgeData, bridgeRes) = try await URLSession.shared.data(for: bridgeReq)
        let bridgeParsed = try JSONDecoder().decode(LogtoBridgeAuthResponse.self, from: bridgeData)

        guard let bridgeHttp = bridgeRes as? HTTPURLResponse, (200...299).contains(bridgeHttp.statusCode),
              bridgeParsed.success, let resolvedUser = bridgeParsed.user else {
            let msg = bridgeParsed.error ?? "No se pudo sincronizar la sesión con el puente CS ID"
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        if let rt = refreshToken, !rt.isEmpty {
            ForkarKeychainHelper.save(rt, account: "logto_refresh_token")
        }
        if let idt = idToken, !idt.isEmpty {
            ForkarKeychainHelper.save(idt, account: "logto_id_token")
        }

        let effectiveToken = (bridgeParsed.access_token?.isEmpty == false)
            ? bridgeParsed.access_token!
            : (idToken ?? accessToken ?? anonKey)

        await MainActor.run {
            self.currentUser = resolvedUser
            self.sessionToken = effectiveToken
        }

        if let userEmail = resolvedUser.email, !userEmail.isEmpty {
            await bindDeviceHash(userId: resolvedUser.id, email: userEmail)
        }

        #if os(iOS)
        let displayName = resolvedUser.resolvedName.isEmpty ? "Miembro CS" : resolvedUser.resolvedName
        ForkarWatchSyncManager.shared.syncUserProfile(
            name: displayName,
            email: resolvedUser.email ?? "",
            userId: resolvedUser.id.uuidString
        )
        #endif
    }

    func refreshLogtoSessionIfNeeded() async -> Bool {
        #if canImport(Logto) && canImport(LogtoClient)
        if let client = logtoClient, client.isAuthenticated {
            do {
                let freshAccessToken = try await client.getAccessToken(for: nil)
                try await completeLogtoBridgeExchange(
                    idToken: client.idToken,
                    accessToken: freshAccessToken,
                    refreshToken: client.refreshToken
                )
                return true
            } catch {
                // Fall through to Keychain refresh fallback if needed
            }
        }
        #endif

        guard let storedRefresh = ForkarKeychainHelper.read(account: "logto_refresh_token"), !storedRefresh.isEmpty else {
            return false
        }

        do {
            var tokenReq = URLRequest(url: URL(string: "\(logtoEndpoint)/oidc/token")!)
            tokenReq.httpMethod = "POST"
            tokenReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            tokenReq.httpBody = Self.formURLEncodedData([
                ("grant_type", "refresh_token"),
                ("client_id", logtoAppId),
                ("refresh_token", storedRefresh)
            ])

            let (tokenData, tokenRes) = try await URLSession.shared.data(for: tokenReq)
            guard let http = tokenRes as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                ForkarKeychainHelper.delete(account: "logto_refresh_token")
                return false
            }

            let oidcTokens = try JSONDecoder().decode(LogtoOIDCTokenResponse.self, from: tokenData)
            let resolvedIdToken = oidcTokens.id_token ?? ForkarKeychainHelper.read(account: "logto_id_token")
            try await completeLogtoBridgeExchange(
                idToken: resolvedIdToken,
                accessToken: oidcTokens.access_token,
                refreshToken: oidcTokens.refresh_token ?? storedRefresh
            )
            return true
        } catch {
            return false
        }
    }

    @MainActor
    func signInWithOAuth(provider: String, loginHint: String? = nil) async throws {
        let normalized = provider.lowercased()
        switch normalized {
        case "logto", "csid":
            try await signInWithLogto(loginHint: loginHint)
            return
        case "register":
            try await signInWithLogto(firstScreen: "register", loginHint: loginHint)
            return
        case "reset_password", "forgot":
            try await signInWithLogto(firstScreen: "reset_password", identifier: "email", loginHint: loginHint)
            return
        case "apple":
            try await signInWithLogto(directSignIn: "social:apple", loginHint: loginHint)
            return
        case "google":
            try await signInWithLogto(directSignIn: "social:google", loginHint: loginHint)
            return
        case "github":
            try await signInWithLogto(directSignIn: "social:github", loginHint: loginHint)
            return
        case "azure", "microsoft":
            try await signInWithLogto(directSignIn: "social:azuread", loginHint: loginHint)
            return
        default:
            break
        }

        let authURL = URL(string: "\(baseURL)/auth/v1/authorize?provider=\(provider)&redirect_to=forkar://oauth")!
        let callbackScheme = "forkar"
        
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: callbackScheme) { [weak self] callbackURL, error in
                self?.activeWebAuthSession = nil
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                guard let callbackURL = callbackURL else {
                    continuation.resume(throwing: NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "No callback URL"]))
                    return
                }
                
                Task {
                    do {
                        try await self?.handleOAuthCallback(url: callbackURL)
                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
            
            session.presentationContextProvider = PresentationAnchorProvider.shared
            session.prefersEphemeralWebBrowserSession = false
            self.activeWebAuthSession = session
            session.start()
        }
    }
    
    private func handleOAuthCallback(url: URL) async throws {
        guard let fragment = url.fragment else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid callback URL"])
        }
        
        var parameters: [String: String] = [:]
        let pairs = fragment.components(separatedBy: "&")
        for pair in pairs {
            let parts = pair.components(separatedBy: "=")
            if parts.count == 2 {
                parameters[parts[0]] = parts[1].removingPercentEncoding
            }
        }
        
        guard let accessToken = parameters["access_token"] else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Missing access token in callback"])
        }
        
        try await loginWithToken(accessToken: accessToken)
    }
    
    func loginWithToken(accessToken: String) async throws {
        let path = "/auth/v1/user"
        var request = makeRequest(path: path, method: "GET")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Error al obtener perfil de usuario"])
        }
        
        let user = try JSONDecoder().decode(SupabaseUser.self, from: data)
        await MainActor.run {
            self.currentUser = user
            self.sessionToken = accessToken
        }
    }
    
    // MARK: - Moderation API
    func reportPost(postId: UUID, reason: String, details: String? = nil) async throws {
        guard let user = currentUser else {
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "Inicia sesión para reportar"])
        }
        
        let path = "/rest/v1/social_reports"
        var bodyJson: [String: Any] = [
            "reporter_id": user.id.uuidString.lowercased(),
            "post_id": postId.uuidString.lowercased(),
            "reason": reason
        ]
        
        if let d = details, !d.isEmpty {
            bodyJson["details"] = d
        }
        
        let bodyData = try JSONSerialization.data(withJSONObject: bodyJson)
        let request = makeRequest(path: path, method: "POST", body: bodyData)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
    }
    
    func reportComment(commentId: UUID, reason: String, details: String? = nil) async throws {
        guard let user = currentUser else {
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "Inicia sesión para reportar"])
        }
        
        let path = "/rest/v1/social_reports"
        var bodyJson: [String: Any] = [
            "reporter_id": user.id.uuidString.lowercased(),
            "comment_id": commentId.uuidString.lowercased(),
            "reason": reason
        ]
        
        if let d = details, !d.isEmpty {
            bodyJson["details"] = d
        }
        
        let bodyData = try JSONSerialization.data(withJSONObject: bodyJson)
        let request = makeRequest(path: path, method: "POST", body: bodyData)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
    }

    @MainActor
    func blockUser(targetUserId: UUID, reason: String = "abusive_user") async {
        guard targetUserId != currentUser?.id else { return }
        blockedUserIds.insert(targetUserId)

        if let user = currentUser {
            let reportBody: [String: Any] = [
                "reporter_id": user.id.uuidString.lowercased(),
                "reason": "user_block:\(reason)",
                "details": "Blocked user \(targetUserId.uuidString.lowercased())"
            ]
            if let bodyData = try? JSONSerialization.data(withJSONObject: reportBody) {
                let req = makeRequest(path: "/rest/v1/social_reports", method: "POST", body: bodyData)
                _ = try? await URLSession.shared.data(for: req)
            }
        }
    }

    @MainActor
    func unblockUser(targetUserId: UUID) {
        blockedUserIds.remove(targetUserId)
    }
    
    
    func updateProfile(fullName: String, avatarUrl: String?, company: String?, role: String?) async throws {
        let path = "/auth/v1/user"
        var meta: [String: Any] = [
            "full_name": fullName,
            "name": fullName
        ]
        if let avatar = avatarUrl {
            meta["avatar_url"] = avatar
            meta["picture"] = avatar
        }
        if let comp = company {
            meta["company"] = comp
        }
        if let r = role {
            meta["role"] = r
        }
        
        let body: [String: Any] = ["data": meta]
        let bodyData = try JSONSerialization.data(withJSONObject: body)
        let request = makeRequest(path: path, method: "PUT", body: bodyData)
        let (data, res) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: res)
        
        // Reload user info
        let updatedUser = try JSONDecoder().decode(SupabaseUser.self, from: data)
        await MainActor.run {
            self.currentUser = updatedUser
            if let encoded = try? JSONEncoder().encode(updatedUser) {
                UserDefaults.standard.set(encoded, forKey: "supabase_current_user")
            }
        }
    }
    
    func findUserByName(name: String) async throws -> (id: UUID, avatar: String?)? {
        if let user = try await findUserByEmail(email: name) {
            return (user.id, user.avatar)
        }
        return nil
    }

    func findUserByEmail(email: String) async throws -> (id: UUID, name: String, avatar: String?)? {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        
        // 1. Buscar en profiles
        let profilesPath = "/rest/v1/profiles"
        let queryItems = [
            URLQueryItem(name: "email", value: "ilike.\(cleanEmail)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        let request = makeRequest(path: profilesPath, queryItems: queryItems)
        if let (data, res) = try? await URLSession.shared.data(for: request),
           let httpRes = res as? HTTPURLResponse, (200...299).contains(httpRes.statusCode) {
            struct ProfileItem: Codable {
                let id: UUID
                let full_name: String?
                let email: String?
                let avatar_url: String?
            }
            if let profiles = try? JSONDecoder().decode([ProfileItem].self, from: data), let p = profiles.first {
                return (p.id, p.full_name ?? p.email ?? cleanEmail, p.avatar_url)
            }
        }
        
        // 2. Fallback: buscar en miembros de chat existentes
        let path = "/rest/v1/chat_room_members"
        let fallbackQuery = [
            URLQueryItem(name: "user_name", value: "ilike.%\(cleanEmail)%"),
            URLQueryItem(name: "select", value: "user_id,user_name,user_avatar"),
            URLQueryItem(name: "limit", value: "1")
        ]
        let fallbackRequest = makeRequest(path: path, queryItems: fallbackQuery)
        let (data, res) = try await URLSession.shared.data(for: fallbackRequest)
        try verifyResponse(data: data, response: res)
        
        struct SimpleMember: Codable {
            let user_id: UUID
            let user_name: String
            let user_avatar: String?
        }
        let users = try JSONDecoder().decode([SimpleMember].self, from: data)
        if let user = users.first {
            return (user.user_id, user.user_name, user.user_avatar)
        }
        return nil
    }

    func sendMessageWithMedia(roomId: UUID, content: String, mediaUrl: String?, mediaType: String?) async throws -> ChatMessage {
        guard let user = currentUser else {
            throw NSError(domain: "SupabaseManager", code: 401, userInfo: [NSLocalizedDescriptionKey: "Inicia sesión para enviar mensajes"])
        }
        
        let path = "/rest/v1/chat_messages"
        let authorName = user.user_metadata?.full_name ?? user.user_metadata?.name ?? user.email?.components(separatedBy: "@").first ?? "Usuario"
        let authorAvatar = user.user_metadata?.avatar_url ?? user.user_metadata?.picture
        
        var bodyJson: [String: Any] = [
            "room_id": roomId.uuidString.lowercased(),
            "user_id": user.id.uuidString.lowercased(),
            "author_name": authorName,
            "content": content
        ]
        if let avatar = authorAvatar {
            bodyJson["author_avatar"] = avatar
        }
        if let mUrl = mediaUrl {
            bodyJson["media_url"] = mUrl
        }
        if let mType = mediaType {
            bodyJson["media_type"] = mType
        }
        
        let bodyData = try JSONSerialization.data(withJSONObject: bodyJson)
        let request = makeRequest(path: path, method: "POST", body: bodyData)
        let (data, response) = try await URLSession.shared.data(for: request)
        try verifyResponse(data: data, response: response)
        
        let messages = try JSONDecoder().decode([ChatMessage].self, from: data)
        guard let newMessage = messages.first else {
            throw NSError(domain: "SupabaseManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Error al enviar mensaje"])
        }
        return newMessage
    }

    // MARK: - Forkar Eco Hub API
    @MainActor
    func fetchUserEcoImpact(userId: String? = nil) async throws -> (co2: Double, points: Int) {
        let targetId = userId ?? currentUser?.id.uuidString
        let path = "/rest/v1/forkman_user_eco"
        let items: [URLQueryItem]
        if let uid = targetId {
            items = [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "user_id", value: "eq.\(uid)")
            ]
        } else {
            items = [
                URLQueryItem(name: "select", value: "*"),
                URLQueryItem(name: "order", value: "created_at.desc"),
                URLQueryItem(name: "limit", value: "50")
            ]
        }
        let req = makeRequest(path: path, queryItems: items)
        let (data, res) = try await URLSession.shared.data(for: req)
        guard let httpRes = res as? HTTPURLResponse, (200...299).contains(httpRes.statusCode),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return (0.0, 0)
        }
        var sumCo2: Double = 0
        var sumPts: Int = 0
        for item in list {
            if let c = item["co2_saved"] as? Double { sumCo2 += c }
            else if let cStr = item["co2_saved"] as? String, let c = Double(cStr) { sumCo2 += c }
            if let p = item["points_earned"] as? Int { sumPts += p }
            else if let pStr = item["points_earned"] as? String, let p = Int(pStr) { sumPts += p }
        }
        return (sumCo2, sumPts)
    }

    @MainActor
    func logUserEcoImpact(actionId: String, co2Saved: Double, pointsEarned: Int) async throws -> Bool {
        guard let user = currentUser else { return false }
        
        let path = "/rest/v1/forkman_user_eco"
        
        // Verificar 1 redención por día
        let formatter = ISO8601DateFormatter()
        let todayMidnight = Calendar.current.startOfDay(for: Date())
        let todayStr = formatter.string(from: todayMidnight)
        
        let checkItems = [
            URLQueryItem(name: "select", value: "id,created_at"),
            URLQueryItem(name: "user_id", value: "eq.\(user.id.uuidString)"),
            URLQueryItem(name: "created_at", value: "gte.\(todayStr)")
        ]
        let checkReq = makeRequest(path: path, queryItems: checkItems)
        let (checkData, checkRes) = try await URLSession.shared.data(for: checkReq)
        if let checkList = try? JSONSerialization.jsonObject(with: checkData) as? [[String: Any]], !checkList.isEmpty {
            throw NSError(domain: "EcoHub", code: 409, userInfo: [NSLocalizedDescriptionKey: "Solo puedes redimir 1 reto ecológico por día. ¡Vuelve mañana!"])
        }
        
        var bodyDict: [String: Any] = [
            "user_id": user.id.uuidString,
            "co2_saved": co2Saved,
            "points_earned": pointsEarned
        ]
        
        let isUuid = actionId.range(of: "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", options: .regularExpression) != nil
        if isUuid {
            bodyDict["action_id"] = actionId
        }
        
        let bodyData = try JSONSerialization.data(withJSONObject: bodyDict)
        let request = makeRequest(path: path, method: "POST", body: bodyData)
        
        do {
            let (data, res) = try await URLSession.shared.data(for: request)
            if let httpRes = res as? HTTPURLResponse, (200...299).contains(httpRes.statusCode) {
                return true
            }
        } catch {
            // Retry fallback without action_id if FK fails
        }
        
        let fallbackDict: [String: Any] = [
            "user_id": user.id.uuidString,
            "co2_saved": co2Saved,
            "points_earned": pointsEarned
        ]
        let fallbackData = try JSONSerialization.data(withJSONObject: fallbackDict)
        let fallbackReq = makeRequest(path: path, method: "POST", body: fallbackData)
        let (data, res) = try await URLSession.shared.data(for: fallbackReq)
        if let httpRes = res as? HTTPURLResponse, (200...299).contains(httpRes.statusCode) {
            return true
        }
        return false
    }
    
    @MainActor
    func fetchEcoActions() async throws -> [ForkmanEcoAction] {
        let path = "/rest/v1/forkman_eco_actions"
        let items = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "created_at.desc")
        ]
        let req = makeRequest(path: path, queryItems: items)
        let (data, res) = try await URLSession.shared.data(for: req)
        guard let httpRes = res as? HTTPURLResponse, (200...299).contains(httpRes.statusCode) else {
            return []
        }
        let decoder = JSONDecoder()
        return (try? decoder.decode([ForkmanEcoAction].self, from: data)) ?? []
    }

    @MainActor
    func fetchEcoMapPoints() async throws -> [ForkmanEcoMapPoint] {
        let path = "/rest/v1/forkman_eco_map_points"
        let items = [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "order", value: "created_at.desc")
        ]
        let req = makeRequest(path: path, queryItems: items)
        let (data, res) = try await URLSession.shared.data(for: req)
        guard let httpRes = res as? HTTPURLResponse, (200...299).contains(httpRes.statusCode) else {
            return []
        }
        let decoder = JSONDecoder()
        return (try? decoder.decode([ForkmanEcoMapPoint].self, from: data)) ?? []
    }
    
    // MARK: - Taste Matching Algorithm (Letter & Category Affinity)
    func rankPostsByTaste(posts: [Post], preferences: [String]) -> [Post] {
        guard !preferences.isEmpty else { return posts }
        
        return posts.sorted { postA, postB in
            let scoreA = calculateTasteScore(post: postA, preferences: preferences)
            let scoreB = calculateTasteScore(post: postB, preferences: preferences)
            if scoreA != scoreB {
                return scoreA > scoreB
            }
            return postA.created_at > postB.created_at
        }
    }
    
    private func calculateTasteScore(post: Post, preferences: [String]) -> Int {
        var score = 0
        let text = "\(post.title) \(post.content)".lowercased()
        let postCatName = post.category?.name.lowercased() ?? ""
        let postCatSlug = post.category?.slug.lowercased() ?? ""
        
        for pref in preferences {
            let prefLower = pref.lowercased()
            
            // 1. Direct Category Match (+100)
            if postCatName.contains(prefLower) || postCatSlug.contains(prefLower) || prefLower.contains(postCatSlug) {
                score += 100
            }
            
            // 2. N-Gram Substring / Letter Group Matching (+5 per matching sub-letter group)
            let cleanPref = prefLower.filter { $0.isLetter || $0.isNumber }
            if cleanPref.count >= 3 {
                for len in 3...min(4, cleanPref.count) {
                    for i in 0...(cleanPref.count - len) {
                        let startIndex = cleanPref.index(cleanPref.startIndex, offsetBy: i)
                        let endIndex = cleanPref.index(startIndex, offsetBy: len)
                        let sub = String(cleanPref[startIndex..<endIndex])
                        if text.contains(sub) {
                            score += 5
                        }
                    }
                }
            }
        }
        return score
    }
}

// MARK: - Presentation Anchor Provider Helper
class PresentationAnchorProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = PresentationAnchorProvider()
    
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(macOS)
        return NSApplication.shared.windows.first(where: { $0.isKeyWindow }) ?? NSWindow()
        #else
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first(where: { $0.isKeyWindow }) else {
            return ASPresentationAnchor()
        }
        return window
        #endif
    }
}
