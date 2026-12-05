import SwiftUI
import Combine

/// Presentation only. Activation must be authorized by the mode coordinator.
@MainActor
struct MirrorHomeView: View {
    @ObservedObject var provider: MirrorDataProvider
    @Environment(\.scenePhase) private var scenePhase
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("Nightscout Mirror · Nur Lesen", systemImage: "eye")
                    .font(.headline)
                switch provider.state {
                case let .available(snapshot):
                    if scenePhase == .active,
                       Date().timeIntervalSince(snapshot.fetchedAt) >= 0,
                       Date().timeIntervalSince(snapshot.fetchedAt) < 60,
                       let chart = try? MirrorChartData(snapshot: snapshot),
                       let latest = chart.glucose.last,
                       Date().timeIntervalSince(latest.date) <= 600 {
                        Text("\(Int(latest.value)) mg/dL")
                            .font(.largeTitle.bold())
                        Text(latest.date.formatted(date: .omitted, time: .standard))
                            .foregroundStyle(.secondary)
                        MirrorChartView(data: chart)
                        MirrorAlgorithmDetailsView(decision: snapshot.device.openaps.suggested)
                    } else {
                        message("Daten nicht aktuell oder nicht darstellbar.")
                    }
                case .idle: message("Mirror nicht aktiv.")
                case .loading: ProgressView("Nightscout-Daten werden geprüft …")
                case .unavailable: message("Nightscout nicht erreichbar.")
                case .incompatible: message("Inkompatibles Datenformat. Anzeige gesperrt.")
                case .unapprovedVersion: message("Nicht freigegebene Softwareversion. Anzeige gesperrt.")
                case .unsafePermissions: message("Unzulässige Token-Berechtigungen. Anzeige gesperrt.")
                case .stale: message("Daten veraltet. Anzeige gesperrt.")
                }
            }
            .padding()
        }
        .onReceive(timer) { date in provider.invalidateIfExpired(now: date) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { provider.invalidateIfExpired() }
        }
    }

    private func message(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .foregroundStyle(.secondary)
    }
}
