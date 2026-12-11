import SwiftUI

enum ReflectanceComparisonDiagram {
    case chromaticity
    case lab
}

struct ReflectanceHistoryComparisonView: View {
    let entries: [MeasurementHistoryEntry]
    @Binding var diagram: ReflectanceComparisonDiagram
    @State private var comparison: ReflectanceHistoryComparison?

    var body: some View {
        GroupBox {
            VStack(spacing: 8) {
                Picker("比較グラフ", selection: $diagram) {
                    Text("xy色度図").tag(ReflectanceComparisonDiagram.chromaticity)
                    Text(verbatim: String(localized: "a*b*平面＋L*の縦軸")).tag(ReflectanceComparisonDiagram.lab)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Text(verbatim: diagram == .chromaticity ? "D50 · CIE 2015 2°" : "D50 · CIELAB")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                GeometryReader { geometry in
                    switch diagram {
                    case .chromaticity:
                        PhysiologicalChromaticityDiagram(
                            point: nil, markerColor: nil, comparisonMarkers: markers
                        )
                        .frame(width: geometry.size.width * 3 / 5)
                        .frame(maxWidth: .infinity)
                    case .lab:
                        ReflectanceLabComparisonPlot(points: comparison?.labPoints ?? [])
                    }
                }
                .aspectRatio(ChromaticityDiagramGeometry.aspectRatio * 5 / 3, contentMode: .fit)

                HStack(spacing: 24) {
                    difference("最大 ΔE76", value: comparison?.maximumDeltaE76)
                    difference("最大 ΔE00", value: comparison?.maximumDeltaE00)
                }
                .lineLimit(1)
                .padding(.vertical, 4)
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("reflectance-history-comparison")
        .task(id: entries) {
            comparison = nil
            let result = try? await ReflectanceHistoryComparison.calculate(entries: entries)
            if !Task.isCancelled { comparison = result }
        }
    }

    private var markers: [PhysiologicalChromaticityDiagram.Marker] {
        comparison?.markers.map { marker in
            let color = marker.hover.lab.flatMap { LabColorConverter.managedColor(lab: $0, whitePoint: marker.whitePoint) }
            return .init(point: marker.point, color: color.map { Color(cgColor: $0) }, hover: marker.hover)
        } ?? []
    }

    private func difference(_ title: LocalizedStringKey, value: Double?) -> some View {
        HStack(spacing: 6) {
            Text(title)
            Text(verbatim: value?.formatted(.number.precision(.fractionLength(2))) ?? "—")
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}
