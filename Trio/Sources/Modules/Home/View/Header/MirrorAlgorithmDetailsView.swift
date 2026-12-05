import SwiftUI

/// Read-only presentation, independent of Home.StateModel and Core Data.
struct MirrorAlgorithmDetailsView: View {
    let decision: MirrorCompatibility.Snapshot.Decision

    private var tags: [String] {
        let header = decision.reason.components(separatedBy: ";").first ?? ""
        var result = header.components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        func append(_ name: String, _ value: Double) {
            guard !result.contains(where: {
                $0.hasPrefix(name + ":") || $0.hasPrefix(name + " ")
            }) else { return }
            result.append("\(name): \(value)")
        }
        append("Eventual BG", decision.eventualBG)
        append("InsulinReq", decision.insulinReq)
        append("IOB", decision.IOB)
        append("COB", decision.COB)
        append("ISF", decision.ISF)
        append("CR", decision.CR)
        append("Target", decision.current_target)
        var seen = Set<String>()
        return result.filter { seen.insert($0).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Nightscout Mirror", systemImage: "eye")
                .font(.headline)
            Text("Algorithmus-Ausgabe · nur lesend · mg/dL")
                .font(.caption)
                .foregroundStyle(.secondary)
            TagCloudView(tags: tags, shouldParseToMmolL: false, showsParameterHelp: true)
            Text("Originalbegründung")
                .font(.headline)
            Text(decision.reason)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
