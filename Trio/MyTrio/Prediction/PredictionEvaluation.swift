#if (DEBUG && targetEnvironment(simulator)) || (MYTRIO_PREDICTION_TESTFLIGHT && os(iOS) && !targetEnvironment(simulator)) || MYTRIO_PREDICTION_TEST
import Foundation

/// The caller constructs an as-of snapshot for each forecast run. Later outcomes never enter the engine.
enum PredictionEvaluation {
    struct Score: Encodable {
        let series: String
        let minutes: Int
        let count: Int
        let mae: Double?
        let rmse: Double?
        let bias: Double?
        let risingMAE: Double?
        let fallingMAE: Double?
        let missedLow: Int
        let missedHigh: Int
    }

    struct Comparison: Codable {
        let issuedAt: Date
        let points: [ExperimentalPrediction.Point]
    }

    struct Run: Codable {
        let snapshot: PredictionSnapshot
        let actual: [ExperimentalPrediction.Point]
        /// Timestamped comparator curves from the same reference; omit unavailable curves.
        let comparisons: [String: Comparison]
    }

    static func score(_ runs: [Run], predict: (PredictionSnapshot) throws -> ExperimentalPrediction) throws -> [Score] {
        let leads = [15, 30, 60, 120, 180]
        var errors: [String: [Int: [Double]]] = [:]
        var rising: [String: [Int: [Double]]] = [:]
        var falling: [String: [Int: [Double]]] = [:]
        var low: [String: [Int: Int]] = [:]
        var high: [String: [Int: Int]] = [:]
        var names: Set<String> = ["myTrio"]

        for run in runs {
            try run.snapshot.validate()
            guard let start = run.snapshot.glucose.last else { throw PredictionSnapshot.Problem.invalidGlucose }
            var forecasts = run.comparisons.filter { $0.value.issuedAt == run.snapshot.reference }.mapValues(\.points)
            forecasts["myTrio"] = try predict(run.snapshot).points
            names.formUnion(forecasts.keys)
            for (name, forecast) in forecasts {
                for minutes in leads {
                    let date = start.date.addingTimeInterval(Double(minutes) * 60)
                    guard date > run.snapshot.reference,
                          let observed = run.actual.first(where: { $0.date == date && $0.mgdL.isFinite }),
                          let estimate = forecast.first(where: { $0.date == date && $0.mgdL.isFinite }) else { continue }
                    let error = estimate.mgdL - observed.mgdL
                    errors[name, default: [:]][minutes, default: []].append(error)
                    if observed.mgdL > start.mgdL { rising[name, default: [:]][minutes, default: []].append(abs(error)) }
                    if observed.mgdL < start.mgdL { falling[name, default: [:]][minutes, default: []].append(abs(error)) }
                    if observed.mgdL < 70 && estimate.mgdL >= 70 { low[name, default: [:]][minutes, default: 0] += 1 }
                    if observed.mgdL > 180 && estimate.mgdL <= 180 { high[name, default: [:]][minutes, default: 0] += 1 }
                }
            }
        }
        func mean(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        return names.sorted().flatMap { name in
            leads.map { minutes in
                let residuals = errors[name]?[minutes] ?? []
                return Score(series: name, minutes: minutes, count: residuals.count,
                             mae: mean(residuals.map(abs)), rmse: mean(residuals.map { $0 * $0 }).map(sqrt),
                             bias: mean(residuals), risingMAE: mean(rising[name]?[minutes] ?? []),
                             fallingMAE: mean(falling[name]?[minutes] ?? []), missedLow: low[name]?[minutes] ?? 0,
                             missedHigh: high[name]?[minutes] ?? 0)
            }
        }
    }
}
#endif
