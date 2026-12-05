import Foundation

/// Read-only Nightscout history. Never use as input to insulin dosing.
enum MirrorTreatmentHistory {
    enum Failure: Error { case invalidRecord, duplicateRecord, unsupportedEvent }
    enum Kind: String, Decodable {
        case basal = "Temp Basal"
        case smb = "SMB"
        case bolus = "Bolus"
        case carbs = "Carb Correction"
        case target = "Temporary Target"
        case exercise = "Exercise"
        case siteChange = "Site Change"
        case note = "Note"
    }
    struct Entry: Decodable {
        let _id: String
        let id: String?
        let eventType: Kind
        let enteredBy: String
        let created_at: String
        let srvModified: Double
        let rate: Double?
        let absolute: Double?
        let duration: Double?
        let insulin: Double?
        let carbs: Double?
        let fat: Double?
        let protein: Double?
        let targetBottom: Double?
        let targetTop: Double?
        let notes: String?
    }
    static func decode(_ data: Data, now: Date) throws -> [Entry] {
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        guard entries.count < 1000 else { throw Failure.invalidRecord }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let standard = ISO8601DateFormatter()
        var seen = Set<String>()
        var parsed: [(Entry, Date)] = []
        func nonnegative(_ value: Double?) -> Bool {
            guard let value else { return false }
            return value.isFinite && value >= 0
        }
        for entry in entries {
            guard !entry._id.isEmpty, entry.enteredBy == "Trio",
                  entry.srvModified.isFinite, entry.srvModified > 0,
                  let date = fractional.date(from: entry.created_at) ?? standard.date(from: entry.created_at),
                  date >= now.addingTimeInterval(-86_520),
                  date <= now.addingTimeInterval(60) else { throw Failure.invalidRecord }
            guard seen.insert(entry._id).inserted else { throw Failure.duplicateRecord }
            switch entry.eventType {
            case .basal:
                guard nonnegative(entry.rate), nonnegative(entry.absolute),
                      entry.rate == entry.absolute, nonnegative(entry.duration),
                      entry.insulin == nil, entry.carbs == nil else { throw Failure.invalidRecord }
            case .smb, .bolus:
                guard nonnegative(entry.insulin), entry.carbs == nil else { throw Failure.invalidRecord }
            case .carbs:
                guard nonnegative(entry.carbs), entry.insulin == nil else { throw Failure.invalidRecord }
            case .target:
                guard let low = entry.targetBottom, let high = entry.targetTop,
                      low.isFinite, high.isFinite, low > 0, high >= low,
                      nonnegative(entry.duration) else { throw Failure.invalidRecord }
            case .exercise:
                guard nonnegative(entry.duration) else { throw Failure.invalidRecord }
            case .siteChange, .note:
                break
            }
            parsed.append((entry, date))
        }
        return parsed.sorted { $0.1 < $1.1 }.map { $0.0 }
    }
}
