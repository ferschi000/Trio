#if (DEBUG && targetEnvironment(simulator)) || (MYTRIO_PREDICTION_TESTFLIGHT && os(iOS) && !targetEnvironment(simulator))
import Foundation
import HealthKit
import LoopKit

enum LoopPredictionEngine {
    // LoopKit is the existing Trio dependency. No stores or dose recommendations are used.
    static let version = "LoopKit f974241f · Standard RC"

    static func calculate(
        _ snapshot: PredictionSnapshot, scenario: PredictionScenario = .init(),
        integralCorrection: Bool = false
    ) throws -> ExperimentalPrediction {
        try snapshot.validate()
        try scenario.validate(additionalTo: snapshot)
        guard let latest = snapshot.glucose.last else { throw PredictionSnapshot.Problem.invalidGlucose }
        try Task.checkCancellation()

        let mgdL = HKUnit.milligramsPerDeciliter
        func quantity(_ value: Double) -> HKQuantity { HKQuantity(unit: mgdL, doubleValue: value) }
        let samples = snapshot.glucose.map { StoredGlucoseSample(startDate: $0.date, quantity: quantity($0.mgdL)) }
        let schedules = snapshot.schedule
        func timeline<T>(_ value: (PredictionSnapshot.Schedule) -> T) -> [AbsoluteScheduleValue<T>] {
            schedules.map { .init(startDate: $0.start, endDate: $0.end, value: value($0)) }
        }
        let settings = LoopAlgorithmSettings(
            basal: timeline { $0.basal },
            sensitivity: timeline { quantity($0.sensitivity) },
            carbRatio: timeline { $0.carbRatio },
            target: timeline { _ in quantity(95)...quantity(110) },
            delta: PredictionSnapshot.step, insulinActivityDuration: PredictionSnapshot.horizon,
            useIntegralRetrospectiveCorrection: integralCorrection
        )

        var doses = snapshot.doses.map { dose -> DoseEntry in
            let type: DoseType
            switch dose.kind {
            case .bolus: type = .bolus
            case .basal: type = .basal
            case .temporaryBasal: type = .tempBasal
            case .suspension: type = .suspend
            }
            return DoseEntry(type: type, startDate: dose.start, endDate: dose.end, value: dose.deliveredUnits,
                             unit: .units, deliveredUnits: dose.deliveredUnits, syncIdentifier: dose.id,
                             insulinType: insulinType(for: dose.model))
        }
        var carbs = snapshot.meals.map {
            StoredCarbEntry(startDate: $0.date, quantity: HKQuantity(unit: .gram(), doubleValue: $0.grams),
                            syncIdentifier: $0.id, absorptionTime: $0.absorptionMinutes * 60)
        }
        func future(_ minutes: Int) -> Date {
            snapshot.reference.addingTimeInterval(Double(minutes) * 60)
        }
        if scenario.units > 0, let model = scenario.insulinModel {
            doses.append(DoseEntry(type: .bolus, startDate: future(scenario.insulinDelayMinutes), value: scenario.units,
                                   unit: .units, deliveredUnits: scenario.units, insulinType: insulinType(for: model)))
        }
        if scenario.grams > 0 {
            carbs.append(StoredCarbEntry(startDate: scenario.mealDate(relativeTo: snapshot.reference),
                                         quantity: HKQuantity(unit: .gram(), doubleValue: scenario.grams),
                                         absorptionTime: Double(scenario.absorptionMinutes) * 60))
        }
        let native = try LoopAlgorithm.generatePrediction(
            input: LoopPredictionInput(glucoseHistory: samples, doses: doses.sorted { $0.startDate < $1.startDate },
                                       carbEntries: carbs.sorted { $0.startDate < $1.startDate }, settings: settings),
            startDate: latest.date
        )
        try Task.checkCancellation()
        let raw = native.glucose.map {
            ExperimentalPrediction.Point(date: $0.startDate, mgdL: $0.quantity.doubleValue(for: mgdL))
        }
        let end = latest.date.addingTimeInterval(PredictionSnapshot.horizon)
        guard raw.first?.date == latest.date, raw.last.map({ $0.date >= end }) == true,
              raw.allSatisfy({ $0.mgdL.isFinite }),
              zip(raw, raw.dropFirst()).allSatisfy({ $0.0.date < $0.1.date })
        else { throw PredictionSnapshot.Problem.invalidGlucose }

        // Fill sparse native samples on the display grid with piecewise-linear interpolation.
        var position = 0
        let points = stride(from: 0.0, through: PredictionSnapshot.horizon, by: PredictionSnapshot.step).map { offset in
            let date = latest.date.addingTimeInterval(offset)
            while position + 1 < raw.count, raw[position + 1].date <= date { position += 1 }
            let left = raw[position]
            guard left.date != date, position + 1 < raw.count else { return left }
            let right = raw[position + 1]
            let fraction = date.timeIntervalSince(left.date) / right.date.timeIntervalSince(left.date)
            return .init(date: date, mgdL: left.mgdL + fraction * (right.mgdL - left.mgdL))
        }
        let effects = [
            ("Insulin", native.effects.insulin), ("Kohlenhydrate", native.effects.carbs),
            ("Momentum", native.effects.momentum), ("Retrospective Correction", native.effects.retrospectiveCorrection)
        ].map { name, series in
            let baseline = series.last(where: { $0.startDate <= latest.date })?.quantity.doubleValue(for: mgdL)
            let points = series.filter { (latest.date...end).contains($0.startDate) }.map {
                let value = $0.quantity.doubleValue(for: mgdL)
                return ExperimentalPrediction.Point(date: $0.startDate, mgdL: value - (baseline ?? value))
            }
            return ExperimentalPrediction.Effect(name: name, points: points)
        }
        return ExperimentalPrediction(points: points, effects: effects)
    }
    private static func insulinType(for model: PredictionSnapshot.Dose.Model) -> InsulinType {
        switch model {
        case .humalog: return .humalog
        case .novolog: return .novolog
        case .apidra: return .apidra
        case .fiasp: return .fiasp
        case .lyumjev: return .lyumjev
        }
    }

}
#endif
