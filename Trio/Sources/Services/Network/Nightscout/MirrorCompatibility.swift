import Foundation

/// Isolated validation foundation. Does not connect to a pump, run a loop,
/// publish live data, or grant access to the existing Nightscout writer.
enum MirrorCompatibility {
    enum Failure: Error, Equatable {
        case unapprovedVersion
        case invalidPayload
        case staleTimestamp
        case unsafeServerStatus
        case unsupportedUnits
        case unsafePermissions
    }

    struct ApprovedVersions {
        let nightscout: String
        let trio: String
    }

    // Initial candidate pair; full endpoint and integration tests are still required.
    static let initialVersions = ApprovedVersions(nightscout: "15.0.9", trio: "1.0.2")

    struct Snapshot: Decodable {
        let device: String
        let openaps: OpenAPS
        let created_at: String

        struct OpenAPS: Decodable {
            let version: String
            let suggested: Decision
        }

        struct Decision: Decodable {
            let timestamp: String
            let reason: String
            let bg: Double
            let eventualBG: Double
            let IOB: Double
            let COB: Double
            let ISF: Double
            let CR: Double
            let current_target: Double
            let insulinReq: Double
            let minDelta: Double?
            let expectedDelta: Double?
            let minGuardBG: Double?
            let minPredBG: Double?
            let threshold: Double?
            let TDD: Double?
            let sensitivityRatio: Double?
            let predBGs: Forecast?

            struct Forecast: Decodable {
                let IOB: [Int]?
                let ZT: [Int]?
                let COB: [Int]?
                let UAM: [Int]?
            }
        }
    }

    private struct ServerStatus: Decodable {
        let version: String
        let status: String
        let apiEnabled: Bool
        let runtimeState: String
        let settings: Settings
        let authorized: Authorization

        struct Settings: Decodable {
            let units: String
        }

        struct Authorization: Decodable {
            let permissionGroups: [[String]]
        }
    }

    /// No implicit version approval. The caller must supply a reviewed pair.
    /// This validates device status only; it is not sufficient to enable a mirror UI.
    static func validate(
        statusData: Data,
        deviceData: Data,
        approved: ApprovedVersions,
        now: Date,
        maximumAge: TimeInterval = 600
    ) throws -> Snapshot {
        let decoder = JSONDecoder()
        let status = try decoder.decode(ServerStatus.self, from: statusData)
        guard status.status == "ok", status.apiEnabled, status.runtimeState == "loaded" else {
            throw Failure.unsafeServerStatus
        }
        guard status.settings.units == "mg/dl" else { throw Failure.unsupportedUnits }
        let permissions = status.authorized.permissionGroups.flatMap { $0 }
        guard !permissions.isEmpty, Set(permissions) == Set(["*:*:read"]) else {
            throw Failure.unsafePermissions
        }
        let snapshots = try decoder.decode([Snapshot].self, from: deviceData)
        guard snapshots.count == 1, let snapshot = snapshots.first,
              snapshot.device == "Trio" else { throw Failure.invalidPayload }
        guard !approved.nightscout.isEmpty, !approved.trio.isEmpty,
              status.version == approved.nightscout,
              snapshot.openaps.version == approved.trio else { throw Failure.unapprovedVersion }
        let decision = snapshot.openaps.suggested
        guard !decision.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              [decision.bg, decision.eventualBG, decision.IOB, decision.COB,
               decision.ISF, decision.CR, decision.current_target, decision.insulinReq].allSatisfy({ $0.isFinite }),
              decision.bg > 0, decision.ISF > 0, decision.CR > 0,
              decision.current_target > 0, decision.COB >= 0 else { throw Failure.invalidPayload }
        let optionalValues = [decision.minDelta, decision.expectedDelta, decision.minGuardBG,
                              decision.minPredBG, decision.threshold, decision.TDD, decision.sensitivityRatio]
        guard optionalValues.compactMap({ $0 }).allSatisfy({ $0.isFinite }) else {
            throw Failure.invalidPayload
        }
        if let forecast = decision.predBGs {
            for curve in [forecast.IOB, forecast.ZT, forecast.COB, forecast.UAM].compactMap({ $0 }) {
                guard !curve.isEmpty, curve.count <= 288,
                      curve.allSatisfy({ (1...1000).contains($0) }) else {
                    throw Failure.invalidPayload
                }
            }
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fallback = ISO8601DateFormatter()
        var dates: [Date] = []
        for value in [snapshot.created_at, decision.timestamp] {
            guard let date = formatter.date(from: value) ?? fallback.date(from: value),
                  maximumAge.isFinite, maximumAge > 0,
                  now.timeIntervalSince(date) >= -60,
                  now.timeIntervalSince(date) <= maximumAge else { throw Failure.staleTimestamp }
            dates.append(date)
        }
        guard dates[1].timeIntervalSince(dates[0]) <= 60,
              dates[0].timeIntervalSince(dates[1]) <= maximumAge else {
            throw Failure.staleTimestamp
        }
        return snapshot
    }
}
