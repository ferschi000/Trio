import Foundation

#if (DEBUG && targetEnvironment(simulator)) || (MYTRIO_PREDICTION_TESTFLIGHT && os(iOS) && !targetEnvironment(simulator)) || MYTRIO_PREDICTION_TEST
struct PredictionSnapshot: Codable, Equatable, Sendable {
    struct Glucose: Codable, Equatable, Sendable {
        let date: Date
        let availableAt: Date
        let mgdL: Double
    }

    struct Dose: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable { case bolus, basal, temporaryBasal, suspension }
        enum Model: String, Codable, Sendable { case humalog, novolog, apidra, fiasp, lyumjev }
        let id: String
        let kind: Kind
        let start: Date
        let end: Date
        let availableAt: Date
        let deliveredUnits: Double
        let model: Model
    }

    struct Meal: Codable, Equatable, Sendable {
        let id: String
        let date: Date
        let availableAt: Date
        let grams: Double
        let absorptionMinutes: Double
    }

    struct Schedule: Codable, Equatable, Sendable {
        let start: Date
        let end: Date
        let knownAt: Date
        let basal: Double
        let sensitivity: Double
        let carbRatio: Double
    }

    enum Problem: String, Error {
        case incompleteHistory, invalidGlucose, staleGlucose, invalidDose, invalidMeal, invalidSchedule, invalidScenario
        case duplicateDose, overlappingBasal
    }

    static let step: TimeInterval = 300
    static let lookback: TimeInterval = 16 * 3600
    static let horizon: TimeInterval = 370 * 60

    let reference: Date
    let historyStarts: Date
    let historyCompleteThrough: Date
    let glucose: [Glucose]
    let doses: [Dose]
    let meals: [Meal]
    let schedule: [Schedule]

    func validate() throws {
        guard reference.timeIntervalSince1970.isFinite,
              historyStarts <= reference.addingTimeInterval(-Self.lookback),
              historyCompleteThrough == reference else { throw Problem.incompleteHistory }
        guard let latest = glucose.last else { throw Problem.invalidGlucose }
        guard (0...600).contains(reference.timeIntervalSince(latest.date)) else { throw Problem.staleGlucose }
        guard glucose.count <= 400, glucose.filter({ latest.date.timeIntervalSince($0.date) <= 900 }).count >= 3,
              glucose.allSatisfy({ (20...600).contains($0.mgdL) && $0.date >= historyStarts &&
                  $0.date <= $0.availableAt && $0.availableAt <= reference }),
              zip(glucose, glucose.dropFirst()).allSatisfy({ $0.0.date < $0.1.date })
        else { throw Problem.invalidGlucose }
        guard Set(doses.map(\.id)).count == doses.count else { throw Problem.duplicateDose }
        guard doses.count <= 1500,
              doses.allSatisfy({ dose in
                  !dose.id.isEmpty && dose.start >= historyStarts && dose.start <= dose.end &&
                      dose.end <= dose.availableAt && dose.availableAt <= reference &&
                      (0...100).contains(dose.deliveredUnits) &&
                      (dose.kind == .bolus || dose.start < dose.end) &&
                      (dose.kind != .suspension || dose.deliveredUnits == 0)
              }) else { throw Problem.invalidDose }
        let basal = doses.filter { $0.kind != .bolus }.sorted { $0.start < $1.start }
        guard zip(basal, basal.dropFirst()).allSatisfy({ $0.0.end <= $0.1.start }) else { throw Problem.overlappingBasal }
        guard meals.count <= 400, Set(meals.map(\.id)).count == meals.count,
              meals.allSatisfy({ !$0.id.isEmpty && $0.date >= historyStarts && $0.date <= $0.availableAt &&
                  $0.availableAt <= reference && (0.01...300).contains($0.grams) &&
                  (15...360).contains($0.absorptionMinutes) }) else { throw Problem.invalidMeal }
        guard let first = schedule.first, let last = schedule.last,
              first.start <= historyStarts, last.end >= reference.addingTimeInterval(Self.horizon),
              schedule.count <= 256, schedule.allSatisfy({ $0.start < $0.end && $0.knownAt <= reference &&
                  (0...30).contains($0.basal) && (1...500).contains($0.sensitivity) &&
                  (1...150).contains($0.carbRatio) }),
              zip(schedule, schedule.dropFirst()).allSatisfy({ $0.0.end == $0.1.start })
        else { throw Problem.invalidSchedule }
    }
}

struct PredictionScenario: Equatable, Sendable {
    var grams: Double = 0
    var units: Double = 0
    var mealDelayMinutes: Int = 0
    var insulinDelayMinutes: Int = 0
    var absorptionMinutes: Int = 180
    var mealTime: Date?
    var insulinModel: PredictionSnapshot.Dose.Model? = .humalog

    var hasInputs: Bool { grams != 0 || units != 0 }

    func mealDate(relativeTo reference: Date) -> Date {
        mealTime ?? reference.addingTimeInterval(Double(mealDelayMinutes) * 60)
    }

    func validate() throws {
        guard (0...300).contains(grams), (0...30).contains(units),
              (0...120).contains(mealDelayMinutes), (0...120).contains(insulinDelayMinutes),
              (15...360).contains(absorptionMinutes), units == 0 || insulinModel != nil else {
            throw PredictionSnapshot.Problem.invalidScenario
        }
    }

    func validate(additionalTo snapshot: PredictionSnapshot) throws {
        try validate()
        let mealDate = mealDate(relativeTo: snapshot.reference)
        let insulinDate = snapshot.reference.addingTimeInterval(Double(insulinDelayMinutes) * 60)
        let latestMeal = snapshot.reference.addingTimeInterval(120 * 60)
        guard grams == 0 || (snapshot.historyStarts...latestMeal).contains(mealDate) else {
            throw PredictionSnapshot.Problem.invalidScenario
        }
        if grams > 0, snapshot.meals.contains(where: { $0.date == mealDate && $0.grams == grams }) {
            throw PredictionSnapshot.Problem.invalidScenario
        }
        if units > 0, snapshot.doses.contains(where: {
            $0.kind == .bolus && $0.start == insulinDate && $0.deliveredUnits == units
        }) {
            throw PredictionSnapshot.Problem.invalidScenario
        }
    }
    // A proposed immediate input may already have reached the store since the sheet opened.
    func checkRecentMatchingEntries(in snapshot: PredictionSnapshot) throws {
        let mealDate = mealDate(relativeTo: snapshot.reference)
        let insulinDate = snapshot.reference.addingTimeInterval(Double(insulinDelayMinutes) * 60)
        let recent: TimeInterval = 15 * 60
        let duplicateMeal = grams > 0 && snapshot.meals.contains {
            abs($0.date.timeIntervalSince(mealDate)) <= recent && abs($0.grams - grams) < 0.1
        }
        let duplicateDose = units > 0 && snapshot.doses.contains {
            $0.kind == .bolus && abs($0.start.timeIntervalSince(insulinDate)) <= recent &&
                abs($0.deliveredUnits - units) < 0.05
        }
        guard !duplicateMeal, !duplicateDose else { throw PredictionSnapshot.Problem.invalidScenario }
    }

}

#endif

struct ExperimentalPrediction: Equatable, Sendable {
    struct Point: Codable, Equatable, Sendable {
        let date: Date
        let mgdL: Double
    }
    struct Effect: Equatable, Sendable {
        let name: String
        let points: [Point]
    }
    let points: [Point]
    let effects: [Effect]
}
