using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using IwashiScope.App.Wpf.ColorManagement;
using IwashiScope.App.Wpf.Rendering;
using IwashiScope.Core.Calculations;
using IwashiScope.Core.History;
using IwashiScope.Core.Models;

namespace IwashiScope.App.Wpf.Controls;

public sealed class ComparisonSpectrumChart : ColorManagedChartElement
{
    private static readonly double[][] Patterns = [[], [8, 4], [1, 4], [8, 4, 1, 4], [4, 3], [12, 4, 3, 4]];
    private readonly ComparisonHoverTip _tooltip;
    private readonly List<(MeasurementHistoryEntry Entry, Point[] Points)> _lines = [];
    private ComparisonSpectrum? _spectrum;
    private Rect _plot;

    public ComparisonSpectrumChart()
    {
        ClipToBounds = true;
        _tooltip = new(this);
    }

    public static readonly DependencyProperty EntriesProperty = DependencyProperty.Register(
        nameof(Entries), typeof(IReadOnlyList<MeasurementHistoryEntry>), typeof(ComparisonSpectrumChart),
        new FrameworkPropertyMetadata(null, FrameworkPropertyMetadataOptions.AffectsRender, Rebuild));
    public static readonly DependencyProperty PracticalProperty = DependencyProperty.Register(
        nameof(Practical), typeof(bool), typeof(ComparisonSpectrumChart),
        new FrameworkPropertyMetadata(true, FrameworkPropertyMetadataOptions.AffectsRender, Rebuild));
    public static readonly DependencyProperty ConfigurationProperty = DependencyProperty.Register(
        nameof(Configuration), typeof(SpectrumYAxisConfiguration), typeof(ComparisonSpectrumChart),
        new FrameworkPropertyMetadata(SpectrumYAxisConfiguration.ForMeasurementMode(MeasurementMode.Reflectance),
            FrameworkPropertyMetadataOptions.AffectsRender, (d, _) => ((ComparisonSpectrumChart)d)._tooltip.Close()));

    public IReadOnlyList<MeasurementHistoryEntry>? Entries { get => (IReadOnlyList<MeasurementHistoryEntry>?)GetValue(EntriesProperty); set => SetValue(EntriesProperty, value); }
    public bool Practical { get => (bool)GetValue(PracticalProperty); set => SetValue(PracticalProperty, value); }
    public SpectrumYAxisConfiguration Configuration { get => (SpectrumYAxisConfiguration)GetValue(ConfigurationProperty); set => SetValue(ConfigurationProperty, value); }

    private static void Rebuild(DependencyObject d, DependencyPropertyChangedEventArgs _)
    {
        var view = (ComparisonSpectrumChart)d;
        view._tooltip.Close();
        view._lines.Clear();
        view._spectrum = view.Entries is { Count: >= 2 } entries ? ComparisonSpectrum.Create(entries, view.Practical) : null;
    }

    protected override void DrawContent(DrawingContext dc)
    {
        _lines.Clear();
        var bounds = new Rect(RenderSize);
        dc.DrawRectangle(Brushes.White, null, bounds);
        if (_spectrum is not { } spectrum) return;
        _plot = ChartDrawing.PlotRect(bounds);
        var axis = Configuration.ResolveScale(spectrum.Maximum);
        dc.DrawRectangle(ChartDrawing.SpectrumGradient(spectrum.Start, spectrum.End, 0.17), null, _plot);
        ChartDrawing.DrawSpectrumGrid(dc, bounds, _plot, spectrum.Start, spectrum.End, axis, VisualTreeHelper.GetDpi(this).PixelsPerDip);
        dc.PushClip(new RectangleGeometry(_plot));
        foreach (var curve in spectrum.Curves)
        {
            var points = curve.Samples.Select(s => new Point(ChartDrawing.MapX(s.Wavelength, spectrum.Start, spectrum.End, _plot),
                _plot.Bottom - s.Value / axis.UpperBound * _plot.Height)).ToArray();
            var pattern = Patterns[_lines.Count % Patterns.Length];
            var pen = new Pen(Brushes.Black, 1.8) { DashStyle = new DashStyle(pattern.Select(x => x / 1.8), 0), DashCap = PenLineCap.Round };
            if (points.Length == 1) dc.DrawEllipse(Brushes.Black, null, points[0], 2, 2);
            else ChartDrawing.DrawPolyline(dc, points, pen);
            _lines.Add((curve.Entry, points));
        }
        dc.Pop();
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        var pointer = e.GetPosition(this);
        _tooltip.Show(pointer, HitEntry(pointer));
    }

    internal MeasurementHistoryEntry? HitEntry(Point pointer)
    {
        MeasurementHistoryEntry? selected = null;
        double best = 36;
        if (_plot.Contains(pointer))
        {
            foreach (var (entry, points) in _lines)
            {
                int lo = 0, hi = points.Length;
                while (lo < hi)
                {
                    var mid = lo + (hi - lo) / 2;
                    if (points[mid].X < pointer.X - 6) lo = mid + 1; else hi = mid;
                }
                if (points.Length == 1 && _plot.Contains(points[0]))
                {
                    var distance = (points[0] - pointer).LengthSquared;
                    if (distance <= best) { selected = entry; best = distance; }
                }
                for (var i = Math.Max(0, lo - 1); i + 1 < points.Length && points[i].X <= pointer.X + 6; i++)
                {
                    var a = points[i]; var b = points[i + 1];
                    if (Math.Max(a.Y, b.Y) < _plot.Top || Math.Min(a.Y, b.Y) > _plot.Bottom) continue;
                    var direction = b - a;
                    if (direction.LengthSquared <= 0) continue;
                    var t = Vector.Multiply(pointer - a, direction) / direction.LengthSquared;
                    if (direction.Y != 0)
                    {
                        var top = (_plot.Top - a.Y) / direction.Y;
                        var bottom = (_plot.Bottom - a.Y) / direction.Y;
                        t = Math.Clamp(t, Math.Min(top, bottom), Math.Max(top, bottom));
                    }
                    var distance = (a + Math.Clamp(t, 0, 1) * direction - pointer).LengthSquared;
                    if (distance <= best) { selected = entry; best = distance; }
                }
            }
        }
        return selected;
    }
}
