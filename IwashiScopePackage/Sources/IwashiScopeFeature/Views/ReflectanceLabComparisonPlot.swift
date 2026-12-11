import Charts
import SwiftUI

struct ReflectanceLabComparisonPlot: View {
    let points: [ReflectanceHistoryComparison.LabPoint]

    var body: some View {
        GeometryReader { geometry in
            let side = max(1, geometry.size.width * 3 / 5 - 40)
            HStack(alignment: .top, spacing: 24) {
                plane(side: side)
                    .padding(.leading, 38)
                    .padding(.trailing, 10)
                lightnessAxis(side: side)
            }
            .fixedSize()
            .padding(.top, 17)
            .padding(.bottom, 30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .backgroundPreferenceValue(LabPlotFrames.self) { frames in
                GeometryReader { reader in
                    if let plane = frames[.plane], let lightness = frames[.lightness] {
                        connectionLines(plane: reader[plane], lightness: reader[lightness])
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .overlayPreferenceValue(LabPlotFrames.self) { frames in
                GeometryReader { reader in
                    if let plane = frames[.plane], let lightness = frames[.lightness] {
                        annotations(plane: reader[plane], lightness: reader[lightness], size: reader.size)
                    }
                }
            }
        }
    }

    private func plane(side: CGFloat) -> some View {
        Chart {
            RuleMark(x: .value("a*", 0)).foregroundStyle(.secondary)
            RuleMark(y: .value("b*", 0)).foregroundStyle(.secondary)
            ForEach(points) { point in
                if LabComparisonAxes.containsAB(point.lab) {
                    mark(point, x: .value("a*", point.lab.second), y: .value("b*", point.lab.third))
                }
            }
        }
        .chartXScale(domain: LabComparisonAxes.ab, range: .plotDimension(padding: 0))
        .chartYScale(domain: LabComparisonAxes.ab, range: .plotDimension(padding: 0))
        .chartYAxis { AxisMarks(position: .leading, values: LabComparisonAxes.abTicks) { AxisGridLine() } }
        .chartXAxis { AxisMarks(values: LabComparisonAxes.abTicks) { AxisGridLine() } }
        .chartPlotStyle { plot in
            plot.frame(width: side, height: side)
                .background {
                    ZStack {
                        LinearGradient(colors: [.green.opacity(0.16), .clear, .red.opacity(0.16)],
                                       startPoint: .leading, endPoint: .trailing)
                        LinearGradient(colors: [.blue.opacity(0.16), .clear, .yellow.opacity(0.16)],
                                       startPoint: .bottom, endPoint: .top)
                    }
                    .accessibilityHidden(true)
                }
                .border(.secondary.opacity(0.3))
        }
        .chartOverlay { proxy in
            Color.clear.preference(key: LabPlotFrames.self, value: proxy.plotFrame.map { [.plane: $0] } ?? [:])
        }
        .accessibilityLabel("a*b*グラフ")
    }

    private func lightnessAxis(side: CGFloat) -> some View {
        Chart {
            RuleMark(x: .value("L*", 0)).foregroundStyle(.secondary)
            ForEach(points) { point in
                if LabComparisonAxes.lightness.contains(point.lab.first) {
                    mark(point, x: .value("L*", 0), y: .value("L*", point.lab.first))
                }
            }
        }
        .chartXScale(domain: -1.0...1.0, range: .plotDimension(padding: 0))
        .chartYScale(domain: LabComparisonAxes.lightness, range: .plotDimension(padding: 0))
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: LabComparisonAxes.lightnessTicks) {
                AxisGridLine()
                AxisTick()
                AxisValueLabel(centered: false, anchor: .trailing, collisionResolution: .disabled)
            }
        }
        .chartPlotStyle { plot in
            plot.frame(width: 44, height: side)
                .background(LinearGradient(colors: [.black.opacity(0.16), .white.opacity(0.16)],
                                           startPoint: .bottom, endPoint: .top))
        }
        .chartOverlay { proxy in
            Color.clear.preference(key: LabPlotFrames.self, value: proxy.plotFrame.map { [.lightness: $0] } ?? [:])
        }
        .accessibilityLabel("L*")
    }

    private func connectionLines(plane: CGRect, lightness: CGRect) -> some View {
        Path { path in
            for point in points {
                guard let start = LabComparisonAxes.planePosition(point.lab, in: plane),
                      let end = LabComparisonAxes.lightnessPosition(point.lab, in: lightness) else { continue }
                path.move(to: start)
                path.addLine(to: end)
            }
        }
        .stroke(Color(nsColor: .selectedTextBackgroundColor), lineWidth: 1)
    }

    private func annotations(plane: CGRect, lightness: CGRect, size: CGSize) -> some View {
        let targets = points.flatMap { point in
            var targets: [ComparisonHoverTarget] = []
            if let center = LabComparisonAxes.planePosition(point.lab, in: plane) {
                targets.append(.init(center: center, info: point.hover))
            }
            if let center = LabComparisonAxes.lightnessPosition(point.lab, in: lightness) {
                targets.append(.init(center: center, info: point.hover))
            }
            return targets
        }
        return ZStack {
            Canvas { context, _ in
                func tick(_ value: Double, x: CGFloat, y: CGFloat, anchor: UnitPoint) {
                    let label = Text(verbatim: value.formatted()).font(.caption2).foregroundStyle(.secondary)
                    context.draw(label, at: CGPoint(x: x, y: y), anchor: anchor)
                }
                func title(_ text: String, x: CGFloat, y: CGFloat, anchor: UnitPoint) {
                    let label = Text(verbatim: text).font(.caption.weight(.semibold))
                    context.draw(label, at: CGPoint(x: x, y: y), anchor: anchor)
                }
                for value in LabComparisonAxes.abTicks.dropFirst() {
                    let fraction = LabComparisonAxes.abFraction(value)
                    tick(value, x: plane.minX + fraction * plane.width, y: plane.maxY + 4, anchor: .top)
                    tick(value, x: plane.minX - 4, y: plane.maxY - fraction * plane.height, anchor: .trailing)
                }
                tick(LabComparisonAxes.ab.lowerBound, x: plane.minX, y: plane.maxY + 4, anchor: .topTrailing)
                title("−a*", x: plane.minX - 16, y: plane.midY, anchor: .trailing)
                title("+a*", x: plane.maxX + 5, y: plane.midY, anchor: .leading)
                title("+b*", x: plane.midX, y: plane.minY - 4, anchor: .bottom)
                title("−b*", x: plane.midX, y: plane.maxY + 17, anchor: .top)
                title("L*", x: lightness.midX, y: lightness.minY - 4, anchor: .bottom)
            }
            .allowsHitTesting(false)
            ComparisonHoverOverlay(size: size) { ComparisonHoverTarget.nearest(to: $0, in: targets, radius: 7) }
        }
    }

    private func mark(_ point: ReflectanceHistoryComparison.LabPoint,
                      x: PlottableValue<Double>, y: PlottableValue<Double>) -> some ChartContent {
        let color = LabColorConverter.managedColor(lab: point.lab, whitePoint: "D50")
        return PointMark(x: x, y: y)
            .symbol {
                Circle()
                    .fill(color.map { Color(cgColor: $0) } ?? .secondary)
                    .strokeBorder(.primary.opacity(0.7), lineWidth: 1)
                    .frame(width: 11, height: 11)
            }
            .accessibilityLabel(Text(verbatim: point.hover.name ?? "D50 Lab"))
            .accessibilityValue(Text(verbatim: SpectrumPeakAnnotation.labText(point.lab)))
    }
}

private enum LabPlotFrames: PreferenceKey {
    enum Plot { case plane, lightness }
    static var defaultValue: [Plot: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [Plot: Anchor<CGRect>], nextValue: () -> [Plot: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, next in next }
    }
}

enum LabComparisonAxes {
    static let ab = -100.0...100.0
    static let lightness = 0.0...100.0
    static let abTicks = Array(stride(from: ab.lowerBound, through: ab.upperBound, by: 50))
    static let lightnessTicks = Array(stride(from: lightness.lowerBound, through: lightness.upperBound, by: 10))

    static func containsAB(_ lab: Vector3) -> Bool {
        ab.contains(lab.second) && ab.contains(lab.third)
    }

    static func abFraction(_ value: Double) -> Double {
        (value - ab.lowerBound) / (ab.upperBound - ab.lowerBound)
    }

    static func planePosition(_ lab: Vector3, in plot: CGRect) -> CGPoint? {
        guard containsAB(lab) else { return nil }
        return CGPoint(x: plot.minX + plot.width * abFraction(lab.second),
                       y: plot.maxY - plot.height * abFraction(lab.third))
    }

    static func lightnessPosition(_ lab: Vector3, in plot: CGRect) -> CGPoint? {
        guard lightness.contains(lab.first) else { return nil }
        return CGPoint(x: plot.midX, y: plot.maxY - plot.height * lab.first / lightness.upperBound)
    }
}
