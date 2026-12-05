import Foundation

enum MirrorTreatments {
    enum Failure: Error { case invalidRecord; case unsupportedEvent }

    struct Record: Decodable {
        let _id: String
        let id: String?
        let eventType: String
        let created_at: String
        let enteredBy: String?
        let srvModified: Double
        let rate: Double?
        let absolute: Double?
        let duration: Double?
        let insulin: Double?
        let carbs: Double?
        let targetBottom: Double?
        let targetTop: Double?
    }

    static func decode(_ data: Data, now: Date) throws -> [Record] {
        let records = try JSONDecoder().decode([Record].self, from: data)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fallback = ISO8601DateFormatter()
        guard records.count <= 1000,
              Set(records.map { $0._id }).count == records.count else {
            throw Failure.invalidRecord
        }
        func nonnegative(_ value: Double?) -> Bool {
            guard let value else { return false }
            return value.isFinite && value >= 0
        }
        for record in records {
            guard !record._id.isEmpty,
                  let date = formatter.date(from: record.created_at) ?? fallback.date(from: record.created_at),
                  date.timeIntervalSince(now) <= 60,
                  record.srvModified.isFinite, record.srvModified > 0 else {
                throw Failure.invalidRecord
            }
            switch record.eventType {
            case "Temp Basal":
                guard nonnegative(record.rate), nonnegative(record.absolute),
                      record.rate == record.absolute, nonnegative(record.duration),
                      record.insulin == nil, record.carbs == nil else { throw Failure.invalidRecord }
            case "SMB":
                guard nonnegative(record.insulin), record.carbs == nil,
                      record.rate == nil, record.absolute == nil else { throw Failure.invalidRecord }
            case "Temporary Target":
                guard let low = record.targetBottom, let high = record.targetTop,
                      low.isFinite, high.isFinite, low >= 0, high >= low,
                      nonnegative(record.duration), record.insulin == nil,
                      record.carbs == nil else { throw Failure.invalidRecord }
            default:
                // Unreviewed event formats must not silently disappear from the display.
                throw Failure.unsupportedEvent
            }
        }
        return records
    }
}
