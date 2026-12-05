@testable import Trio
import Foundation
import XCTest

final class MirrorLaunchPolicyTests: XCTestCase {
    func testNormalRoute() {
        XCTAssertEqual(MirrorLaunchPolicy.route(selection: .selected(.normal)), .existingNormal)
    }

    func testMirrorBlockedByDefault() {
        XCTAssertEqual(MirrorLaunchPolicy.route(selection: .selected(.mirror)), .blocked)
    }

    func testMirrorRequiresExplicitIsolationVerification() {
        XCTAssertEqual(MirrorLaunchPolicy.route(selection: .selected(.mirror), isolationVerified: true), .isolatedMirror)
    }

    func testInvalidSelectionNeverFallsBackToNormal() {
        XCTAssertEqual(MirrorLaunchPolicy.route(selection: .invalid), .blocked)
        XCTAssertEqual(MirrorLaunchPolicy.route(selection: .invalid, isolationVerified: true), .blocked)
    }

    func testPersistedSelection() throws {
        let suite = "MirrorLaunchPolicyTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(MirrorLaunchPolicy.route(selection: MirrorOperatingMode.requested(in: defaults)), .existingNormal)
        MirrorOperatingMode.request(.mirror, in: defaults)
        XCTAssertEqual(MirrorLaunchPolicy.route(selection: MirrorOperatingMode.requested(in: defaults)), .blocked)
        defaults.set("unknown-mode", forKey: "myTrio.requestedOperatingMode")
        XCTAssertEqual(MirrorLaunchPolicy.route(selection: MirrorOperatingMode.requested(in: defaults)), .blocked)
        defaults.set(42, forKey: "myTrio.requestedOperatingMode")
        XCTAssertEqual(MirrorLaunchPolicy.route(selection: MirrorOperatingMode.requested(in: defaults)), .blocked)
    }
}
