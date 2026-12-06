#if (DEBUG && targetEnvironment(simulator)) || (MYTRIO_PREDICTION_TESTFLIGHT && os(iOS) && !targetEnvironment(simulator))
import CoreData
import Foundation
import LoopKit
import Swinject

enum TrioPredictionSnapshotReader {
    enum Unavailable: String, LocalizedError {
        case profiles = "Die gespeicherten Basal-, ISF- oder Kohlenhydratprofile fehlen oder sind ungültig."
        case pumpStatus = "Trio hat keinen aktuellen gespeicherten Pumpenstatus."
        case pendingBasal = "Eine Basalabgabe ist noch nicht abgeschlossen oder bestätigt."
        case pendingBolus = "Ein Bolus ist noch nicht abgeschlossen oder bestätigt."
        case incompletePumpEvent = "Bei einem gespeicherten Pumpenereignis fehlen Zeit, Kennung oder Typ."
        case pumpSuspension = "Die Prognose kann eine Pumpenunterbrechung in der Historie noch nicht auswerten."
        case incompleteBasal = "Bei einer temporären Basalrate fehlen der Eintrag oder gültige Zeitgrenzen."
        case missingBasalDelivery = "Für eine abgeschlossene temporäre Basalrate fehlt die bestätigte Insulinmenge."
        case incompleteBolus = "Bei einem gespeicherten Bolus fehlen Abgabemenge oder gültiger Zeitpunkt."
        case insulinModel = "Für mindestens eine Abgabe fehlt ein unterstütztes Loop-Insulinmodell."
        case overrides = "Ein aktiver oder kürzlich verwendeter Profil-Override liegt außerhalb des Anzeigemodells."
        case meals = "Mindestens ein Kohlenhydrateintrag ist unvollständig oder ungültig."

        var errorDescription: String? { rawValue }
    }

    private typealias Profile = [Int: Double]

    static func read(reference: Date) async throws -> PredictionSnapshot {
        let start = reference.addingTimeInterval(-PredictionSnapshot.lookback)
        let schedule = try readSchedule(from: start, reference: reference)
        try Task.checkCancellation()
        let context = CoreDataStack.shared.newTaskContext()
        return try await context.perform {
            try context.setQueryGenerationFrom(.current)
            let pumpStatus = OpenAPS_Battery.fetchRequest()
            pumpStatus.predicate = NSPredicate(format: "date >= %@ AND date <= %@",
                                               reference.addingTimeInterval(-20 * 60) as NSDate, reference as NSDate)
            pumpStatus.fetchLimit = 1
            guard try !context.fetch(pumpStatus).isEmpty else { throw Unavailable.pumpStatus }

            let overrides = OverrideStored.fetchRequest()
            overrides.predicate = NSPredicate(format: "enabled == YES")
            overrides.fetchLimit = 1
            let runs = OverrideRunStored.fetchRequest()
            runs.predicate = NSPredicate(format: "startDate <= %@ AND (endDate == nil OR endDate >= %@)",
                                         reference as NSDate, start as NSDate)
            runs.fetchLimit = 1
            guard try context.fetch(overrides).isEmpty, try context.fetch(runs).isEmpty else { throw Unavailable.overrides }

            let glucoseRequest = GlucoseStored.fetchRequest()
            let glucoseStart = reference.addingTimeInterval(-3 * 3600)
            glucoseRequest.predicate = NSPredicate(format: "date >= %@ AND date <= %@ AND isManual == NO",
                                                    glucoseStart as NSDate, reference as NSDate)
            glucoseRequest.sortDescriptors = [NSSortDescriptor(key: "date", ascending: true)]
            let glucose = try context.fetch(glucoseRequest).map { row in
                guard let date = row.date else { throw PredictionSnapshot.Problem.invalidGlucose }
                return PredictionSnapshot.Glucose(date: date, availableAt: reference, mgdL: Double(row.glucose))
            }

            guard let latest = glucose.last else { throw PredictionSnapshot.Problem.invalidGlucose }
            guard reference.timeIntervalSince(latest.date) <= 600 else { throw PredictionSnapshot.Problem.staleGlucose }

            let mealRequest = CarbEntryStored.fetchRequest()
            mealRequest.predicate = NSPredicate(format: "date >= %@ AND date <= %@ AND isFPU == NO",
                                                  start as NSDate, reference as NSDate)
            let meals = try context.fetch(mealRequest).compactMap { row -> PredictionSnapshot.Meal? in
                guard let date = row.date, let id = row.id, row.carbs.isFinite, row.carbs >= 0 else {
                    throw Unavailable.meals
                }
                guard row.carbs > 0 else { return nil }
                return .init(id: id.uuidString, date: date, availableAt: reference,
                             grams: row.carbs, absorptionMinutes: 180)
            }
            let doses = try readDoses(context: context, start: start, reference: reference)
            return PredictionSnapshot(reference: reference, historyStarts: start, historyCompleteThrough: reference,
                                      glucose: glucose, doses: doses, meals: meals, schedule: schedule)
        }
    }

    private static func readDoses(
        context: NSManagedObjectContext, start: Date, reference: Date
    ) throws -> [PredictionSnapshot.Dose] {
        typealias Event = PumpEventStored.EventType
        let request = PumpEventStored.fetchRequest()
        request.predicate = NSPredicate(
            format: "((timestamp >= %@ AND timestamp <= %@) OR tempBasal.endDate > %@ OR isMutable == YES) AND type IN %@",
            argumentArray: [
                start, reference, start,
                [Event.bolus, .smb, .isExternal, .mealBolus, .correctionBolus, .snackBolus,
                 .tempBasal, .pumpSuspend, .pumpResume].map(\.rawValue)
            ]
        )
        request.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: true)]
        request.relationshipKeyPathsForPrefetching = ["bolus", "tempBasal"]
        var doses: [PredictionSnapshot.Dose] = []
        // A suspension intersecting this window needs reconciled delivery intervals. Until
        // those can be established this source fails closed for both complete and open suspensions.
        for event in try context.fetch(request) {
            guard let timestamp = event.timestamp, timestamp <= reference,
                  let id = event.id, let type = event.type.flatMap(Event.init(rawValue:)) else {
                throw Unavailable.incompletePumpEvent
            }
            if type == .pumpSuspend || type == .pumpResume { throw Unavailable.pumpSuspension }
            if event.isMutable {
                throw type == .tempBasal ? Unavailable.pendingBasal : Unavailable.pendingBolus
            }
            switch type {
            case .pumpSuspend, .pumpResume:
                throw Unavailable.pumpSuspension
            case .tempBasal:
                guard let basal = event.tempBasal else { throw Unavailable.incompleteBasal }
                if basal.isScheduledBasal { continue } // Loop predicts deviations from scheduled basal.
                guard let from = basal.startDate, let to = basal.endDate,
                      start <= from, from <= to else { throw Unavailable.incompleteBasal }
                guard to <= reference else { throw Unavailable.pendingBasal }
                if from == to { continue } // Zero-length cancellation marker.
                guard let delivered = basal.deliveredUnits?.doubleValue else { throw Unavailable.missingBasalDelivery }
                doses.append(.init(id: id, kind: .temporaryBasal, start: from, end: to, availableAt: reference,
                                   deliveredUnits: delivered, model: try model(for: event)))
            default:
                guard let delivered = event.bolus?.amount?.doubleValue, timestamp >= start else {
                    throw Unavailable.incompleteBolus
                }
                if delivered == 0 { continue }
                doses.append(.init(id: id, kind: .bolus, start: timestamp, end: timestamp, availableAt: reference,
                                   deliveredUnits: delivered, model: try model(for: event)))
            }
        }
        let lastTransition = PumpEventStored.fetchRequest()
        lastTransition.predicate = NSPredicate(format: "timestamp < %@ AND type IN %@",
                                               argumentArray: [start, [Event.pumpSuspend, .pumpResume].map(\.rawValue)])
        lastTransition.sortDescriptors = [NSSortDescriptor(key: "timestamp", ascending: false)]
        lastTransition.fetchLimit = 1
        guard try context.fetch(lastTransition).first?.type != Event.pumpSuspend.rawValue else {
            throw Unavailable.pumpSuspension
        }
        return doses
    }

    private static func model(for event: PumpEventStored) throws -> PredictionSnapshot.Dose.Model {
        switch event.insulinType.flatMap(InsulinType.init(identifier:)) {
        case .humalog?: return .humalog
        case .novolog?: return .novolog
        case .apidra?: return .apidra
        case .fiasp?: return .fiasp
        case .lyumjev?: return .lyumjev
        default: throw Unavailable.insulinModel
        }
    }

    private static func readSchedule(from start: Date, reference: Date) throws -> [PredictionSnapshot.Schedule] {
        guard let storage = TrioApp.resolver.resolve(FileStorage.self) else { throw Unavailable.profiles }
        var basalEntries: [BasalProfileEntry]?
        var sensitivityEntries: InsulinSensitivities?
        var carbEntries: CarbRatios?
        storage.transaction {
            basalEntries = $0.retrieve(OpenAPS.Settings.basalProfile, as: [BasalProfileEntry].self)
            sensitivityEntries = $0.retrieve(OpenAPS.Settings.insulinSensitivities, as: InsulinSensitivities.self)
            carbEntries = $0.retrieve(OpenAPS.Settings.carbRatios, as: CarbRatios.self)
        }
        guard let basalEntries, let sensitivityEntries, let carbEntries, carbEntries.units == .grams else {
            throw Unavailable.profiles
        }
        let basal = try profile(basalEntries.map { ($0.minutes, NSDecimalNumber(decimal: $0.rate).doubleValue) })
        let conversion = sensitivityEntries.units == .mmolL ? 18.01559 : 1
        let sensitivity = try profile(sensitivityEntries.sensitivities.map {
            ($0.offset, NSDecimalNumber(decimal: $0.sensitivity).doubleValue * conversion)
        })
        let carbs = try profile(carbEntries.schedule.map { ($0.offset, NSDecimalNumber(decimal: $0.ratio).doubleValue) })
        let calendar = Calendar.current
        func value(at date: Date, in profile: Profile) throws -> Double {
            let time = calendar.dateComponents([.hour, .minute], from: date)
            let minute = (time.hour ?? 0) * 60 + (time.minute ?? 0)
            guard let entry = profile.filter({ $0.key <= minute }).max(by: { $0.key < $1.key }) else {
                throw Unavailable.profiles
            }
            return entry.value
        }
        func values(at date: Date) throws -> (Double, Double, Double) {
            try (value(at: date, in: basal), value(at: date, in: sensitivity), value(at: date, in: carbs))
        }
        let end = reference.addingTimeInterval(PredictionSnapshot.horizon)
        var segmentStart = start
        var current = try values(at: start)
        var schedule: [PredictionSnapshot.Schedule] = []
        func append(until date: Date) {
            schedule.append(.init(start: segmentStart, end: date, knownAt: reference,
                                  basal: current.0, sensitivity: current.1, carbRatio: current.2))
        }
        // Align to wall-clock minute boundaries, including repeated/skipped hours on DST transitions.
        var boundary = calendar.dateInterval(of: .minute, for: start)?.end ?? start.addingTimeInterval(60)
        while boundary < end {
            let next = try values(at: boundary)
            if next != current {
                append(until: boundary)
                segmentStart = boundary
                current = next
            }
            boundary = boundary.addingTimeInterval(60)
        }
        append(until: end)
        return schedule
    }

    private static func profile(_ entries: [(Int, Double)]) throws -> Profile {
        var result: Profile = [:]
        for (minute, value) in entries {
            guard (0..<1440).contains(minute), value.isFinite, result[minute] == nil else {
                throw Unavailable.profiles
            }
            result[minute] = value
        }
        guard result[0] != nil else { throw Unavailable.profiles }
        return result
    }
}
#endif
