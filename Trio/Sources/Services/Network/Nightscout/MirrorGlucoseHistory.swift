import Foundation

/// Display-only data. Never import these records into the local dosing database.
enum MirrorGlucoseHistory {
    enum Failure: Error {
        case invalidHistory
        case staleHistory
    }

    struct Entry: Decodable {
        let type: String
        let sgv: Int
        let date: Double
        let direction: String?
    }

    static func decode(_ data: Data, now: Date, maximumAge: TimeInterval = 600) throws -> [Entry] {
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        guard !entries.isEmpty, entries.count <= 288,
              maximumAge.isFinite, maximumAge > 0 else {
            throw Failure.invalidHistory
        }
        let nowMilliseconds = now.timeIntervalSince1970 * 1000
        guard entries.allSatisfy({
            $0.type == "sgv" && (20...600).contains($0.sgv) &&
                $0.date.isFinite && $0.date >= nowMilliseconds - 86_520_000 &&
                $0.date <= nowMilliseconds + 60_000
        }) else {
            throw Failure.invalidHistory
        }
        let sorted = entries.filter { $0.date >= nowMilliseconds - 86_400_000 }.sorted { $0.date < $1.date }
        guard Set(sorted.map { $0.date }).count == sorted.count,
              let latest = sorted.last else {
            throw Failure.invalidHistory
        }
        guard nowMilliseconds - latest.date <= maximumAge * 1000 else {
            throw Failure.staleHistory
        }
        return sorted
    }
}
