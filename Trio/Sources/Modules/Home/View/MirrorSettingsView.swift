import SwiftUI

/// Configuration preview only; does not activate the operating mode.
@MainActor
struct MirrorSettingsView: View {
    @State private var server = ""
    @State private var token = ""
    @State private var testing = false
    @State private var result: String?
    @State private var task: Task<Void, Never>?
    @State private var generation = UUID()

    var body: some View {
        Form {
            Section("Nightscout") {
                TextField("https://server.example", text: $server)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Nur-Lese-Token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Verbindung und Datenformat prüfen") { test() }
                    .disabled(testing || server.isEmpty || token.isEmpty)
                Button("Gespeicherte Verbindung löschen", role: .destructive) {
                    do {
                        try MirrorConnectionStore.remove()
                        server = ""
                        token = ""
                        result = "Verbindung gelöscht."
                    } catch { result = "Löschen fehlgeschlagen." }
                }
                if testing { ProgressView() }
                if let result { Text(result).font(.footnote) }
            }
            Section("Betriebsmodus") {
                Text("Mirror-Aktivierung noch nicht freigegeben.")
                    .foregroundStyle(.secondary)
                Text("Der Verbindungstest startet keinen Loop und verbindet keine Geräte.")
                    .font(.footnote)
            }
        }
        .navigationTitle("Nightscout Mirror")
        .onAppear {
            do {
                if let connection = try MirrorConnectionStore.load() {
                    server = connection.server.absoluteString
                    token = connection.token
                }
            } catch { result = "Gespeicherte Verbindung nicht verfügbar." }
        }
        .onDisappear {
            generation = UUID()
            task?.cancel()
            task = nil
            testing = false
            token = ""
            result = nil
        }
        .onChange(of: server) { old, new in
            guard old != new else { return }
            if let saved = try? MirrorConnectionStore.load(), saved.server.absoluteString != new, token == saved.token {
                token = ""
            }
            result = nil
        }
        .onChange(of: token) { _, _ in result = nil }
        .disabled(testing)
    }

    private func test() {
        guard !testing, let url = URL(string: server) else { return }
        result = nil
        testing = true
        let candidate = token
        let current = UUID()
        generation = current
        task = Task {
            defer { if generation == current { testing = false; task = nil } }
            do {
                let client = try MirrorReadClient(baseURL: url, token: candidate)
                _ = try await client.fetchDisplaySnapshot()
                try Task.checkCancellation()
                guard generation == current else { return }
                try MirrorConnectionStore.save(.init(server: url, token: candidate))
                result = "Verbindung geprüft und gespeichert. Mirror bleibt deaktiviert."
            } catch {
                guard !Task.isCancelled, generation == current else { return }
                result = "Verbindung oder Kompatibilitätsprüfung fehlgeschlagen."
            }
        }
    }
}
