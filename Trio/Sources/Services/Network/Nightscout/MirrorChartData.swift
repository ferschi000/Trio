import Foundation

/// Presentation data only. No interpolation, dosing or database writes.
struct MirrorChartData {
    struct Point: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }
    struct Curve: Identifiable {
        let id: String
        let points: [Point]
    }
    struct Event: Identifiable {
        let id: String
        let date: Date
        let kind: MirrorTreatmentHistory.Kind
        let value: Double
        let durationMinutes: Double?
    }
    enum Failure: Error { case invalidDate }
    let glucose: [Point]
    let forecasts: [Curve]
    let events: [Event]

    init(snapshot: MirrorReadClient.DisplaySnapshot) throws {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let standard = ISO8601DateFormatter()
        func parse(_ value: String) throws -> Date {
            guard let date = fractional.date(from: value) ?? standard.date(from: value) else {
                throw Failure.invalidDate
            }
            return date
        }
        glucose = snapshot.glucose.map {
            Point(date: Date(timeIntervalSince1970: $0.date / 1000), value: Double($0.sgv))
        }
        let decision = snapshot.device.openaps.suggested
        let origin = try parse(decision.timestamp)
        let forecast = decision.predBGs
        let series: [(String, [Int]?)] = [
            ("IOB", forecast?.IOB), ("ZT", forecast?.ZT),
            ("COB", forecast?.COB), ("UAM", forecast?.UAM)
        ]
        // Candidate five-minute forecast spacing; verify against the source
        // algorithm before enabling the chart in a live mirror.
        forecasts = series.compactMap { name, values in
            guard let values else { return nil }
            return Curve(id: name, points: values.enumerated().map { index, value in
                Point(date: origin.addingTimeInterval(Double(index) * 300), value: Double(value))
            })
        }
        events = try snapshot.treatments.compactMap { entry in
            let value: Double?
            switch entry.eventType {
            case .basal: value = entry.rate
            case .smb, .bolus: value = entry.insulin
            case .carbs: value = entry.carbs
            default: return nil
            }
            guard let value else { return nil }
            return Event(id: entry._id, date: try parse(entry.created_at),
                         kind: entry.eventType, value: value,
                         durationMinutes: entry.duration)
        }
    }
}
