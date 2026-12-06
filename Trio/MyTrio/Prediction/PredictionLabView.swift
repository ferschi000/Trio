#if (DEBUG && targetEnvironment(simulator)) || (MYTRIO_PREDICTION_TESTFLIGHT && os(iOS) && !targetEnvironment(simulator))
import Charts
#if MYTRIO_PREDICTION_TESTFLIGHT && !targetEnvironment(simulator)
import StoreKit
#endif
import SwiftUI

enum PredictionDistribution {
    static func isAllowed() async -> Bool {
#if DEBUG && targetEnvironment(simulator)
        true
#else
        // Use the same TestFlight signal as Trio's beta expiration display.
        // StoreKit may be unable to return a verified app transaction for a beta install.
        if BuildDetails.shared.isTestFlightBuild() { return true }
        guard let verification = try? await AppTransaction.shared,
              case let .verified(transaction) = verification else { return false }
        return transaction.environment == .sandbox
#endif
    }
}

struct BolusForecastPreview: View {
    let scenario: PredictionScenario
    let usesMmol: Bool
    let isSubmitting: Bool

    @Environment(\.scenePhase) private var scenePhase
    @State private var curves: Curves?
    @State private var status: String?

    private struct Curves: Sendable {
        let baseline: [ExperimentalPrediction.Point]
        let withInputs: [ExperimentalPrediction.Point]?
        let inputStatus: String?
    }

    private struct Request: Equatable, Sendable {
        let scenario: PredictionScenario
        let isActive: Bool
    }

    var body: some View {
        let request = Request(scenario: scenario, isActive: scenePhase == .active && !isSubmitting)
        VStack(alignment: .leading, spacing: 8) {
            Text("Glukosevorschau")
                .font(.headline)
            if let curves, request.isActive {
                Chart {
                    ForEach(curves.baseline, id: \.date) { point in
                        LineMark(x: .value("Zeit", point.date), y: .value("Glukose", display(point.mgdL)),
                                 series: .value("Verlauf", "Ohne Eingaben"))
                            .foregroundStyle(Color.secondary)
                            .interpolationMethod(.linear)
                    }
                    ForEach(curves.withInputs ?? [], id: \.date) { point in
                        LineMark(x: .value("Zeit", point.date), y: .value("Glukose", display(point.mgdL)),
                                 series: .value("Verlauf", "Mit Eingaben"))
                            .foregroundStyle(Color("MyTrioAccentColor"))
                            .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                            .interpolationMethod(.linear)
                    }
                }
                .chartYAxisLabel(usesMmol ? "mmol/L" : "mg/dL")
                .frame(height: 160)
                Text(curves.withInputs == nil ? "Ohne zusätzliche Eingaben" :
                    "Durchgezogen: ohne Eingaben · Gestrichelt: mit Eingaben")
                    .font(.caption)
                if let message = curves.inputStatus {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
                Text("Hypothetischer Verlauf · keine Dosierungsempfehlung")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let status, request.isActive {
                Text(status).font(.caption).foregroundStyle(.secondary)
            } else if request.isActive {
                ProgressView("Vorschau wird berechnet")
            }
        }
        .task(id: request) { await refresh(request) }
    }

    private func display(_ mgdL: Double) -> Double { usesMmol ? mgdL / 18.01559 : mgdL }

    @MainActor private func refresh(_ request: Request) async {
        curves = nil
        status = nil
        guard request.isActive else { return }
        guard await PredictionDistribution.isAllowed() else {
            if !Task.isCancelled { status = "Glukosevorschau in diesem Build nicht verfügbar." }
            return
        }
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        while !Task.isCancelled {
            let work = Task.detached(priority: .utility) { try await Self.compute(request.scenario) }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await work.value },
                                                                   onCancel: { work.cancel() })
                try Task.checkCancellation()
                curves = result
                status = nil
            } catch {
                guard !Task.isCancelled else { return }
                curves = nil
                status = PredictionDistribution.failureMessage(error)
            }
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
    }

    private nonisolated static func compute(_ scenario: PredictionScenario) async throws -> Curves {
        let snapshot = try await TrioPredictionSnapshotReader.read(reference: Date())
        let baseline = try LoopPredictionEngine.calculate(snapshot).points
        guard scenario.hasInputs else { return Curves(baseline: baseline, withInputs: nil, inputStatus: nil) }
        guard scenario.units == 0 || scenario.insulinModel != nil else {
            return Curves(baseline: baseline, withInputs: nil, inputStatus: "Für diese Insulineingabe fehlt ein unterstütztes Wirkmodell.")
        }
        do {
            try scenario.checkRecentMatchingEntries(in: snapshot)
            let withInputs = try LoopPredictionEngine.calculate(snapshot, scenario: scenario).points
            return Curves(baseline: baseline, withInputs: withInputs, inputStatus: nil)
        } catch {
            try Task.checkCancellation()
            return Curves(baseline: baseline, withInputs: nil,
                          inputStatus: "Vorschau mit Eingaben nicht verfügbar. Prüfe Zeit, Menge und bereits erfasste Einträge.")
        }
    }
}

extension PredictionDistribution {
    static func failureMessage(_ error: Error) -> String {
        if let sourceError = error as? TrioPredictionSnapshotReader.Unavailable { return sourceError.rawValue }
        switch error as? PredictionSnapshot.Problem {
        case .staleGlucose: return "Der letzte gespeicherte CGM-Wert ist älter als zehn Minuten."
        case .invalidGlucose: return "Die gespeicherten Glukosewerte reichen für eine gültige Prognose nicht aus."
        case .invalidDose: return "Die gespeicherten Insulinabgaben liegen außerhalb der Grenzen des Prognosemodells."
        case .duplicateDose: return "In der Pumpenhistorie kommt eine Abgabekennung mehrfach vor."
        case .overlappingBasal: return "Zwei gespeicherte Basalabgaben überschneiden sich zeitlich."
        case .invalidMeal: return TrioPredictionSnapshotReader.Unavailable.meals.rawValue
        case .invalidSchedule: return TrioPredictionSnapshotReader.Unavailable.profiles.rawValue
        default: return "Die Prognose ist mit den vorliegenden Daten derzeit nicht verfügbar."
        }
    }
}
#endif
