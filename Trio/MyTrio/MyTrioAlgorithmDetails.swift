import Foundation
import SwiftUI

enum MyTrioParameterHelp {
    static func title(_ tag: String) -> String {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if let colon = trimmed.firstIndex(of: ":") {
            return String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
        }
        // Some oref metrics use a space instead of a colon before their value.
        if let range = trimmed.range(of: #"\s+[+-]?\d"#, options: .regularExpression) {
            return String(trimmed[..<range.lowerBound])
        }
        return trimmed
    }

    static func text(_ tag: String) -> String {
        let entries: [(String, String)] = [
            ("Autosens ratio", "Autosens vergleicht beobachtete Glukoseänderungen mit der erwarteten Insulinwirkung. 1 bedeutet keine Anpassung; höhere Werte deuten auf modellierte Resistenz, niedrigere auf höhere Empfindlichkeit hin. Je nach Konfiguration beeinflusst der Faktor ISF und Basalberechnung."),
            ("ISF", "Insulin Sensitivity Factor: erwartete Glukosesenkung pro Insulineinheit. Der Pfeil zeigt Ausgangswert und angepassten Wert. Ein kleinerer ISF bedeutet rechnerisch mehr Insulin für dieselbe Korrektur."),
            ("COBpredBG", "Endwert der Prognose unter Berücksichtigung aktiven Insulins und modellierter Kohlenhydratresorption. Die Prognose hängt von der geschätzten Aufnahme ab und ist keine sichere Vorhersage."),
            ("IOBpredBG", "Endwert der Prognose mit aktiver Insulinwirkung ohne fortgesetzte Kohlenhydratresorption wie im COB-Modell. Niedrige Werte zeigen ein mögliches Abfallrisiko."),
            ("UAMpredBG", "Prognose für nicht angekündigte Mahlzeiten oder andere nicht erklärte Glukoseanstiege. Sie nutzt beobachtete Abweichungen von der erwarteten Insulinwirkung."),
            ("COB", "Carbs on Board: geschätzte noch nicht resorbierte Kohlenhydrate in Gramm. Der Algorithmus modelliert die Aufnahme anhand eingegebener Kohlenhydrate und beobachteter Glukoseänderungen."),
            ("Dev", "Deviation: aus der Differenz zwischen beobachteter und erwarteter Glukoseänderung abgeleitete Prognosekorrektur. Positive Werte können auf glukosesteigernde Einflüsse hinweisen, negative auf stärkere Senkung als erwartet."),
            ("BGI", "Blood Glucose Impact: erwartete Glukoseänderung innerhalb von fünf Minuten durch die modellierte aktuelle Insulinaktivität. Negative Werte bedeuten eine erwartete Senkung."),
            ("CR", "Carbohydrate Ratio: Gramm Kohlenhydrate pro Insulineinheit. Ein kleinerer Faktor entspricht rechnerisch mehr Insulin für dieselbe Kohlenhydratmenge."),
            ("Target", "Glukoseziel des aktuellen Algorithmusdurchlaufs. Es dient als Referenz für die Berechnung des Insulinbedarfs und kann durch temporäre Ziele oder Anpassungen beeinflusst werden."),
            ("minPredBG", "Aus relevanten Prognosemodellen abgeleiteter Mindestwert für die Dosierungsentscheidung. Ein niedriger Wert kann zusätzliche Insulinabgabe trotz hohem Endwert begrenzen."),
            ("minGuardBG", "Sicherheitsrelevanter prognostizierter Mindestwert. Er dient zur Beurteilung eines drohenden Glukoseabfalls und kann zusätzliche Insulinabgabe begrenzen."),
            ("TDD", "Total Daily Dose: ermittelte tägliche Gesamtinsulinmenge aus Basal- und Bolusinsulin. Je nach Konfiguration kann sie die dynamische Insulinempfindlichkeit beeinflussen."),
            ("Eventual BG", "Prognostizierter Glukose-Endwert des Algorithmus. Er wird mit dem Ziel verglichen; Mindestprognosen und Sicherheitsgrenzen beeinflussen die endgültige Entscheidung zusätzlich."),
            ("InsulinReq", "Berechneter zusätzlicher Insulinbedarf vor weiteren Begrenzungen. Er entspricht nicht zwingend der unmittelbar abgegebenen Menge; SMB-Grenzen und temporäre Basalraten können die Entscheidung verändern."),
            ("IOB", "Insulin on Board: modellierte noch wirksame Insulinmenge aus vergangenen Abgaben einschließlich Abweichungen von der regulären Basalrate. Keine gemessene Insulinkonzentration."),
            ("Expected Delta", "Erwartete kurzfristige Glukoseänderung, die der Algorithmus zum Vergleich mit dem beobachteten Trend verwendet."),
            ("Min Delta", "Kleinere der vom Algorithmus betrachteten kurzfristigen Glukoseänderungen. Dient der vorsichtigen Bewertung des aktuellen Trends."),
            ("Threshold", "Sicherheitsrelevanter Glukoseschwellenwert des Algorithmus. Bei entsprechend niedrigen Prognosen kann zusätzliche Insulinabgabe begrenzt werden."),
            ("Smoothing", "Glättung der Glukosedaten zur Reduktion kurzfristiger Messschwankungen. Kann die Trendberechnung beeinflussen.")
        ]
        return entries.first { tag.lowercased().hasPrefix($0.0.lowercased() + ":") || tag.lowercased().hasPrefix($0.0.lowercased() + " ") }?.1
            ?? "Zusätzliche Originalausgabe des Oref-Algorithmus. Die Bedeutung hängt von der aktiven Konfiguration ab."
    }
}

struct MyTrioHelpChip: View {
    let tag: String
    let displayText: String
    @State private var showsHelp = false

    var body: some View {
        HStack(spacing: 4) {
            Text(displayText)
            Button {
                showsHelp = true
            } label: {
                Image(systemName: "info.circle")
                    .accessibilityLabel("Information: \(displayText)")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .alert(MyTrioParameterHelp.title(tag), isPresented: $showsHelp) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(MyTrioParameterHelp.text(tag))
        }
    }
}

enum MyTrioAlgorithmDetails {
    static func expandedReason(_ reason: String) -> String {
        let parts = reason.components(separatedBy: "; ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: "; ") : reason
    }

    static func addMetrics(from determination: OrefDetermination, to tags: inout [String], isMmolL: Bool) {
        func append(_ name: String, _ value: NSDecimalNumber?, glucose: Bool = false) {
            guard let value, value != .notANumber,
                  !tags.contains(where: { $0.hasPrefix(name + ":") || $0.hasPrefix(name + " ") })
            else { return }
            let display = glucose && isMmolL ? value.decimalValue.asMmolL.description : value.stringValue
            tags.append("\(name): \(display)")
        }

        append("Eventual BG", determination.eventualBG, glucose: true)
        append("InsulinReq", determination.insulinReq)
        append("IOB", determination.iob)
        append("Expected Delta", determination.expectedDelta, glucose: true)
        append("Min Delta", determination.minDelta, glucose: true)
        append("Threshold", determination.threshold, glucose: true)
    }
}
