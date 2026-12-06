#if (DEBUG && targetEnvironment(simulator)) || (MYTRIO_PREDICTION_TESTFLIGHT && os(iOS) && !targetEnvironment(simulator))
import Charts
#if MYTRIO_PREDICTION_TESTFLIGHT && !targetEnvironment(simulator)
import StoreKit
#endif
import SwiftUI

struct PredictionLabButton: View {
    let allowsScenario: Bool
    let usesMmol: Bool
    @Environment(AppState.self) private var appState: AppState?
    @State private var presented = false
    @State private var distributionAllowed = false

    var body: some View {
        Group {
            if appState?.myTrioMode.features.experimentalPrediction == true && distributionAllowed {
                labButton
            }
        }
        .task(id: appState?.myTrioMode) {
            presented = false
            distributionAllowed = false
            guard appState?.myTrioMode.features.experimentalPrediction == true else { return }
            let allowed = await PredictionDistribution.isAllowed()
            guard !Task.isCancelled else { return }
            distributionAllowed = allowed
        }
    }

    private var labButton: some View {
        Button {
            presented = true
        } label: {
            Label("Experimentelle Prognose", systemImage: "waveform.path")
        }
        .sheet(isPresented: $presented) {
            NavigationStack {
                PredictionLabView(allowsScenario: allowsScenario, usesMmol: usesMmol)
            }
        }
    }

}

enum PredictionDistribution {
    static func isAllowed() async -> Bool {
#if DEBUG && targetEnvironment(simulator)
        true
#else
        guard let verification = try? await AppTransaction.shared,
              case let .verified(transaction) = verification else { return false }
        return transaction.environment == .sandbox
#endif
    }
}

private struct PredictionLabView: View {
    let allowsScenario: Bool
    let usesMmol: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var source = Source.defaultSource
    @State private var fixture = PredictionFixture.stable
    @State private var scenario = PredictionScenario()
    @State private var integral = false
    @State private var result: Curves?
    @State private var loading = true
    @State private var failure: String?
    @State private var details = false

    private enum Source: String, Sendable {
        case trio = "Gespeicherte Trio-Daten"
        case synthetic = "Synthetische Testdaten"

        static var defaultSource: Self {
#if targetEnvironment(simulator)
            .synthetic
#else
            .trio
#endif
        }
    }

    private struct Request: Equatable, Sendable {
        let source: Source
        let isActive: Bool
        let fixture: PredictionFixture
        let scenario: PredictionScenario
        let integral: Bool
    }

    private struct Curves: Sendable {
        let baseline: ExperimentalPrediction
        let hypothetical: ExperimentalPrediction?
        let reference: Date
        let latestGlucose: Date?
        let models: String
        let scenarioError: String?
    }

    private var request: Request {
        Request(source: source, isActive: scenePhase == .active, fixture: fixture,
                scenario: allowsScenario ? scenario : .init(), integral: source == .synthetic && integral)
    }

    var body: some View {
        Form {
            Section {
                Label("Experimentelle Anzeige", systemImage: "flask")
#if targetEnvironment(simulator)
                Picker("Datenquelle", selection: $source) {
                    Text(Source.trio.rawValue).tag(Source.trio)
                    Text(Source.synthetic.rawValue).tag(Source.synthetic)
                }
#endif
                if source == .synthetic {
                    Picker("Testfall", selection: $fixture) {
                        ForEach(PredictionFixture.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Toggle("Integral RC verwenden", isOn: $integral)
                } else {
                    Text("Anzeige mit gespeicherten Trio-Daten. Für Therapieentscheidungen gilt die reguläre Trio-Ansicht.")
                }
            }
            if allowsScenario {
                Section("Hypothetische Eingaben") {
                    TextField("Kohlenhydrate (g)", value: $scenario.grams, format: .number).keyboardType(.decimalPad)
                    TextField("Angenommenes Insulin · Humalog (IE)", value: $scenario.units, format: .number).keyboardType(.decimalPad)
                    Stepper("Kohlenhydrate in \(scenario.mealDelayMinutes) min", value: $scenario.mealDelayMinutes, in: 0...120, step: 5)
                    Stepper("Insulin in \(scenario.insulinDelayMinutes) min", value: $scenario.insulinDelayMinutes, in: 0...120, step: 5)
                    Stepper("Resorptionsannahme \(scenario.absorptionMinutes) min", value: $scenario.absorptionMinutes, in: 15...360, step: 15)
                }
            }

            Section(usesMmol ? "Glukose · mmol/L" : "Glukose · mg/dL") {
                if loading {
                    ProgressView("Prognose wird berechnet")
                } else if let result {
                    Chart {
                        ForEach(result.baseline.points, id: \.date) { point in
                            LineMark(x: .value("Zeit", point.date), y: .value("Glukose", display(point.mgdL)),
                                     series: .value("Prognose", "A"))
                                .foregroundStyle(Color("MyTrioAccentColor"))
                                .interpolationMethod(.linear)
                        }
                        if let hypothetical = result.hypothetical {
                            ForEach(hypothetical.points, id: \.date) { point in
                                LineMark(x: .value("Zeit", point.date), y: .value("Glukose", display(point.mgdL)),
                                         series: .value("Prognose", "B"))
                                    .foregroundStyle(Color.cyan)
                                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                                    .interpolationMethod(.linear)
                            }
                        }
                    }
                    .frame(height: 220)
                    Text(result.hypothetical == nil ? "A · Ohne zusätzliche Eingaben" :
                            "A · Ohne zusätzliche Eingaben · B · Hypothetische Eingaben (gestrichelt)")
                    if let scenarioError = result.scenarioError { Text(scenarioError) }
                } else if let failure {
                    Text(failure)
                }
            }
        }
        .navigationTitle("myTrio-Prognoselabor")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } }
            ToolbarItem(placement: .primaryAction) {
                Button("Details", systemImage: "info.circle") { details = true }
            }
        }
        .sheet(isPresented: $details) {
            NavigationStack {
                List {
                    Section("Modell") {
                        Text(LoopPredictionEngine.version)
                        Text(request.integral ? "Integral Retrospective Correction" : "Standard Retrospective Correction")
                        Text("5-Minuten-Raster · 370 Minuten Horizont")
                        if source == .trio {
                            Text("Resorptionsannahme für gespeicherte Mahlzeiten: 180 Minuten. FPU-Einträge sind ausgenommen.")
                            Text("Das Modell verwendet die aktuell gespeicherten Tagesprofile auch für die Rückschau. Reguläre Basalabgabe gilt als planmäßig. Trio-UAM geht in diese Kurve nicht ein.")
                        }
                        if allowsScenario {
                            Text("Hypothetische Resorption: \(scenario.absorptionMinutes) Minuten.")
                        }
                        if let result {
                            Text("Referenzzeit: \(result.reference.formatted())")
                            if let date = result.latestGlucose { Text("Letzter Glukosewert: \(date.formatted())") }
                            if !result.models.isEmpty { Text("Loop-Modelle der Abgaben: \(result.models)") }
                        }
                    }
                    if let result {
                        ForEach(result.baseline.effects, id: \.name) { effect in
                            Section(effect.name) {
                                if effect.points.isEmpty {
                                    Text("Kein Effekt aus dem Modell verfügbar.")
                                } else {
                                    Chart {
                                        ForEach(effect.points, id: \.date) { point in
                                            LineMark(x: .value("Zeit", point.date), y: .value("Effekt", display(point.mgdL)))
                                        }
                                    }
                                    .frame(height: 100)
                                }
                            }
                        }
                    }
                }
                .navigationTitle("Prognosedetails")
                .toolbar { Button("Schließen") { details = false } }
            }
        }
        .task(id: request) { await calculate(request) }
    }

    private func display(_ mgdL: Double) -> Double { usesMmol ? mgdL / 18.01559 : mgdL }

    @MainActor private func calculate(_ input: Request) async {
        result = nil
        failure = nil
        loading = input.isActive
        guard input.isActive else { return }
        do {
            try await Task.sleep(for: .milliseconds(300))
            repeat {
                do {
                    let calculated = try await Self.compute(input)
                    try Task.checkCancellation()
                    result = calculated
                    failure = nil
                } catch {
                    try Task.checkCancellation()
                    result = nil
                    failure = PredictionDistribution.failureMessage(error)
                }
                loading = false
                guard input.source == .trio else { return }
                try await Task.sleep(for: .seconds(30))
            } while !Task.isCancelled
        } catch {
            // SwiftUI cancelled the previous request, for example after input or mode changes.
        }
    }

    private static func compute(_ input: Request) async throws -> Curves {
        let work = Task.detached(priority: .utility) {
            let snapshot: PredictionSnapshot
            switch input.source {
            case .trio: snapshot = try await TrioPredictionSnapshotReader.read(reference: Date())
            case .synthetic: snapshot = input.fixture.snapshot
            }
            let base = try LoopPredictionEngine.calculate(snapshot, integralCorrection: input.integral)
            var hypothetical: ExperimentalPrediction?
            var scenarioError: String?
            if input.scenario != .init() {
                do {
                    if input.source == .trio {
                        try input.scenario.checkRecentMatchingEntries(in: snapshot)
                    }
                    hypothetical = try LoopPredictionEngine.calculate(snapshot, scenario: input.scenario,
                                                                      integralCorrection: input.integral)
                } catch {
                    try Task.checkCancellation()
                    scenarioError = "Szenario B ist mit diesen Eingaben nicht verfügbar. Prüfe Zeit, Menge und bereits erfasste Einträge."
                }
            }
            let models = Set(snapshot.doses.map { $0.model.rawValue }).sorted().joined(separator: ", ")
            return Curves(baseline: base, hypothetical: hypothetical, reference: snapshot.reference,
                          latestGlucose: snapshot.glucose.last?.date, models: models, scenarioError: scenarioError)
        }
        return try await withTaskCancellationHandler(operation: { try await work.value }, onCancel: { work.cancel() })
    }

}

extension PredictionDistribution {
    static func failureMessage(_ error: Error) -> String {
        if let sourceError = error as? TrioPredictionSnapshotReader.Unavailable { return sourceError.rawValue }
        switch error as? PredictionSnapshot.Problem {
        case .staleGlucose: return "Der letzte gespeicherte CGM-Wert ist älter als zehn Minuten."
        case .invalidGlucose: return "Die gespeicherten Glukosewerte reichen für eine gültige Prognose nicht aus."
        case .invalidDose: return TrioPredictionSnapshotReader.Unavailable.insulinHistory.rawValue
        case .invalidMeal: return TrioPredictionSnapshotReader.Unavailable.meals.rawValue
        case .invalidSchedule: return TrioPredictionSnapshotReader.Unavailable.profiles.rawValue
        default: return "Die Prognose ist mit den vorliegenden Daten derzeit nicht verfügbar."
        }
    }
}
#endif
