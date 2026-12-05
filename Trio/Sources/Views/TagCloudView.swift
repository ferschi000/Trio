import Combine
import Foundation
import SwiftUI
import Swinject

struct TagCloudView: View {
    var tags: [String]
    var shouldParseToMmolL: Bool

    var showsParameterHelp = false
    @State private var selectedHelp: String?
    @State private var selectedHelpTitle = ""

    @Environment(\.colorScheme) var colorScheme

    @State private var totalHeight = CGFloat.zero // << variant for ScrollView/List
//    = CGFloat.infinity // << variant for VStack

    var body: some View {
        VStack {
            GeometryReader { geometry in
                self.generateContent(in: geometry)
            }
        }
        .frame(height: totalHeight) // << variant for ScrollView/List
        .alert(selectedHelpTitle, isPresented: Binding(
            get: { selectedHelp != nil },
            set: { if !$0 { selectedHelp = nil } }
        )) {
            Button("OK", role: .cancel) { selectedHelp = nil }
        } message: {
            Text(selectedHelp ?? "")
        }
//        .frame(maxHeight: totalHeight) // << variant for VStack
    }

    private func generateContent(in geometry: GeometryProxy) -> some View {
        var width = CGFloat.zero
        var height = CGFloat.zero

        return ZStack(alignment: .topLeading) {
            ForEach(self.tags, id: \.self) { tag in
                self.drawTag(for: tag, isMmolL: shouldParseToMmolL)
                    .padding([.horizontal, .vertical], 3)
                    .alignmentGuide(.leading, computeValue: { dimensions in
                        if abs(width - dimensions.width) > geometry.size.width {
                            width = 0
                            height -= dimensions.height
                        }
                        let result = width
                        if tag == self.tags.last! {
                            width = 0 // last item
                        } else {
                            width -= dimensions.width
                        }
                        return result
                    })
                    .alignmentGuide(.top, computeValue: { _ in
                        let result = height
                        if tag == self.tags.last! {
                            height = 0 // last item
                        }
                        return result
                    })
            }
        }.background(viewHeightReader($totalHeight))
    }

    private func drawTag(for textTag: String, isMmolL: Bool) -> some View {
        var colorOfTag: Color {
            switch textTag {
            case textTag where textTag.contains("SMB Delivery Ratio:"):
                return .uam
            case textTag where textTag.contains("Bolus"),
                 textTag where textTag.contains("Swift Oref"): // FIXME: remove this before feat/dev-oref-swift is merged to dev
                return .green
            case textTag where textTag.contains("TDD:"),
                 textTag where textTag.contains("tdd_factor"),
                 textTag where textTag.contains("Sigmoid function"),
                 textTag where textTag.contains("Logarithmic formula"),
                 textTag where textTag.contains("AF:"),
                 textTag where textTag.contains("Autosens/Dynamic Limit:"),
                 textTag where textTag.contains("Dynamic ISF/CR"),
                 textTag where textTag.contains("Basal ratio"),
                 textTag where textTag.contains("SMB Ratio"):
                return .zt
            case textTag where textTag.contains("Middleware:"):
                return .red
            case textTag where textTag.contains("SMB Ratio"):
                return .orange
            case textTag where textTag.contains("Smoothing: On"):
                return .gray
            default:
                return .insulin
            }
        }

        let formattedTextTag = formatGlucoseTags(textTag, isMmolL: isMmolL)

        return HStack(spacing: 4) {
            Text(formattedTextTag)
            if showsParameterHelp {
                Button {
                    selectedHelpTitle = parameterTitle(textTag)
                    selectedHelp = parameterHelp(textTag)
                } label: {
                    Image(systemName: "info.circle")
                        .accessibilityLabel("Information: \(formattedTextTag)")
                }
                .buttonStyle(.plain)
            }
        }
            .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .font(.subheadline)
                .fontWeight(.semibold)
                .background(colorOfTag.opacity(colorScheme == .dark ? 0.15 : 0.25))
                .foregroundColor(colorOfTag)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(colorOfTag.opacity(0.4), lineWidth: 2)
                )
    }

    private func parameterTitle(_ tag: String) -> String {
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

    private func parameterHelp(_ tag: String) -> String {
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

    /**
     Converts glucose-related values in the given `tag` string to mmol/L, including ranges (e.g., `ISF: 54→54`), comparisons (e.g., `maxDelta 37 > 20% of BG 95`), and both positive and negative values (e.g., `Dev: -36`).

     - Parameters:
       - tag: The string containing glucose-related values to be converted.
       - isMmolL: A Boolean flag indicating whether to convert values to mmol/L.

     - Returns:
       A string with glucose values converted to mmol/L.

     - Glucose tags handled: `ISF:`, `Target:`, `minPredBG`, `minGuardBG`, `IOBpredBG`, `COBpredBG`, `UAMpredBG`, `Dev:`, `maxDelta`, `BGI`.
     */

    // TODO: Consolidate all mmol parsing methods (in TagCloudView, NightscoutManager and HomeRootView) to one central func
    private func formatGlucoseTags(_ tag: String, isMmolL: Bool) -> String {
        let patterns = [
            "(?:ISF|Target):\\s*-?\\d+\\.?\\d*(?:→-?\\d+\\.?\\d*)+",
            "Dev:\\s*-?\\d+\\.?\\d*",
            "BGI:\\s*-?\\d+\\.?\\d*",
            "Target:\\s*-?\\d+\\.?\\d*",
            "(?:minPredBG|minGuardBG|IOBpredBG|COBpredBG|UAMpredBG)\\s*-?\\d+\\.?\\d*"
        ]
        let pattern = patterns.joined(separator: "|")
        let regex = try! NSRegularExpression(pattern: pattern)

        // Convert only if isMmolL == true; otherwise return original mg/dL string
        func convertToMmolL(_ value: String) -> String {
            if let glucoseValue = Double(value.replacingOccurrences(of: "[^\\d.-]", with: "", options: .regularExpression)) {
                let mmolValue = Decimal(glucoseValue).asMmolL // your mg/dL → mmol/L routine
                return isMmolL ? mmolValue.description : value
            }
            return value
        }

        let matches = regex.matches(in: tag, range: NSRange(tag.startIndex..., in: tag))
        var updatedTag = tag

        // Process each match in reverse order
        for match in matches.reversed() {
            guard let range = Range(match.range, in: tag) else { continue }
            let glucoseValueString = String(tag[range])

            if glucoseValueString.contains("→") {
                // -- Handle ISF: X→Y… or Target: X→Y→Z…
                let parts = glucoseValueString.components(separatedBy: ":")
                guard parts.count == 2 else { continue }
                let targetOrISF = parts[0].trimmingCharacters(in: .whitespaces)
                let values = parts[1]
                    .components(separatedBy: "→")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                let convertedValues = values.map { convertToMmolL($0) }
                let joined = convertedValues.joined(separator: "→")
                let rebuilt = "\(targetOrISF): \(joined)"
                updatedTag.replaceSubrange(range, with: rebuilt)

            } else if glucoseValueString.starts(with: "Dev:") {
                // -- Handle Dev
                let value = glucoseValueString.components(separatedBy: ":")[1].trimmingCharacters(in: .whitespaces)
                let formattedValue = convertToMmolL(value)
                let formattedString = "Dev: \(formattedValue)"
                updatedTag.replaceSubrange(range, with: formattedString)

            } else if glucoseValueString.starts(with: "BGI:") {
                // -- Handle BGI
                let value = glucoseValueString.components(separatedBy: ":")[1].trimmingCharacters(in: .whitespaces)
                let formattedValue = convertToMmolL(value)
                let formattedString = "BGI: \(formattedValue)"
                updatedTag.replaceSubrange(range, with: formattedString)

            } else if glucoseValueString.starts(with: "Target:") {
                // -- Handle Target
                let value = glucoseValueString.components(separatedBy: ":")[1].trimmingCharacters(in: .whitespaces)
                let formattedValue = convertToMmolL(value)
                let formattedString = "Target: \(formattedValue)"
                updatedTag.replaceSubrange(range, with: formattedString)

            } else {
                // -- Handle everything else (e.g., "minPredBG 39" etc.)
                let parts = glucoseValueString.components(separatedBy: .whitespaces)
                if parts.count >= 2 {
                    let metric = parts[0]
                    let value = parts[1]
                    let formattedValue = convertToMmolL(value)
                    let formattedString = "\(metric): \(formattedValue)"
                    updatedTag.replaceSubrange(range, with: formattedString)
                }
            }
        }

        return updatedTag
    }

    private func viewHeightReader(_ binding: Binding<CGFloat>) -> some View {
        GeometryReader { geometry -> Color in
            let rect = geometry.frame(in: .local)
            DispatchQueue.main.async {
                binding.wrappedValue = rect.size.height
            }
            return .clear
        }
    }
}

struct TestTagCloudView: View {
    var body: some View {
        VStack {
            Text("Header").font(.largeTitle)
            TagCloudView(
                tags: ["Ninetendo", "XBox", "PlayStation", "PlayStation 2", "PlayStation 3", "PlayStation 4"],
                shouldParseToMmolL: false
            )
            Text("Some other text")
            Divider()
            Text("Some other cloud")
            TagCloudView(
                tags: ["Apple", "Google", "Amazon", "Microsoft", "Oracle", "Facebook"],
                shouldParseToMmolL: false
            )
        }
    }
}
