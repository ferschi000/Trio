import SwiftUI
import Charts

/// Development preview. Does not resolve therapy services.
struct MirrorChartView: View {
    let data: MirrorChartData

    private var timeDomain: ClosedRange<Date> {
        let end = data.glucose.last?.date ?? Date()
        let start = end.addingTimeInterval(-86_400)
        let forecastEnd = data.forecasts.compactMap { $0.points.last?.date }.max() ?? end
        return start...max(end, forecastEnd)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Glukoseverlauf · mg/dL").font(.headline)
            Chart {
                ForEach(data.glucose) { point in
                    PointMark(x: .value("Zeit", point.date),
                              y: .value("Glukose", point.value))
                        .foregroundStyle(Color.primary)
                }
                ForEach(data.forecasts) { curve in
                    ForEach(curve.points) { point in
                        LineMark(x: .value("Zeit", point.date),
                                 y: .value("Glukose", point.value),
                                 series: .value("Prognose", curve.id))
                            .foregroundStyle(by: .value("Prognose", curve.id))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            .interpolationMethod(.linear)
                    }
                }
            }
            .chartXScale(domain: timeDomain)
            .frame(height: 220)
            Text("Punkte: Messwerte. Gestrichelte Linien: übermittelte Prognosen, keine Messwerte.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Gemeldete temporäre Basalraten · IE/h").font(.headline)
            Chart {
                ForEach(data.events.filter { $0.kind == .basal }) { event in
                    if let duration = event.durationMinutes, duration > 0 {
                        RuleMark(xStart: .value("Beginn", event.date),
                                 xEnd: .value("Ende", event.date.addingTimeInterval(duration * 60)),
                                 y: .value("Rate", event.value))
                            .foregroundStyle(Color.insulin)
                    }
                }
            }
            .chartXScale(domain: timeDomain)
            .frame(height: 100)
            Text("Gemeldete Bolusereignisse · IE").font(.headline)
            Chart {
                ForEach(data.events.filter { $0.kind == .smb || $0.kind == .bolus }) { event in
                    PointMark(x: .value("Zeit", event.date),
                              y: .value("Insulin", event.value))
                        .foregroundStyle(by: .value("Typ", event.kind.rawValue))
                }
            }
            .chartXScale(domain: timeDomain)
            .frame(height: 100)
            Text("Kohlenhydrate · g").font(.headline)
            Chart {
                ForEach(data.events.filter { $0.kind == .carbs }) { event in
                    PointMark(x: .value("Zeit", event.date),
                              y: .value("Kohlenhydrate", event.value))
                }
            }
            .chartXScale(domain: timeDomain)
            .frame(height: 100)
            Text("Nightscout-Historie. Fehlende Ereignisse bedeuten nicht, dass keine Abgabe stattgefunden hat.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
