using IwashiScope.Core.History;
using IwashiScope.Core.Models;

namespace IwashiScope.Core.Calculations;

public sealed record ComparisonSample(MeasurementHistoryEntry Entry, PhysiologicalPoint? Xy, Vector3? D50Lab);

public sealed record ReflectanceHistoryComparison(IReadOnlyList<ComparisonSample> Points, double? Maximum76, double? Maximum00)
{
    public static ReflectanceHistoryComparison Calculate(IReadOnlyList<MeasurementHistoryEntry> entries, CancellationToken token)
    {
        var points = new List<ComparisonSample>(entries.Count);
        var labs = new List<Vector3>();
        double? maximum76 = null, maximum00 = null;
        foreach (var entry in entries)
        {
            token.ThrowIfCancellationRequested();
            if (entry.Measurement.Mode != MeasurementMode.Reflectance) continue;
            var xy = Cie2006Chromaticity.Measure(entry.Measurement, out _)?.Point;
            var lab = D50Lab(entry.Measurement);
            points.Add(new(entry, xy, lab));
            if (lab == null) continue;
            foreach (var other in labs)
            {
                token.ThrowIfCancellationRequested();
                var e76 = CieColorDifference.DeltaE76(lab, other);
                var e00 = CieColorDifference.DeltaE2000(lab, other);
                if (double.IsFinite(e76)) maximum76 = Math.Max(maximum76 ?? 0, e76);
                if (double.IsFinite(e00)) maximum00 = Math.Max(maximum00 ?? 0, e00);
            }
            labs.Add(lab);
        }
        return new(points, maximum76, maximum00);
    }

    public static Vector3? D50Lab(SpotMeasurement? measurement)
    {
        if (measurement is not { Mode: MeasurementMode.Reflectance }) return null;
        if (measurement.Lab is { IsFinite: true } lab &&
            string.Equals(measurement.LabWhitePoint ?? "D50", "D50", StringComparison.OrdinalIgnoreCase))
            return lab;
        try
        {
            var result = ReflectanceIlluminantColorComparisonCalculator.ReferenceLab(measurement);
            return result.IsFinite ? result : null;
        }
        catch (ColorAppearanceException) { return null; }
    }
}

public sealed record ComparisonCurve(MeasurementHistoryEntry Entry, IReadOnlyList<SpectralSample> Samples);

public sealed record ComparisonSpectrum(IReadOnlyList<ComparisonCurve> Curves, double Start, double End, double Maximum)
{
    public static ComparisonSpectrum Create(IReadOnlyList<MeasurementHistoryEntry> entries, bool practical)
    {
        var curves = new List<ComparisonCurve>(entries.Count);
        double start = double.PositiveInfinity, end = double.NegativeInfinity, maximum = 0;
        foreach (var entry in entries)
        {
            var m = entry.Measurement;
            if (m.Mode != MeasurementMode.Reflectance) continue;
            var range = practical ? m.ValidatedPracticalSpectrumRange : null;
            range ??= double.IsFinite(m.SpectrumStart) && double.IsFinite(m.SpectrumEnd) && m.SpectrumStart <= m.SpectrumEnd
                ? new(m.SpectrumStart, m.SpectrumEnd) : new(380, 730);
            var samples = m.Spectrum.Where(s => double.IsFinite(s.Value) &&
                s.Wavelength >= range.Start - 1e-6 && s.Wavelength <= range.End + 1e-6).OrderBy(s => s.Wavelength).ToArray();
            if (samples.Length == 0) continue;
            curves.Add(new(entry, samples));
            start = Math.Min(start, range.Start);
            end = Math.Max(end, range.End);
            maximum = Math.Max(maximum, samples.Max(s => s.Value));
        }
        return new(curves, curves.Count == 0 ? 380 : start, curves.Count == 0 ? 730 : end, maximum);
    }
}
