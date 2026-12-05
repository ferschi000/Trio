import Foundation

/// Display-only profile; never imported into local therapy settings.
enum MirrorProfile {
    enum Failure: Error { case invalidProfile }
    struct Segment: Decodable {
        let time: String
        let timeAsSeconds: Int
        let value: Double
    }
    struct Profile: Decodable {
        let units: String
        let timezone: String
        let dia: Double
        let basal: [Segment]
        let sens: [Segment]
        let carbratio: [Segment]
        let target_low: [Segment]
        let target_high: [Segment]
    }
    private struct Header: Decodable {
        let startDate: String
    }
    private struct Record: Decodable {
        let startDate: String
        let defaultProfile: String
        let units: String
        let store: [String: Profile]
    }
    static func decode(_ data: Data, now: Date) throws -> Profile {
        let decoder = JSONDecoder()
        let records = try JSONSerialization.jsonObject(with: data)
        guard let rows = records as? [[String: Any]], !rows.isEmpty else {
            throw Failure.invalidProfile
        }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let standard = ISO8601DateFormatter()
        var candidates: [(Data, Date)] = []
        for row in rows {
            let bytes = try JSONSerialization.data(withJSONObject: row)
            let header = try decoder.decode(Header.self, from: bytes)
            guard let date = fractional.date(from: header.startDate) ?? standard.date(from: header.startDate) else {
                throw Failure.invalidProfile
            }
            if date <= now { candidates.append((bytes, date)) }
        }
        let sorted = candidates.sorted { $0.1 > $1.1 }
        guard let latest = sorted.first,
              sorted.count == 1 || sorted[1].1 != latest.1 else { throw Failure.invalidProfile }
        let record = try decoder.decode(Record.self, from: latest.0)
        guard let profile = record.store[record.defaultProfile],
              record.units == "mg/dl", profile.units == "mg/dl",
              TimeZone(identifier: profile.timezone) != nil,
              profile.dia.isFinite, profile.dia > 0 else { throw Failure.invalidProfile }
        func valid(_ segments: [Segment], allowZero: Bool = false) -> Bool {
            guard segments.first?.timeAsSeconds == 0 else { return false }
            var previous = -1
            for segment in segments {
                let seconds = segment.timeAsSeconds
                guard (0..<86400).contains(seconds), seconds % 60 == 0,
                      seconds > previous, segment.value.isFinite,
                      allowZero ? segment.value >= 0 : segment.value > 0,
                      segment.time == String(format: "%02d:%02d", seconds / 3600, seconds % 3600 / 60)
                else { return false }
                previous = seconds
            }
            return true
        }
        guard valid(profile.basal, allowZero: true), valid(profile.sens),
              valid(profile.carbratio), valid(profile.target_low), valid(profile.target_high)
        else { throw Failure.invalidProfile }
        return profile
    }
}
