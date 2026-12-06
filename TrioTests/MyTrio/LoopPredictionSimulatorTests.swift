#if DEBUG && targetEnvironment(simulator)
import Foundation
import XCTest
@testable import Trio

final class LoopPredictionSimulatorTests: XCTestCase {
    func testNativeLoopKitPredictionAcrossFixtures() throws {
        for fixture in PredictionFixture.allCases {
            let input = fixture.snapshot
            let prediction = try LoopPredictionEngine.calculate(input)
            XCTAssertEqual(prediction.points.count, 75, fixture.rawValue)
            XCTAssertEqual(prediction.points.first?.mgdL, input.glucose.last?.mgdL, fixture.rawValue)
            XCTAssertEqual(prediction.points.last?.date, input.reference.addingTimeInterval(370 * 60))
            XCTAssertEqual(prediction, try LoopPredictionEngine.calculate(input))
            XCTAssertTrue(prediction.points.allSatisfy { $0.mgdL.isFinite })
            XCTAssertEqual(prediction.effects.count, 4)
        }
    }

    func testStableAndHypotheticalInputsStaySeparate() throws {
        let input = PredictionFixture.stable.snapshot
        let baseline = try LoopPredictionEngine.calculate(input)
        let meal = try LoopPredictionEngine.calculate(input, scenario: .init(grams: 20))
        let dose = try LoopPredictionEngine.calculate(input, scenario: .init(units: 1))
        let both = try LoopPredictionEngine.calculate(input, scenario: .init(grams: 20, units: 1))
        XCTAssertTrue(baseline.points.allSatisfy { abs($0.mgdL - 110) < 0.00001 })
        XCTAssertNotEqual(meal.points, baseline.points)
        XCTAssertNotEqual(dose.points, baseline.points)
        XCTAssertNotEqual(both.points, meal.points)
        XCTAssertEqual(baseline, try LoopPredictionEngine.calculate(input))
        XCTAssertTrue(input.doses.isEmpty && input.meals.isEmpty)
    }

    func testStandardAndIntegralCorrectionUseTheIdenticalInput() throws {
        let input = PredictionFixture.underestimated.snapshot
        let standard = try LoopPredictionEngine.calculate(input)
        let integral = try LoopPredictionEngine.calculate(input, integralCorrection: true)
        XCTAssertEqual(standard.points.first, integral.points.first)
        XCTAssertEqual(standard.effects.first, integral.effects.first)
        XCTAssertEqual(standard.effects.dropFirst().first, integral.effects.dropFirst().first)
    }
}
#endif
