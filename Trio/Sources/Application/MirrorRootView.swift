import SwiftUI

/// Standalone read-only root. Not yet registered as an application launch route.
@MainActor
struct MirrorRootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var provider: MirrorDataProvider?
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            Group {
                if let provider {
                    MirrorHomeView(provider: provider)
                } else {
                    ContentUnavailableView(
                        "Keine Mirror-Verbindung",
                        systemImage: "network.slash",
                        description: Text("Nightscout-Verbindung in den Einstellungen prüfen.")
                    )
                }
            }
            .navigationTitle("myTrio Mirror")
            .toolbar {
                Button("Einstellungen", systemImage: "gearshape") {
                    provider?.stop()
                    provider = nil
                    showSettings = true
                }
            }
            .sheet(isPresented: $showSettings, onDismiss: reload) {
                NavigationStack {
                    MirrorSettingsView()
                        .toolbar {
                            Button("Fertig") { showSettings = false }
                        }
                }
            }
        }
        .onAppear { reload() }
        .onDisappear {
            provider?.stop()
            provider = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                reload()
            } else {
                provider?.stop()
                provider = nil
            }
        }
    }

    private func reload() {
        provider?.stop()
        provider = nil
        guard scenePhase == .active, !showSettings else { return }
        do {
            guard let connection = try MirrorConnectionStore.load() else { return }
            let client = try MirrorReadClient(baseURL: connection.server, token: connection.token)
            let next = MirrorDataProvider(client: client)
            provider = next
            next.start()
        } catch {
            // No fallback to local therapy services.
        }
    }
}
