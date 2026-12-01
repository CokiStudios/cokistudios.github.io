import SwiftUI
import WidgetKit
#if canImport(ActivityKit)
import ActivityKit
#endif

// MARK: - Color Extension for Widget
extension Color {
    static let emerald = Color(red: 16/255, green: 185/255, blue: 129/255)
}

// MARK: - Timeline Provider para Widget de Pantalla de Inicio (iOS 17+)
@available(iOS 17.0, macOS 14.0, *)
struct ForkarEcoWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> ForkarEcoWidgetEntry {
        let co2 = UserDefaults.standard.double(forKey: "forkar_co2_saved")
        let pts = UserDefaults.standard.integer(forKey: "forkar_eco_points")
        return ForkarEcoWidgetEntry(date: Date(), co2Saved: co2, ecoPoints: pts)
    }

    func getSnapshot(in context: Context, completion: @escaping (ForkarEcoWidgetEntry) -> Void) {
        let co2 = UserDefaults.standard.double(forKey: "forkar_co2_saved")
        let pts = UserDefaults.standard.integer(forKey: "forkar_eco_points")
        let entry = ForkarEcoWidgetEntry(date: Date(), co2Saved: co2, ecoPoints: pts)
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ForkarEcoWidgetEntry>) -> Void) {
        let co2 = UserDefaults.standard.double(forKey: "forkar_co2_saved")
        let pts = UserDefaults.standard.integer(forKey: "forkar_eco_points")
        let entry = ForkarEcoWidgetEntry(date: Date(), co2Saved: co2, ecoPoints: pts)

        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        let timeline = Timeline(entries: [entry], policy: .after(nextUpdate))
        completion(timeline)
    }
}

@available(iOS 17.0, macOS 14.0, *)
struct ForkarEcoWidgetEntry: TimelineEntry {
    let date: Date
    let co2Saved: Double
    let ecoPoints: Int
}

// MARK: - Home Screen Widget UI (iOS 17+)
@available(iOS 17.0, macOS 14.0, *)
struct ForkarHomeScreenWidgetEntryView: View {
    var entry: ForkarEcoWidgetProvider.Entry
    @Environment(\.widgetFamily) var family

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(Color.emerald.opacity(0.25))
                        .frame(width: 24, height: 24)
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color.emerald)
                }

                Text("FORKAR ECO")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(Color.emerald)
                    .tracking(1.1)

                Spacer()

                Circle()
                    .fill(Color.emerald)
                    .frame(width: 6, height: 6)
            }

            Spacer()

            VStack(alignment: .leading, spacing: 2) {
                Text("\(entry.co2Saved, specifier: "%.1f")")
                    .font(.system(size: family == .systemSmall ? 28 : 34, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                    .contentTransition(.numericText())
                Text("kg CO₂ Ahorrados")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white.opacity(0.75))
                    .textCase(.uppercase)
            }

            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.yellow)
                Text("\(entry.ecoPoints) pts")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundColor(.yellow)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.12)))
        }
        .padding(14)
        .containerBackground(for: .widget) {
            ZStack {
                Color(red: 10/255, green: 14/255, blue: 20/255)
                RadialGradient(
                    gradient: Gradient(colors: [
                        Color.emerald.opacity(0.32),
                        Color.clear
                    ]),
                    center: .topTrailing,
                    startRadius: 8,
                    endRadius: 150
                )
            }
        }
    }
}

// MARK: - Home Screen Widget (iOS 17+)
@available(iOS 17.0, macOS 14.0, *)
struct ForkarHomeScreenWidget: Widget {
    let kind: String = "ForkarHomeScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ForkarEcoWidgetProvider()) { entry in
            ForkarHomeScreenWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Forkar Eco Hub")
        .description("Monitorea tu ahorro de CO₂ y Puntos Eco en tiempo real.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

// MARK: - Live Activity Widget Configuration para Dynamic Island (iOS 17+)
#if canImport(ActivityKit) && os(iOS)
@available(iOS 17.0, *)
struct ForkarEcoActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ForkarEcoActivityAttributes.self) { context in
            // Vista de Pantalla de Bloqueo / StandBy / Banner
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color.emerald.opacity(0.22))
                        .frame(width: 42, height: 42)
                    Circle()
                        .stroke(Color.emerald.opacity(0.55), lineWidth: 1.2)
                        .frame(width: 42, height: 42)
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(Color.emerald)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text("FORKAR ECO")
                            .font(.system(size: 10, weight: .black))
                            .foregroundColor(Color.emerald)
                            .tracking(1.0)
                        Text("•")
                            .foregroundColor(.white.opacity(0.45))
                            .font(.system(size: 9))
                        Text(context.state.statusMessage)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                            .lineLimit(1)
                    }

                    Text("\(context.state.co2Saved, specifier: "%.1f") kg CO₂ ahorrados")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .contentTransition(.numericText())
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.yellow)
                    Text("\(context.state.ecoPoints) pts")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundColor(.yellow)
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.12)))
            }
            .padding(14)
            .activityBackgroundTint(Color(red: 8/255, green: 12/255, blue: 18/255).opacity(0.92))
            .activitySystemActionForegroundColor(.white)

        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(Color.emerald.opacity(0.24))
                                .frame(width: 30, height: 30)
                            Image(systemName: "leaf.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(Color.emerald)
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            Text("FORKAR ECO")
                                .font(.system(size: 9, weight: .black))
                                .foregroundColor(Color.emerald)
                                .tracking(0.8)
                            Text("\(context.state.co2Saved, specifier: "%.1f") kg CO₂")
                                .font(.system(size: 14, weight: .heavy, design: .rounded))
                                .foregroundColor(.white)
                                .contentTransition(.numericText())
                        }
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 1) {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.yellow)
                            Text("PUNTOS")
                                .font(.system(size: 9, weight: .black))
                                .foregroundColor(.yellow)
                        }
                        Text("\(context.state.ecoPoints) pts")
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                            .foregroundColor(.white)
                            .contentTransition(.numericText())
                    }
                }

                DynamicIslandExpandedRegion(.center) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color.emerald)
                            .frame(width: 6, height: 6)
                        Text(context.state.statusMessage)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(1)
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        HStack {
                            Label(
                                "~\(context.state.treesPreserved, specifier: "%.1f") árboles",
                                systemImage: "tree.fill"
                            )
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))

                            Spacer()

                            Text("\(Int(context.state.dailyGoalProgress * 100))% meta diaria")
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundColor(Color.emerald)
                        }

                        ProgressView(value: context.state.dailyGoalProgress)
                            .tint(Color.emerald)

                        HStack(spacing: 8) {
                            Link(destination: URL(string: "forkar://ecoscan")!) {
                                HStack(spacing: 5) {
                                    Image(systemName: "qrcode.viewfinder")
                                        .font(.system(size: 11, weight: .bold))
                                    Text("Escanear QR")
                                        .font(.system(size: 11, weight: .heavy))
                                }
                                .foregroundColor(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color.emerald))
                            }

                            Link(destination: URL(string: "forkar://stopisland")!) {
                                HStack(spacing: 4) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 11, weight: .bold))
                                    Text("Desactivar")
                                        .font(.system(size: 11, weight: .bold))
                                }
                                .foregroundColor(.white.opacity(0.9))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color.white.opacity(0.14)))
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                HStack(spacing: 3) {
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color.emerald)
                    Text("\(context.state.co2Saved, specifier: "%.1f")")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.numericText())
                }
            } compactTrailing: {
                HStack(spacing: 2) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.yellow)
                    Text("\(context.state.ecoPoints)")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.numericText())
                }
            } minimal: {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color.emerald)
            }
            .keylineTint(Color.emerald)
            .widgetURL(URL(string: "forkar://ecoscan"))
        }
    }
}
#endif

// MARK: - Widget Bundle (Entry point for Widget Extension)
@main
struct ForkarWidgetBundle: WidgetBundle {
    var body: some Widget {
        ForkarHomeScreenWidget()
        #if canImport(ActivityKit) && os(iOS)
        ForkarEcoActivityWidget()
        #endif
    }
}
