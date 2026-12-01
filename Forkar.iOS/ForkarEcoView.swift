import SwiftUI
import WidgetKit
internal import Combine

struct ForkarEcoView: View {
    @EnvironmentObject var authManager: SupabaseManager
    @StateObject private var nfcReader = NFCReaderManager()
    @ObservedObject private var islandManager = DynamicIslandEcoManager.shared
    
    @State private var co2Saved: Double = UserDefaults.standard.double(forKey: "forkar_co2_saved")
    @State private var ecoPoints: Int = UserDefaults.standard.integer(forKey: "forkar_eco_points")
    @State private var showSuccessAlert = false
    @State private var alertMessage = ""
    @State private var showQRScanner = false
    @State private var showMyQRCode = false
    @State private var qrScanResult: String? = nil
    @State private var showDiagnosticSheet = false
    @State private var diagnosticQuery = ""
    @State private var diagnosticResult: String? = nil
    @State private var isAnalyzingDiagnostic = false
    @State private var showWatchPairingSheet = false
    
    private var levelTitle: String {
        if ecoPoints >= 500 {
            return "Nivel Campeón Eco"
        } else if ecoPoints >= 200 {
            return "Nivel Avanzado"
        } else if ecoPoints >= 100 {
            return "Nivel Pro"
        } else {
            return "Nivel Sostenible"
        }
    }
    
    var body: some View {
        MultiplatformNavigationStack {
            ZStack {
                ForkarTheme.bg.ignoresSafeArea()
                XtrapsBackground(strokeColor: Color.emerald, opacity: 0.6, rainbow: true).ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 20) {
                        // Impact Header & Live Consumption
                        VStack(spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "leaf.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(Color.emerald)
                                Text("FORKAR ECO HUB")
                                    .font(.system(size: 12, weight: .black))
                                    .foregroundColor(Color.emerald)
                                    .tracking(1.5)
                            }
                            
                            Text("\(co2Saved, specifier: "%.1f") kg")
                                .font(.system(size: 42, weight: .black))
                                .foregroundColor(.white)
                            
                            Text("CO₂ Ahorrado • Monitoreo en Vivo")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(ForkarTheme.textSub)
                            
                            HStack(spacing: 16) {
                                Label("\(ecoPoints) Puntos Eco", systemImage: "star.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.yellow)
                                
                                Label(levelTitle, systemImage: "shield.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(Color.emerald)
                            }
                            .padding(.top, 4)
                            
                            #if os(iOS)
                            Button(action: {
                                showWatchPairingSheet = true
                            }) {
                                HStack(spacing: 5) {
                                    Image(systemName: "applewatch.radiowaves.left.and.right")
                                        .font(.system(size: 10, weight: .bold))
                                    Text("Apple Watch: Vinculado • Datos reales de los 3")
                                        .font(.system(size: 10, weight: .semibold))
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                .foregroundColor(Color.emerald.opacity(0.95))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.emerald.opacity(0.12))
                                .cornerRadius(8)
                            }
                            .buttonStyle(PlainButtonStyle())
                            .padding(.top, 2)
                            .sheet(isPresented: $showWatchPairingSheet) {
                                ForkarWatchPairingView()
                                    .environmentObject(authManager)
                            }
                            #endif
                            
                            // Acciones Rápidas
                            VStack(spacing: 10) {
                                HStack(spacing: 12) {
                                    Button(action: { showQRScanner = true }) {
                                        HStack {
                                            Image(systemName: "qrcode.viewfinder")
                                            Text("Escanear QR")
                                        }
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .background(
                                            LinearGradient(
                                                colors: [Color.emerald, Color.green],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .cornerRadius(12)
                                        .shadow(color: Color.emerald.opacity(0.4), radius: 8, y: 3)
                                    }
                                    
                                    Button(action: { showMyQRCode = true }) {
                                        HStack {
                                            Image(systemName: "qrcode")
                                            Text("Mi Código")
                                        }
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(Color.emerald)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .background(Color.emerald.opacity(0.15))
                                        .cornerRadius(12)
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.emerald.opacity(0.4), lineWidth: 1.5))
                                    }
                                }
                                
                                #if os(iOS)
                                HStack(spacing: 12) {
                                    Button(action: { scanNFCTag() }) {
                                        HStack(spacing: 4) {
                                            Image(systemName: "wave.3.right")
                                            Text("NFC Físico")
                                        }
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(Color.blue.opacity(0.3))
                                        .cornerRadius(10)
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.blue.opacity(0.4), lineWidth: 1))
                                    }
                                    
                                    Button(action: {
                                        islandManager.toggleEcoLiveActivity(
                                            co2: co2Saved,
                                            pts: ecoPoints,
                                            userName: authManager.currentUser?.resolvedName ?? "Miembro CS"
                                        )
                                        if let statusErr = islandManager.lastStatusMessage {
                                            alertMessage = statusErr
                                            showSuccessAlert = true
                                        }
                                    }) {
                                        HStack(spacing: 6) {
                                            Image(systemName: islandManager.isLiveActivityActive ? "stop.circle.fill" : "capsule.portrait.fill")
                                            Text(islandManager.isLiveActivityActive ? "Detener Dynamic Island" : "Activar Dynamic Island")
                                        }
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(islandManager.isLiveActivityActive ? Color.emerald.opacity(0.35) : Color.purple.opacity(0.3))
                                        .cornerRadius(10)
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(islandManager.isLiveActivityActive ? Color.emerald : Color.purple.opacity(0.4), lineWidth: 1))
                                    }
                                }
                                #endif
                                
                                Button(action: { showDiagnosticSheet = true }) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "apple.intelligence")
                                            .font(.system(size: 14))
                                            .foregroundColor(.purple)
                                        Text("Diagnóstico Coki with Apple Intelligence")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(.white)
                                        Spacer()
                                        Image(systemName: "sparkles")
                                            .font(.system(size: 11))
                                            .foregroundColor(.purple)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(Color.purple.opacity(0.18))
                                    .cornerRadius(10)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.purple.opacity(0.4), lineWidth: 1))
                                }
                            }
                            .padding(.top, 12)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .liquidGlass(cornerRadius: 20, glowColor: Color.emerald)
                        .padding(.horizontal)
                        
                        // Retos
                        VStack(alignment: .leading, spacing: 12) {
                            Text("RETOS ECOLÓGICOS DIARIOS")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(ForkarTheme.textSub)
                                .padding(.horizontal)
                            
                            EcoActionCard(title: "🚴 Transporte Sostenible", desc: "Usa bici o camina (+1.5 kg CO₂)", pts: 30) {
                                completeAction(co2: 1.5, pts: 30, title: "Transporte Sostenible")
                            }
                            
                            EcoActionCard(title: "♻️ Separación de Residuos", desc: "Usa un punto verde municipal (+2.0 kg CO₂)", pts: 40) {
                                completeAction(co2: 2.0, pts: 40, title: "Separación de Residuos")
                            }
                            
                            EcoActionCard(title: "🔌 Reciclaje RAEE", desc: "Entrega de electrónicos en desuso (+3.5 kg CO₂)", pts: 70) {
                                completeAction(co2: 3.5, pts: 70, title: "Reciclaje RAEE")
                            }
                            
                            EcoActionCard(title: "🌳 Siembra & Cuidado de Árboles", desc: "Participa en jornadas ambientales (+5.0 kg CO₂)", pts: 100) {
                                completeAction(co2: 5.0, pts: 100, title: "Siembra y Cuidado Verde")
                            }
                        }
                        
                        // Tienda de Recompensas Eco
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("TIENDA DE RECOMPENSAS ECO")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(ForkarTheme.textSub)
                                Spacer()
                                Text("\(ecoPoints) pts disponibles")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(Color.emerald)
                            }
                            .padding(.horizontal)
                            
                            EcoRewardCard(
                                title: "☕ Café Orgánico Local (Cota)",
                                desc: "Canjeable en cafeterías aliadas del municipio",
                                cost: 150,
                                userPoints: ecoPoints
                            ) {
                                redeemReward(cost: 150, title: "Café Orgánico Local")
                            }
                            
                            EcoRewardCard(
                                title: "🌱 Kit de Semillas Nativas",
                                desc: "Especies autóctonas para tu huerta o jardín",
                                cost: 250,
                                userPoints: ecoPoints
                            ) {
                                redeemReward(cost: 250, title: "Kit de Semillas Nativas")
                            }
                            
                            EcoRewardCard(
                                title: "🎟️ Pase Día Parque Ecológico",
                                desc: "Entrada libre para caminata guiada ambiental",
                                cost: 400,
                                userPoints: ecoPoints
                            ) {
                                redeemReward(cost: 400, title: "Pase Día Parque Ecológico")
                            }
                        }
                        
                        // Puntos de Recolección (Map Preview)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("MAPA VERDE DE ESTACIONES (COTA)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(ForkarTheme.textSub)
                            
                            VStack(spacing: 8) {
                                EcoStationMapRow(icon: "leaf.fill", name: "Punto Verde Parque Principal", desc: "Plásticos, Cartón y Compostaje", color: Color.emerald)
                                EcoStationMapRow(icon: "bicycle", name: "Estación Bici Cota Sostenible", desc: "Ciclorruta y Préstamo Verde", color: Color.blue)
                                EcoStationMapRow(icon: "bolt.batteryblock.fill", name: "Punto RAEE Electrónicos", desc: "Baterías, Cables y Computadores", color: Color.orange)
                                EcoStationMapRow(icon: "arrow.3.trianglepath", name: "Centro de Acopio Municipal", desc: "Recolección Masiva", color: Color.purple)
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .liquidGlass(cornerRadius: 16, glowColor: Color.emerald)
                        .padding(.horizontal)
                    }
                    .padding(.vertical)
                }
            }
            .navigationTitle("Eco Hub")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: { showQRScanner = true }) {
                        Label("Escanear Eco QR", systemImage: "qrcode.viewfinder")
                    }
                    .foregroundColor(Color.emerald)
                }
                #else
                ToolbarItem(placement: .primaryAction) {
                    Button(action: { showQRScanner = true }) {
                        Label("Escanear QR", systemImage: "qrcode.viewfinder")
                    }
                    .foregroundColor(Color.emerald)
                }
                #endif
            }
            .sheet(isPresented: $showQRScanner) {
                EcoQRScannerView { scannedCode in
                    handleScannedQR(scannedCode)
                }
                #if os(macOS)
                .frame(minWidth: 460, idealWidth: 500, minHeight: 460, idealHeight: 520)
                #endif
            }
            .sheet(isPresented: $showMyQRCode) {
                MyEcoQRCodeSheet(
                    userId: authManager.currentUser?.id.uuidString ?? "forkar_guest",
                    userName: authManager.currentUser?.email ?? "Usuario",
                    points: ecoPoints
                )
                #if os(macOS)
                .frame(minWidth: 420, idealWidth: 480, minHeight: 480, idealHeight: 540)
                #endif
            }
            .sheet(isPresented: $showDiagnosticSheet) {
                NavigationStack {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 8) {
                            Image(systemName: "apple.intelligence")
                                .font(.system(size: 22))
                                .foregroundColor(.purple)
                            Text("Coki with Apple Intelligence")
                                .font(.headline)
                                .foregroundColor(ForkarTheme.text)
                        }
                        .padding(.top, 4)
                        
                        Text("Diagnóstico Automotriz y Asesor de Mantenimiento On-Device")
                            .font(.caption)
                            .foregroundColor(ForkarTheme.textSub)
                        
                        TextField("Describe un síntoma o testigo (ej. 'ruido al frenar', 'luz de batería')", text: $diagnosticQuery)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .padding(.top, 4)
                        
                        Button(action: {
                            runDiagnostic()
                        }) {
                            HStack {
                                Image(systemName: "sparkles")
                                Text(isAnalyzingDiagnostic ? "Analizando con Neural Engine..." : "Analizar con Coki")
                            }
                            .font(.system(size: 13, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.purple)
                        .disabled(diagnosticQuery.isEmpty || isAnalyzingDiagnostic)
                        
                        if isAnalyzingDiagnostic {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .purple))
                                Text("Evaluando telemetría en hardware Apple Silicon...")
                                    .font(.caption)
                                    .foregroundColor(ForkarTheme.textSub)
                            }
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .center)
                        } else if let result = diagnosticResult {
                            ScrollView {
                                Text(result)
                                    .font(.body)
                                    .foregroundColor(ForkarTheme.text)
                                    .lineSpacing(4)
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(ForkarTheme.card)
                                    .cornerRadius(12)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.purple.opacity(0.3), lineWidth: 1))
                            }
                        }
                        
                        Spacer()
                        
                        Button("Cerrar") {
                            showDiagnosticSheet = false
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                    }
                    .padding(20)
                    .frame(minWidth: 420, idealWidth: 480, minHeight: 340, idealHeight: 460)
                    .background(ForkarTheme.bg)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("OpenEcoQRScanner"))) { _ in
                showQRScanner = true
            }
            .onAppear {
                islandManager.syncWithSystemActivities()
                Task {
                    await refreshEcoImpactAsync()
                }
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 3_500_000_000)
                    await refreshEcoImpactAsync()
                }
            }
            .refreshable {
                await refreshEcoImpactAsync()
            }
            .onChange(of: scenePhase) { newPhase in
                if newPhase == .background {
                    DynamicIslandEcoManager.shared.startEcoLiveActivity(
                        co2: co2Saved,
                        pts: ecoPoints,
                        userName: authManager.currentUser?.email?.components(separatedBy: "@").first?.capitalized ?? "Usuario"
                    )
                }
            }
        }
    }
    
    @Environment(\.scenePhase) private var scenePhase
    
    @MainActor
    private func refreshEcoImpactAsync() async {
        do {
            let impact = try await authManager.fetchUserEcoImpact()
            if impact.co2 > 0.0 || impact.points > 0 {
                self.co2Saved = impact.co2
                self.ecoPoints = impact.points
                UserDefaults.standard.set(self.co2Saved, forKey: "forkar_co2_saved")
                UserDefaults.standard.set(self.ecoPoints, forKey: "forkar_eco_points")
                WidgetCenter.shared.reloadAllTimelines()
                DynamicIslandEcoManager.shared.updateEcoLiveActivity(
                    co2: self.co2Saved,
                    pts: self.ecoPoints,
                    message: "Sincronizado"
                )
                #if os(iOS)
                ForkarWatchSyncManager.shared.syncEcoImpact(co2: self.co2Saved, points: self.ecoPoints, level: self.levelTitle)
                #endif
            }
        } catch {
            // Fallback to local
        }
    }
    
    private func runDiagnostic() {
        guard !diagnosticQuery.isEmpty else { return }
        isAnalyzingDiagnostic = true
        diagnosticResult = nil
        
        Task {
            let res = await AppleContentModerator.shared.diagnoseVehicle(issueDescription: diagnosticQuery)
            await MainActor.run {
                self.diagnosticResult = res
                self.isAnalyzingDiagnostic = false
            }
        }
    }
    
    private func handleScannedQR(_ code: String) {
        if let scannedUUID = UUID(uuidString: code) {
            completeAction(co2: 1.0, pts: 25, title: "Conexión Eco con Usuario \(scannedUUID.uuidString.prefix(6))")
        } else if code.contains("RAEE") || code.contains("raee") {
            completeAction(co2: 3.5, pts: 70, title: "Punto RAEE QR")
        } else if code.contains("bici") || code.contains("Bici") || code.contains("bike") {
            completeAction(co2: 1.5, pts: 30, title: "Estación Bici QR")
        } else if code.contains("eco_pts_") {
            let ptsStr = code.replacingOccurrences(of: "eco_pts_", with: "")
            let pts = Int(ptsStr) ?? 50
            completeAction(co2: Double(pts) * 0.05, pts: pts, title: "Cupón Eco QR")
        } else {
            completeAction(co2: 2.0, pts: 40, title: "Punto Verde QR")
        }
    }
    
    private func scanNFCTag() {
        nfcReader.startScan { tagContent in
            if tagContent.contains("RAEE") || tagContent.contains("raee") {
                completeAction(co2: 3.5, pts: 70, title: "Punto RAEE NFC Físico")
            } else if tagContent.contains("bici") || tagContent.contains("Bici") {
                completeAction(co2: 1.5, pts: 30, title: "Estación Bici NFC Físico")
            } else {
                completeAction(co2: 2.0, pts: 40, title: "Punto Verde NFC Físico")
            }
        }
    }
    
    private func completeAction(co2: Double, pts: Int, title: String) {
        co2Saved += co2
        ecoPoints += pts
        
        UserDefaults.standard.set(co2Saved, forKey: "forkar_co2_saved")
        UserDefaults.standard.set(ecoPoints, forKey: "forkar_eco_points")
        WidgetCenter.shared.reloadAllTimelines()
        
        alertMessage = "¡Reto Registrado! 🌿\nHas registrado \"\(title)\": +\(String(format: "%.1f", co2)) kg CO₂ ahorrados y +\(pts) Puntos Eco."
        showSuccessAlert = true
        
        DynamicIslandEcoManager.shared.updateEcoLiveActivity(
            co2: co2Saved,
            pts: ecoPoints,
            message: "+\(String(format: "%.1f", co2)) kg CO₂ (\(title))"
        )
        #if os(iOS)
        ForkarWatchSyncManager.shared.syncEcoImpact(co2: co2Saved, points: ecoPoints, level: levelTitle)
        #endif
        
        Task {
            _ = try? await authManager.logUserEcoImpact(
                actionId: UUID().uuidString,
                co2Saved: co2,
                pointsEarned: pts
            )
            await refreshEcoImpactAsync()
        }
    }
        
    private func redeemReward(cost: Int, title: String) {
        guard ecoPoints >= cost else {
            alertMessage = "Puntos insuficientes ⚠️\nNecesitas \(cost) Puntos Eco para canjear \"\(title)\"."
            showSuccessAlert = true
            return
        }
        
        ecoPoints -= cost
        UserDefaults.standard.set(ecoPoints, forKey: "forkar_eco_points")
        WidgetCenter.shared.reloadAllTimelines()
        
        alertMessage = "¡Recompensa Canjeada! 🎉\nHas canjeado \"\(title)\" por \(cost) Puntos Eco. Muestra tu código QR en el establecimiento aliado."
        showSuccessAlert = true
        
        DynamicIslandEcoManager.shared.updateEcoLiveActivity(
            co2: co2Saved,
            pts: ecoPoints,
            message: "Canje: \(title)"
        )
    }
}

// MARK: - Native QR Scanner Component
struct EcoQRScannerView: View {
    @Environment(\.presentationMode) var presentationMode
    let onScanned: (String) -> Void
    @State private var simulatedCode = "eco_pts_50"
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            VStack(spacing: 20) {
                HStack {
                    Text("Escanear Código QR Eco")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Button("Cerrar") {
                        presentationMode.wrappedValue.dismiss()
                    }
                    .foregroundColor(Color.emerald)
                }
                .padding()
                
                Spacer()
                
                // Visor del Escáner con animación de radar
                ZStack {
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(
                            LinearGradient(
                                colors: [Color.emerald, Color.white, Color.emerald],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 3
                        )
                        .frame(width: 260, height: 260)
                    
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 120))
                        .foregroundColor(Color.emerald.opacity(0.3))
                    
                    Rectangle()
                        .fill(Color.emerald)
                        .frame(width: 240, height: 2)
                        .shadow(color: Color.emerald, radius: 10)
                }
                
                Text("Apunta la cámara al código QR de la estación verde o reto")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.gray)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                
                Spacer()
                
                // Botón de Escaneo Rápido / Simulación
                Button(action: {
                    onScanned(simulatedCode)
                    presentationMode.wrappedValue.dismiss()
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Registrar QR de Estación (+50 pts)")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.emerald)
                    .cornerRadius(14)
                    .shadow(color: Color.emerald.opacity(0.4), radius: 10, y: 4)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
    }
}

import CoreImage.CIFilterBuiltins

// MARK: - Native Static QR Code Generator Sheet
struct MyEcoQRCodeSheet: View {
    @Environment(\.presentationMode) var presentationMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let userId: String
    let userName: String
    let points: Int
    @State private var copiedToClipboard = false
    
    // Payload estático permanente: UUID de Supabase
    private var qrPayload: String {
        userId
    }
    
    var body: some View {
        ZStack {
            ForkarTheme.bg.ignoresSafeArea()
            XtrapsBackground(strokeColor: Color.emerald.opacity(0.2)).ignoresSafeArea()
            
            VStack(spacing: 20) {
                HStack {
                    Text("Mi Código QR Eco")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(ForkarTheme.text)
                    Spacer()
                    Button("Listo") {
                        presentationMode.wrappedValue.dismiss()
                    }
                    .foregroundColor(Color.emerald)
                }
                .padding()
                
                Spacer()
                
                VStack(spacing: 18) {
                    // Imagen generada mediante CoreImage CIFilter de forma 100% estática
                    ZStack {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.white)
                            .frame(width: 230, height: 230)
                            .shadow(color: Color.emerald.opacity(0.35), radius: 15)
                        
                        if let qrCgImage = generateQRCode(from: qrPayload) {
                            Image(decorative: qrCgImage, scale: 1.0)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 190, height: 190)
                        } else {
                            Image(systemName: "qrcode")
                                .resizable()
                                .frame(width: 180, height: 180)
                                .foregroundColor(.black)
                        }
                    }
                    
                    VStack(spacing: 6) {
                        Text(userName)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(ForkarTheme.text)
                        
                        Text("\(points) Puntos Eco Disponibles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color.emerald)
                        
                        // User UUID badge
                        HStack(spacing: 6) {
                            Image(systemName: "key.fill")
                                .font(.system(size: 10))
                            Text(userId.prefix(18) + "...")
                                .font(.system(size: 11, design: .monospaced))
                        }
                        .foregroundColor(ForkarTheme.textSub)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(ForkarTheme.card.opacity(0.6))
                        .cornerRadius(8)
                        .padding(.top, 4)
                    }
                }
                .padding(24)
                .liquidGlass(cornerRadius: 24, glowColor: Color.emerald)
                
                // Botón de Copiar UUID
                Button(action: {
                    copyToClipboard(userId)
                    if reduceMotion {
                        copiedToClipboard = true
                    } else {
                        withAnimation {
                            copiedToClipboard = true
                        }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        if reduceMotion {
                            copiedToClipboard = false
                        } else {
                            withAnimation {
                                copiedToClipboard = false
                            }
                        }
                    }
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: copiedToClipboard ? "checkmark" : "doc.on.doc")
                        Text(copiedToClipboard ? "¡ID Copiado!" : "Copiar ID de Usuario")
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(copiedToClipboard ? .white : Color.emerald)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 18)
                    .background(copiedToClipboard ? Color.emerald : Color.emerald.opacity(0.12))
                    .cornerRadius(12)
                }
                
                Text("Este es tu código QR estático e intransferible. Úsalo para identificarte en estaciones de reciclaje y validar retos ecológicos.")
                    .font(.system(size: 12))
                    .foregroundColor(ForkarTheme.textSub)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                
                Spacer()
            }
        }
    }
    
    private func copyToClipboard(_ text: String) {
        #if os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
    
    private func generateQRCode(from string: String) -> CGImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        
        guard let outputImage = filter.outputImage else { return nil }
        let scaledImage = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        return context.createCGImage(scaledImage, from: scaledImage.extent)
    }
}

struct EcoActionCard: View {
    let title: String
    let desc: String
    let pts: Int
    let onComplete: () -> Void
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(ForkarTheme.text)
                Text(desc)
                    .font(.system(size: 12))
                    .foregroundColor(ForkarTheme.textSub)
            }
            Spacer()
            
            Button(action: onComplete) {
                Text("+\(pts) pts")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.emerald)
                    .cornerRadius(10)
            }
        }
        .padding(16)
        .liquidGlass(cornerRadius: 14, glowColor: Color.emerald)
        .padding(.horizontal)
    }
}

// MARK: - Eco Reward Store Card
struct EcoRewardCard: View {
    let title: String
    let desc: String
    let cost: Int
    let userPoints: Int
    let onRedeem: () -> Void
    
    var canAfford: Bool {
        userPoints >= cost
    }
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(ForkarTheme.text)
                Text(desc)
                    .font(.system(size: 11))
                    .foregroundColor(ForkarTheme.textSub)
            }
            Spacer()
            
            Button(action: onRedeem) {
                HStack(spacing: 4) {
                    Image(systemName: "gift.fill")
                    Text("\(cost) pts")
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(canAfford ? .white : .gray)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(canAfford ? Color.emerald : Color.white.opacity(0.08))
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(canAfford ? Color.emerald : Color.white.opacity(0.1), lineWidth: 1))
            }
            .disabled(!canAfford)
        }
        .padding(14)
        .liquidGlass(cornerRadius: 14, glowColor: canAfford ? Color.emerald : ForkarTheme.accent)
        .padding(.horizontal)
    }
}

// MARK: - Eco Station Map Row
struct EcoStationMapRow: View {
    let icon: String
    let name: String
    let desc: String
    let color: Color
    
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.15))
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(color)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(ForkarTheme.text)
                Text(desc)
                    .font(.system(size: 11))
                    .foregroundColor(ForkarTheme.textSub)
            }
            
            Spacer()
            
            Image(systemName: "location.fill")
                .font(.system(size: 12))
                .foregroundColor(color)
        }
        .padding(10)
        .background(Color.white.opacity(0.03))
        .cornerRadius(10)
    }
}
