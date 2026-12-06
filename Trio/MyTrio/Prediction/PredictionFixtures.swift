#if (DEBUG && targetEnvironment(simulator)) || (MYTRIO_PREDICTION_TESTFLIGHT && os(iOS) && !targetEnvironment(simulator)) || MYTRIO_PREDICTION_TEST
import Foundation

enum PredictionFixture: String, CaseIterable, Identifiable, Sendable {
    case stable = "Stabile Glukose"
    case meal = "Erfasste Mahlzeit"
    case falling = "Fallend nach Insulin"
    case unannounced = "Unerklärter Anstieg ohne Eintrag"
    case underestimated = "Unterschätzte Mahlzeit mit aktivem Insulin"
    case delayed = "Verzögerte Resorption"
    case highFalling = "Hohe Glukose, fallender Verlauf"
    case rapidFall = "Schnelle Abnahme"
    case suspension = "Basalunterbrechung"
    case multipleBoluses = "Mehrere Bolusereignisse"
    case changingSchedule = "Wechsel von ISF und CR"
    case changingModel = "Verschiedene Insulinmodelle"

    var id: String { rawValue }

    var snapshot: PredictionSnapshot {
        let time = Date(timeIntervalSince1970: 1_767_268_800)
        let start = time.addingTimeInterval(-PredictionSnapshot.lookback)
        let end = time.addingTimeInterval(PredictionSnapshot.horizon + 300)
        typealias Snapshot = PredictionSnapshot
        func at(_ minutes: Double) -> Date { time.addingTimeInterval(minutes * 60) }
        let trend: (Double, Double)
        switch self {
        case .stable, .suspension, .changingSchedule: trend = (110, 0)
        case .meal, .unannounced, .underestimated, .delayed: trend = (170, 6)
        case .highFalling: trend = (240, -7)
        case .rapidFall: trend = (95, -25)
        default: trend = (115, -8)
        }
        let glucose = (0...12).reversed().map { index -> Snapshot.Glucose in
            let date = at(-5.0 * Double(index))
            let value = trend.0 - Double(min(index, 4)) * trend.1
            return Snapshot.Glucose(date: date, availableAt: date, mgdL: value)
        }
        func bolus(_ id: String, _ minutes: Double, _ units: Double, _ model: Snapshot.Dose.Model = .humalog) -> Snapshot.Dose {
            let date = at(minutes)
            return .init(id: id, kind: .bolus, start: date, end: date, availableAt: date,
                         deliveredUnits: units, model: model)
        }
        var doses: [Snapshot.Dose] = []
        if [.falling, .underestimated, .highFalling, .multipleBoluses, .changingModel].contains(self) {
            doses.append(bolus("synthetic-dose-1", -70, 2))
        }
        if self == .multipleBoluses || self == .changingModel {
            doses.append(bolus("synthetic-dose-2", -45, 1, self == .changingModel ? .fiasp : .humalog))
        }
        if self == .suspension {
            doses.append(.init(id: "synthetic-suspension", kind: .suspension, start: at(-45), end: at(-15),
                               availableAt: at(-15), deliveredUnits: 0, model: .humalog))
        }
        var meals: [Snapshot.Meal] = []
        if [.meal, .underestimated, .delayed, .changingSchedule].contains(self) {
            let date = at(self == .delayed ? -180 : -35)
            meals = [.init(id: "synthetic-meal", date: date, availableAt: date, grams: self == .underestimated ? 10 : 40,
                           absorptionMinutes: self == .delayed ? 300 : 180)]
        }
        let switchDate = at(45)
        let schedule: [Snapshot.Schedule] = self == .changingSchedule ? [
            .init(start: start, end: switchDate, knownAt: start, basal: 0.8, sensitivity: 45, carbRatio: 10),
            .init(start: switchDate, end: end, knownAt: start, basal: 0.9, sensitivity: 55, carbRatio: 12)
        ] : [.init(start: start, end: end, knownAt: start, basal: 0.8, sensitivity: 45, carbRatio: 10)]
        return .init(reference: time, historyStarts: start, historyCompleteThrough: time, glucose: glucose,
                     doses: doses, meals: meals, schedule: schedule)
    }
}
#endif
