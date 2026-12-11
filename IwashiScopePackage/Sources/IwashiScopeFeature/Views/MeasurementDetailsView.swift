import Charts
import SwiftUI

struct MeasurementDetailsView: View {
    let measurement: SpotMeasurement?
    let calibrationCompleted: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let measurement {
                    measurementHeader(measurement)

                    if let averagedMeasurement = measurement.averagedMeasurement,
                       hasAveragingQualityMetadata(averagedMeasurement) {
                        averagingQualityGroup(averagedMeasurement)
                    }

                    colorimetricGroup(measurement)

                    if measurement.mode == .reflectance {
                        ReflectanceChromaticityView(measurement: measurement)
                    }

                    if hasLightingMetrics(measurement) {
                        lightingGroup(measurement)
                    }

                    if measurement.mode != .reflectance {
                        PrintingViewingConditionEvaluationView(measurement: measurement)
                        ISO3664NumericEvaluationView(measurement: measurement)
                    }

                    if measurement.cri != nil || measurement.tlci != nil {
                        renderingGroup(measurement)
                    }
                } else {
                    ContentUnavailableView(
                        calibrationCompleted ? "測定値を待っています" : "キャリブレーション待ち",
                        systemImage: "list.bullet.rectangle",
                        description: Text(
                            calibrationCompleted
                                ? "測定後、解析した値をここへ表示します。"
                                : "測定器のキャリブレーションを完了してください。"
                        )
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 34)
                }
            }
            .padding(16)
        }
        .background(Color.secondary.opacity(0.035))
    }

    private func measurementHeader(_ measurement: SpotMeasurement) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("測定結果")
                    .font(.title2.weight(.semibold))
                Text(measurement.capturedAt.formatted(date: .omitted, time: .standard))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let averagedMeasurement = measurement.averagedMeasurement {
                Label(
                    "平均 \(averagedMeasurement.sampleCount)回",
                    systemImage: "square.stack.3d.up.fill"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.blue)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(.blue.opacity(0.10), in: .capsule)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                    .accessibilityLabel("測定完了")
            }
        }
    }

    private func averagingQualityGroup(
        _ metadata: AveragedMeasurementMetadata
    ) -> some View {
        GroupBox("平均化測定") {
            VStack(spacing: 8) {
                MetricRow(
                    label: String(localized: "採用回数"),
                    value: "\(metadata.sampleCount)回"
                )
                if let measurementCount = metadata.measurementCount {
                    MetricRow(
                        label: String(localized: "実測回数"),
                        value: "\(measurementCount)回"
                    )
                }
                if let outlierCount = metadata.outlierCount {
                    MetricRow(
                        label: String(localized: "異常値"),
                        value: "\(outlierCount)回"
                    )
                }
                if let convergenceTier = metadata.convergenceTier {
                    MetricRow(
                        label: String(localized: "収束度"),
                        value: convergenceTier.localizedName
                    )
                }
                if let uncertainty = metadata.relative95UncertaintyPercent {
                    MetricRow(
                        label: String(localized: "95%誤差目安"),
                        value: "±\(format(uncertainty, digits: 1))%"
                    )
                }
            }
            .padding(.top, 4)
        }
    }

    private func hasAveragingQualityMetadata(
        _ metadata: AveragedMeasurementMetadata
    ) -> Bool {
        metadata.measurementCount != nil
            || metadata.outlierCount != nil
            || metadata.relative95UncertaintyPercent != nil
            || metadata.convergenceTier != nil
    }

    private func colorimetricGroup(_ measurement: SpotMeasurement) -> some View {
        GroupBox("測色値") {
            VStack(spacing: 10) {
                if measurement.xyz != nil || measurement.lab != nil {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 10) {
                            if let xyz = measurement.xyz {
                                TripleMetricView(
                                    title: "XYZ",
                                    labels: ("X", "Y", "Z"),
                                    values: (
                                        format(xyz.first, digits: 3),
                                        format(xyz.second, digits: 3),
                                        format(xyz.third, digits: 3)
                                    )
                                )
                            }

                            if let lab = measurement.lab {
                                if measurement.xyz != nil {
                                    Divider()
                                }
                                TripleMetricView(
                                    title: "\(measurement.labWhitePoint ?? "D50") Lab",
                                    labels: ("L*", "a*", "b*"),
                                    values: (
                                        format(lab.first, digits: 3),
                                        format(lab.second, digits: 3),
                                        format(lab.third, digits: 3)
                                    )
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(1)

                        if let lab = measurement.lab {
                            LabABChartView(
                                lab: lab,
                                whitePoint: measurement.labWhitePoint
                            )
                            .frame(width: 146, height: 146)
                        }
                    }

                    if measurement.lab != nil,
                       measurement.mode == .reflectance,
                       let munsell = MunsellConverter.convert(
                           reflectanceSpectrum: measurement.spectrum
                       ) {
                        Divider()
                        MunsellMetricRow(value: munsell.formatted)
                    }

                    if let lab = measurement.lab,
                       measurement.mode != .ambient,
                       let colorConversion = LabColorConverter.convert(
                           lab: lab,
                           whitePoint: measurement.labWhitePoint
                       ) {
                        Divider()
                        ColorEncodingMetricsView(conversion: colorConversion)
                    }
                }

                if let monochrome = measurement.monochrome {
                    MetricRow(label: "Y", value: format(monochrome.y, digits: 3))
                    MetricRow(label: "L*", value: format(monochrome.lStar, digits: 3))
                }

            }
            .padding(.top, 4)
        }
    }

    private func lightingGroup(_ measurement: SpotMeasurement) -> some View {
        GroupBox("光源情報") {
            VStack(spacing: 8) {
                if let lux = measurement.lux {
                    MetricRow(label: String(localized: "照度"), value: "\(format(lux, digits: 1)) lx")
                }
                if let cct = measurement.cct {
                    MetricRow(label: "CCT", value: "\(format(cct, digits: 0)) K")
                }
                if let duv = measurement.duv {
                    MetricRow(label: "Duv", value: format(duv, digits: 4))
                }
                if let ev = measurement.suggestedEV100 {
                    MetricRow(label: String(localized: "推奨EV（ISO 100）"), value: format(ev, digits: 1))
                }
                if let planckian = measurement.closestPlanckian {
                    Divider()
                    MetricRow(
                        label: String(localized: "最接近黒体軌跡"),
                        value: "\(format(planckian.kelvin, digits: 0)) K  ·  ΔE00 \(format(planckian.deltaE2000, digits: 1))"
                    )
                }
                if let daylight = measurement.closestDaylight {
                    MetricRow(
                        label: String(localized: "最接近昼光軌跡"),
                        value: "\(format(daylight.kelvin, digits: 0)) K  ·  ΔE00 \(format(daylight.deltaE2000, digits: 1))"
                    )
                }
                if measurement.lightingMetricIssues.contains(.invalidCCT) {
                    metricWarning(String(localized: "CCTを算出できませんでした"))
                }
                if measurement.lightingMetricIssues.contains(.invalidPlanckianTemperature) {
                    metricWarning(String(localized: "黒体軌跡の最近接温度を算出できませんでした"))
                }
                if measurement.lightingMetricIssues.contains(.invalidDaylightTemperature) {
                    metricWarning(String(localized: "昼光軌跡の最近接温度を算出できませんでした"))
                }
            }
            .padding(.top, 4)
        }
    }

    private func renderingGroup(_ measurement: SpotMeasurement) -> some View {
        GroupBox("演色評価数（Color Rendering Index / CRI）") {
            VStack(alignment: .leading, spacing: 12) {
                if let cri = measurement.cri {
                    ScoreView(label: "Ra", value: format(cri.ra, digits: 1), caution: cri.caution)
                }

                if measurement.cri != nil, measurement.tlci != nil {
                    Divider()
                }

                if let tlci = measurement.tlci {
                    MetricRow(label: "TLCI 2012 Qa", value: format(tlci.qa, digits: 1))
                    if tlci.caution {
                        metricWarning(String(localized: "TLCIの結果にCautionがあります"))
                    }
                }

            }
            .padding(.top, 4)
        }
    }

    private func hasLightingMetrics(_ measurement: SpotMeasurement) -> Bool {
        measurement.lux != nil
            || measurement.cct != nil
            || measurement.duv != nil
            || measurement.suggestedEV100 != nil
            || measurement.closestPlanckian != nil
            || measurement.closestDaylight != nil
            || !measurement.lightingMetricIssues.isEmpty
    }

    private func metricWarning(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(.orange)
    }

    private func format(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }
}

private struct LabABChartView: View {
    let lab: Vector3
    let whitePoint: String?

    var body: some View {
        Chart {
            RuleMark(x: .value("a*", 0))
                .foregroundStyle(.secondary.opacity(0.5))
            RuleMark(y: .value("b*", 0))
                .foregroundStyle(.secondary.opacity(0.5))
            PointMark(
                x: .value("a*", plottedA),
                y: .value("b*", plottedB)
            )
            .symbolSize(78)
            .foregroundStyle(.black)
        }
        .chartXScale(domain: scale.domain)
        .chartYScale(domain: scale.domain)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartPlotStyle { plotArea in
            plotArea
                .background {
                    LabABPlotBackground(
                        lightness: lab.first,
                        whitePoint: whitePoint,
                        scale: scale
                    )
                }
                .border(.secondary.opacity(0.2), width: 1)
                .overlay(alignment: .top) {
                    directionLabel("+b")
                }
                .overlay(alignment: .bottom) {
                    directionLabel("-b")
                }
                .overlay(alignment: .leading) {
                    directionLabel("-a")
                }
                .overlay(alignment: .trailing) {
                    directionLabel("+a")
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "a*b*グラフ"))
        .accessibilityValue(
            "a* \(lab.second.formatted(.number.precision(.fractionLength(3))))、b* \(lab.third.formatted(.number.precision(.fractionLength(3))))"
        )
    }

    private var scale: LabABChartScale {
        LabABChartScale.resolve(a: lab.second, b: lab.third)
    }

    private var plottedA: Double {
        min(max(lab.second, scale.domain.lowerBound), scale.domain.upperBound)
    }

    private var plottedB: Double {
        min(max(lab.third, scale.domain.lowerBound), scale.domain.upperBound)
    }

    private func directionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.black)
            .padding(2)
    }
}

private struct LabABPlotBackground: View {
    let lightness: Double
    let whitePoint: String?
    let scale: LabABChartScale

    private static let positiveAColor = Color(red: 0.84, green: 0.47, blue: 0.51)
    // Clockwise from +a (right), through -b (bottom), -a (left), and +b (top).
    private static let directionGradient = AngularGradient(
        colors: [
            positiveAColor,
            Color(red: 0.60, green: 0.45, blue: 0.68),
            Color(red: 0.32, green: 0.53, blue: 0.76),
            Color(red: 0.32, green: 0.66, blue: 0.72),
            Color(red: 0.44, green: 0.66, blue: 0.48),
            Color(red: 0.63, green: 0.67, blue: 0.34),
            Color(red: 0.91, green: 0.78, blue: 0.23),
            Color(red: 0.84, green: 0.53, blue: 0.33),
            positiveAColor
        ],
        center: .center
    )

    var body: some View {
        LabABPlaneBackground(
            lightness: lightness,
            whitePoint: whitePoint,
            limit: scale.limit
        )
        .border(Self.directionGradient, width: 5)
        .overlay(alignment: .topTrailing) {
            limitLabel(scale.positiveLabel)
        }
        .overlay(alignment: .bottomLeading) {
            limitLabel(scale.negativeLabel)
        }
        .accessibilityHidden(true)
    }

    private func limitLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.black.opacity(0.75))
            .padding(3)
    }
}

private struct LabABPlaneBackground: View {
    let lightness: Double
    let whitePoint: String?
    let limit: Double

    var body: some View {
        let image = LabABPlaneImageRenderer.image(
            lightness: lightness,
            whitePoint: whitePoint,
            limit: limit
        )
        Canvas(opaque: false, colorMode: .nonLinear) { context, size in
            context.opacity = 0.5
            if let image {
                context.draw(
                    Image(decorative: image, scale: 1),
                    in: CGRect(origin: .zero, size: size)
                )
            }
        }
        .accessibilityHidden(true)
    }
}

@MainActor
private enum LabABPlaneImageRenderer {
    private static let pixelSize = 96
    private static let cache: NSCache<NSString, CachedLabABPlaneImage> = {
        let cache = NSCache<NSString, CachedLabABPlaneImage>()
        cache.countLimit = 32
        return cache
    }()

    static func image(lightness: Double, whitePoint: String?, limit: Double) -> CGImage? {
        guard lightness.isFinite, limit.isFinite, limit > 0 else { return nil }

        let roundedLightness = (lightness * 2).rounded() / 2
        let whitePointKey = whitePoint?.localizedLowercase ?? "d50"
        let key = NSString(
            string: "\(roundedLightness)|\(whitePointKey)|\(Int(limit))"
        )
        if let cached = cache.object(forKey: key) {
            return cached.image
        }

        let image = makeImage(
            lightness: roundedLightness,
            whitePoint: whitePoint,
            limit: limit
        )
        if let image {
            cache.setObject(CachedLabABPlaneImage(image), forKey: key)
        }
        return image
    }

    private static func makeImage(
        lightness: Double,
        whitePoint: String?,
        limit: Double
    ) -> CGImage? {
        let bytesPerPixel = 4
        let bytesPerRow = pixelSize * bytesPerPixel
        let denominator = Double(pixelSize - 1)
        var pixels = [UInt8](repeating: 0, count: pixelSize * bytesPerRow)

        for row in 0..<pixelSize {
            let b = limit - Double(row) / denominator * 2 * limit
            for column in 0..<pixelSize {
                let a = -limit + Double(column) / denominator * 2 * limit
                guard let color = LabColorConverter.displaySRGB(
                    lab: Vector3(first: lightness, second: a, third: b),
                    whitePoint: whitePoint
                ) else {
                    continue
                }

                let offset = row * bytesPerRow + column * bytesPerPixel
                pixels[offset] = UInt8(color.red8Bit)
                pixels[offset + 1] = UInt8(color.green8Bit)
                pixels[offset + 2] = UInt8(color.blue8Bit)
                pixels[offset + 3] = 255
            }
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData) else {
            return nil
        }
        return CGImage(
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(
                rawValue: CGImageAlphaInfo.noneSkipLast.rawValue
            ),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .relativeColorimetric
        )
    }
}

private final class CachedLabABPlaneImage {
    let image: CGImage

    init(_ image: CGImage) {
        self.image = image
    }
}

private struct ColorEncodingMetricsView: View {
    let conversion: LabColorConversion

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("RGB値")
                .font(.headline)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("HEX（sRGB）")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(conversion.sRGB.hex)
                    .font(.body.monospacedDigit())
                    .textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)

            Grid(horizontalSpacing: 14, verticalSpacing: 5) {
                GridRow {
                    Color.clear
                        .frame(minWidth: 88, maxHeight: 0)
                        .accessibilityHidden(true)
                    columnHeader("R")
                    columnHeader("G")
                    columnHeader("B")
                    warningPlaceholder
                }

                rgbRow(
                    label: "sRGB",
                    value: conversion.sRGB,
                    colorSpaceName: "sRGB"
                )
                rgbRow(
                    label: "Adobe RGB",
                    value: conversion.adobeRGB,
                    colorSpaceName: "Adobe RGB (1998)"
                )
                rgbRow(
                    label: "Display P3",
                    value: conversion.displayP3,
                    colorSpaceName: "Display P3"
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func columnHeader(_ label: String) -> some View {
        Text(label)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func rgbRow(
        label: String,
        value: RGBColorValue,
        colorSpaceName: String
    ) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(minWidth: 88, alignment: .leading)
            component(value.red8Bit)
            component(value.green8Bit)
            component(value.blue8Bit)
            if value.isOutOfGamut {
                GamutWarningIcon(colorSpaceName: colorSpaceName)
                    .font(.caption)
            } else {
                warningPlaceholder
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func component(_ value: Int) -> some View {
        Text(value.formatted())
            .font(.body.monospacedDigit())
            .frame(maxWidth: .infinity, alignment: .trailing)
            .textSelection(.enabled)
    }

    private var warningPlaceholder: some View {
        Color.clear
            .frame(width: 14, height: 14)
            .accessibilityHidden(true)
    }
}

private struct MetricRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.body.monospacedDigit())
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MunsellMetricRow: View {
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(String(localized: "マンセル値"))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(value)
                    .font(.body.monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }

            Text(
                String(
                    localized: "（CIE標準イルミナントC・CIE 1931 2°標準観測者）"
                )
            )
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TripleMetricView: View {
    let title: String
    let labels: (String, String, String)
    let values: (String, String, String)

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.headline)
            Grid(horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    metric(labels.0, values.0)
                    metric(labels.1, values.1)
                    metric(labels.2, values.2)
                }
            }
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.body.monospacedDigit())
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct ScoreView: View {
    let label: String
    let value: String
    let caution: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.bold().monospacedDigit())
            if caution {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("注意")
            }
        }
        .accessibilityElement(children: .combine)
    }
}
