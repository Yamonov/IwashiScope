import Foundation

struct MeasurementHoverInfo: Equatable, Sendable {
    let name: String?
    let lab: Vector3?

    init(_ entry: MeasurementHistoryEntry) {
        name = entry.name
        lab = entry.measurement.lab
    }

    var text: String {
        let values: String
        if let lab, lab.first.isFinite, lab.second.isFinite, lab.third.isFinite {
            values = SpectrumPeakAnnotation.labText(lab)
        } else {
            values = "Lab:—"
        }
        return [name, values].compactMap { $0 }.joined(separator: "\n")
    }
}

struct ReflectanceHistorySpectrum {
    struct Curve: Identifiable {
        let id: MeasurementHistoryEntry.ID
        let hover: MeasurementHoverInfo
        let samples: [SpectralSample]
    }

    let curves: [Curve]
    let displayRange: ClosedRange<Double>
    let maximum: Double

    init(entries: [MeasurementHistoryEntry], usesPracticalRange: Bool) {
        var curves: [Curve] = []
        var lower = Double.infinity
        var upper = -Double.infinity
        var maximum = 0.0
        for entry in entries {
            let measurement = entry.measurement
            guard !measurement.spectrum.isEmpty else { continue }
            let range = measurement.displaySpectrumRange(usesPracticalRange: usesPracticalRange)
            let samples = measurement.spectrum.filter { range.containsSample($0) && $0.value.isFinite }
                .sorted { $0.wavelength < $1.wavelength }
            guard !samples.isEmpty else { continue }
            lower = min(lower, range.lowerBound)
            upper = max(upper, range.upperBound)
            maximum = max(maximum, samples.lazy.map(\.value).max() ?? 0)
            curves.append(Curve(id: entry.id, hover: MeasurementHoverInfo(entry), samples: samples))
        }
        self.curves = curves
        displayRange = lower <= upper ? lower...upper : SpectrumChartStyle.visibleSpectrumRange
        self.maximum = maximum
    }

    /// Search only the segments crossing the pointer's horizontal hit area.
    func nearestCurve(
        to pointer: CGPoint, wavelengths: ClosedRange<Double>, plotHeight: CGFloat,
        tolerance: CGFloat, project: (SpectralSample) -> CGPoint?
    ) -> Curve? {
        var nearest: Curve?
        var bestDistance = tolerance * tolerance
        for curve in curves {
            let samples = curve.samples
            if samples.count == 1, let sample = samples.first, wavelengths.contains(sample.wavelength),
               let p = project(sample), (0...plotHeight).contains(p.y) {
                let dx = pointer.x - p.x, dy = pointer.y - p.y
                let distance = dx * dx + dy * dy
                if distance <= bestDistance {
                    bestDistance = distance
                    nearest = curve
                }
                continue
            }
            var lower = 0
            var upper = samples.count
            while lower < upper {
                let middle = lower + (upper - lower) / 2
                if samples[middle].wavelength < wavelengths.lowerBound {
                    lower = middle + 1
                } else {
                    upper = middle
                }
            }
            var index = max(0, lower - 1)
            while index + 1 < samples.count && samples[index].wavelength <= wavelengths.upperBound {
                let first = samples[index]
                let second = samples[index + 1]
                index += 1
                guard let a = project(first), let b = project(second),
                      let distance = Self.squaredDistance(from: pointer, to: a, b, plotHeight: plotHeight),
                      distance <= bestDistance else { continue }
                // At an exact overlap the last stroke is the one drawn on top.
                bestDistance = distance
                nearest = curve
            }
        }
        return nearest
    }

    private static func squaredDistance(
        from point: CGPoint, to a: CGPoint, _ b: CGPoint, plotHeight: CGFloat
    ) -> CGFloat? {
        guard max(a.y, b.y) >= 0, min(a.y, b.y) <= plotHeight else { return nil }
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return nil }
        var t = ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared
        // Fixed Y limits can clip a segment. Only its visible part is hoverable.
        if dy != 0 {
            let top = -a.y / dy
            let bottom = (plotHeight - a.y) / dy
            t = min(max(t, min(top, bottom)), max(top, bottom))
        }
        t = min(max(t, 0), 1)
        let x = a.x + t * dx - point.x
        let y = a.y + t * dy - point.y
        return x * x + y * y
    }
}

extension SpotMeasurement {
    func displaySpectrumRange(usesPracticalRange: Bool) -> ClosedRange<Double> {
        if usesPracticalRange, let range = validatedPracticalSpectrumRange { return range.closedRange }
        guard spectrumStart.isFinite, spectrumEnd.isFinite, spectrumStart <= spectrumEnd else {
            return SpectrumChartStyle.visibleSpectrumRange
        }
        return spectrumStart...spectrumEnd
    }

    var reflectanceD50Lab: Vector3? {
        if let lab, (labWhitePoint ?? "D50").caseInsensitiveCompare("D50") == .orderedSame {
            return lab
        }
        return try? ReflectanceIlluminantColorComparisonCalculator.referenceLab(for: self)
    }
}

extension ClosedRange where Bound == Double {
    func containsSample(_ sample: SpectralSample) -> Bool {
        let tolerance = 0.000_001
        return sample.wavelength >= lowerBound - tolerance && sample.wavelength <= upperBound + tolerance
    }
}

struct ReflectanceHistoryComparison: Sendable {
    struct LabPoint: Identifiable, Sendable {
        let id: MeasurementHistoryEntry.ID
        let hover: MeasurementHoverInfo
        let lab: Vector3
    }

    struct Marker: Sendable {
        let point: PhysiologicalChromaticityPoint
        let hover: MeasurementHoverInfo
        let whitePoint: String?
    }

    let markers: [Marker]
    let labPoints: [LabPoint]
    let maximumDeltaE76: Double?
    let maximumDeltaE00: Double?

    static func calculate(entries: [MeasurementHistoryEntry]) async throws -> Self {
        var markers: [Marker] = []
        var labPoints: [LabPoint] = []
        for entry in entries {
            try Task.checkCancellation()
            let measurement = entry.measurement
            let hover = MeasurementHoverInfo(entry)
            if let result = try? CIE2006Chromaticity.measuredResult(for: measurement) {
                markers.append(Marker(point: result.point, hover: hover, whitePoint: measurement.labWhitePoint))
            }
            if let lab = measurement.reflectanceD50Lab,
               lab.first.isFinite, lab.second.isFinite, lab.third.isFinite {
                labPoints.append(LabPoint(id: entry.id, hover: hover, lab: lab))
            }
        }

        var maximum76: Double?
        var maximum00: Double?
        for (index, point) in labPoints.enumerated() {
            try Task.checkCancellation()
            for other in labPoints.dropFirst(index + 1) {
                let e76 = CIEColorDifference.deltaE76(point.lab, other.lab)
                let e00 = CIEColorDifference.deltaE2000(point.lab, other.lab)
                if e76.isFinite { maximum76 = max(maximum76 ?? 0, e76) }
                if e00.isFinite { maximum00 = max(maximum00 ?? 0, e00) }
            }
        }
        return Self(markers: markers, labPoints: labPoints, maximumDeltaE76: maximum76, maximumDeltaE00: maximum00)
    }
}
