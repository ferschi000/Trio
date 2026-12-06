import Foundation

@main
struct PredictionChecks {
    static func main() throws {
        for fixture in PredictionFixture.allCases { try fixture.snapshot.validate() }
        let stable = PredictionFixture.stable.snapshot
        func revise(glucose: [PredictionSnapshot.Glucose]? = nil, doses: [PredictionSnapshot.Dose]? = nil,
                    meals: [PredictionSnapshot.Meal]? = nil, coverage: Date? = nil) -> PredictionSnapshot {
            .init(reference: stable.reference, historyStarts: stable.historyStarts,
                  historyCompleteThrough: coverage ?? stable.historyCompleteThrough, glucose: glucose ?? stable.glucose,
                  doses: doses ?? stable.doses, meals: meals ?? stable.meals, schedule: stable.schedule)
        }
        let late = stable.reference.addingTimeInterval(60)
        let rejected: [(PredictionSnapshot, PredictionSnapshot.Problem)] = [
            (revise(glucose: []), .invalidGlucose),
            (revise(glucose: Array(stable.glucose.dropLast(3))), .staleGlucose),
            (revise(glucose: Array(stable.glucose.dropLast()) + [
                .init(date: stable.reference, availableAt: late, mgdL: 110)
            ]), .invalidGlucose),
            (revise(doses: [.init(id: "late-dose", kind: .bolus, start: stable.reference, end: stable.reference,
                                  availableAt: late, deliveredUnits: 1, model: .humalog)]), .invalidDose),
            (revise(meals: [.init(id: "late-meal", date: stable.reference, availableAt: late,
                                  grams: 20, absorptionMinutes: 180)]), .invalidMeal),
            (revise(coverage: late), .incompleteHistory)
        ]
        for (input, failure) in rejected {
            do {
                try input.validate()
                fatalError("Unexpected validation success")
            } catch let error as PredictionSnapshot.Problem {
                precondition(error == failure)
            }
        }
        try PredictionScenario(grams: 10, units: 1, insulinDelayMinutes: 30).validate()
        do { try PredictionScenario(grams: .nan).validate(); fatalError("Expected invalid scenario") }
        catch PredictionSnapshot.Problem.invalidScenario {}

        let chosenTime = stable.reference.addingTimeInterval(-1200)
        let form = PredictionScenario(grams: 15, units: 1.5, mealTime: chosenTime, insulinModel: .lyumjev)
        precondition(form.hasInputs && form.mealDate(relativeTo: stable.reference) == chosenTime)
        try form.validate(additionalTo: stable)
        do {
            try PredictionScenario(units: 1.5, insulinModel: nil).validate()
            fatalError("Expected missing insulin model rejection")
        } catch PredictionSnapshot.Problem.invalidScenario {}
        do {
            try PredictionScenario(grams: 15, mealTime: stable.historyStarts.addingTimeInterval(-60))
                .validate(additionalTo: stable)
            fatalError("Expected backdated meal outside the model window to be rejected")
        } catch PredictionSnapshot.Problem.invalidScenario {}

        let savedMeal = revise(meals: [
            .init(id: "saved", date: stable.reference, availableAt: stable.reference, grams: 20, absorptionMinutes: 180)
        ])
        try savedMeal.validate()
        do {
            try PredictionScenario(grams: 20).validate(additionalTo: savedMeal)
            fatalError("Expected duplicate meal rejection")
        } catch PredictionSnapshot.Problem.invalidScenario {}

        let offGrid = revise(glucose: stable.glucose.map {
            .init(date: $0.date.addingTimeInterval(-43), availableAt: $0.availableAt, mgdL: $0.mgdL)
        })
        try offGrid.validate()
        let recent = stable.reference.addingTimeInterval(-600)
        let recentInputs = revise(doses: [
            .init(id: "recent-dose", kind: .bolus, start: recent, end: recent,
                  availableAt: recent, deliveredUnits: 1.5, model: .fiasp)
        ], meals: [
            .init(id: "recent-meal", date: recent, availableAt: recent, grams: 20, absorptionMinutes: 180)
        ])
        for scenario in [PredictionScenario(grams: 20), PredictionScenario(units: 1.5)] {
            do {
                try scenario.checkRecentMatchingEntries(in: recentInputs)
                fatalError("Expected duplicate recently saved entry rejection")
            } catch PredictionSnapshot.Problem.invalidScenario {}
        }
        try PredictionScenario(grams: 20, units: 1.5, mealDelayMinutes: 30, insulinDelayMinutes: 30)
            .checkRecentMatchingEntries(in: recentInputs)

        let observedAt = stable.reference.addingTimeInterval(900)
        let observations = [ExperimentalPrediction.Point(date: observedAt, mgdL: 60)]
        let scores = try PredictionEvaluation.score([
            .init(snapshot: stable, actual: observations, comparisons: [
                  "Trio UAM": .init(issuedAt: stable.reference, points: [.init(date: observedAt, mgdL: 90)]),
                  "Future": .init(issuedAt: late, points: observations)
              ])
        ]) { input in
            precondition(input == stable)
            return .init(points: [.init(date: observedAt, mgdL: 80)], effects: [])
        }
        let model = scores.first { $0.series == "myTrio" && $0.minutes == 15 }
        precondition(model?.mae == 20 && model?.rmse == 20 && model?.bias == 20 && model?.missedLow == 1)
        precondition(!scores.contains { $0.series == "Future" })
        precondition(model?.fallingMAE == 20 && model?.risingMAE == nil)
        precondition(scores.first { $0.series == "Trio UAM" && $0.minutes == 15 }?.mae == 30)
        precondition(scores.first { $0.series == "myTrio" && $0.minutes == 60 }?.mae == nil)
        print("PASS: 12 synthetic inputs, freshness, delivery and carb availability, off-grid CGM, recent and exact duplicate inputs, offline metrics")
    }
}
