using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using IwashiScope.App.Wpf.ColorManagement;
using IwashiScope.App.Wpf.Rendering;
using IwashiScope.Core.Calculations;
using IwashiScope.Core.History;
using IwashiScope.Core.Models;

namespace IwashiScope.App.Wpf.Controls;

public sealed class HistoryComparisonDiagram : FrameworkElement
{
    private readonly ComparisonHoverTip _tooltip;
    private readonly List<(Point Center, MeasurementHistoryEntry Entry)> _targets = [];
    private static readonly Pen GridPen = new(Brushes.LightGray, 0.6);
    private static readonly Pen AxisPen = new(Brushes.Gray, 0.8);
    private static readonly LinearGradientBrush AColors = Gradient(Colors.Green, Colors.Red, false);
    private static readonly LinearGradientBrush BColors = Gradient(Colors.Blue, Colors.Yellow, true);
    private static readonly LinearGradientBrush LightnessColors = new(Colors.White, Colors.Black, 90) { Opacity = 0.16 };

    static HistoryComparisonDiagram()
    {
        GridPen.Freeze();
        AxisPen.Freeze();
        LightnessColors.Freeze();
    }

    public HistoryComparisonDiagram()
    {
        _tooltip = new(this);
        ClipToBounds = true;
    }

    public static readonly DependencyProperty ComparisonProperty = DependencyProperty.Register(
        nameof(Comparison), typeof(ReflectanceHistoryComparison), typeof(HistoryComparisonDiagram),
        new FrameworkPropertyMetadata(null, FrameworkPropertyMetadataOptions.AffectsRender, Reset));
    public static readonly DependencyProperty ShowLabProperty = DependencyProperty.Register(
        nameof(ShowLab), typeof(bool), typeof(HistoryComparisonDiagram),
        new FrameworkPropertyMetadata(false, FrameworkPropertyMetadataOptions.AffectsRender, Reset));

    public ReflectanceHistoryComparison? Comparison { get => (ReflectanceHistoryComparison?)GetValue(ComparisonProperty); set => SetValue(ComparisonProperty, value); }
    public bool ShowLab { get => (bool)GetValue(ShowLabProperty); set => SetValue(ShowLabProperty, value); }

    private static void Reset(DependencyObject d, DependencyPropertyChangedEventArgs _)
    {
        var diagram = (HistoryComparisonDiagram)d;
        diagram._targets.Clear();
        diagram._tooltip.Close();
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        var width = double.IsFinite(availableSize.Width) ? availableSize.Width : 480;
        return new(width, width * 0.6 * 0.9 / 0.8);
    }

    protected override void OnRender(DrawingContext dc)
    {
        base.OnRender(dc);
        _targets.Clear();
        var bounds = new Rect(RenderSize);
        dc.DrawRectangle(Brushes.Transparent, null, bounds);
        var colors = DisplayColorContext.GetContext(this);
        var points = Comparison?.Points ?? [];
        if (ShowLab) DrawLab(dc, bounds, colors, points);
        else DrawXy(dc, bounds, colors, points);
    }

    private void DrawXy(DrawingContext dc, Rect bounds, DisplayColorContext? colors, IReadOnlyList<ComparisonSample> samples)
    {
        var width = bounds.Width * 0.6;
        var diagram = new Rect((bounds.Width - width) / 2, 0, width, width * 0.9 / 0.8);
        ChromaticityDrawing.Draw(dc, diagram, null, null, ConfusionColorMode.C, false, colors);
        var plot = ChromaticityDrawing.Plot(diagram);
        foreach (var sample in samples)
        {
            if (sample.Xy is not { X: >= 0 and <= 0.8, Y: >= 0 and <= 0.9 } xy) continue;
            var center = new Point(plot.Left + xy.X / 0.8 * plot.Width, plot.Bottom - xy.Y / 0.9 * plot.Height);
            var m = sample.Entry.Measurement;
            DrawMarker(dc, center, sample.Entry, m.Lab, m.LabWhitePoint, colors, 7);
        }
    }

    private void DrawLab(DrawingContext dc, Rect bounds, DisplayColorContext? colors, IReadOnlyList<ComparisonSample> samples)
    {
        var side = Math.Min(bounds.Width * 0.6 - 40, Math.Min(bounds.Width - 155, bounds.Height - 48));
        if (side <= 0) return;
        var plane = new Rect((bounds.Width - side - 104) / 2, (bounds.Height - side) / 2 - 4, side, side);
        var lightness = new Rect(plane.Right + 58, plane.Top, 44, side);
        double X(double a) => plane.Left + (a + 100) / 200 * side;
        double Y(double b) => plane.Bottom - (b + 100) / 200 * side;
        double L(double value) => lightness.Bottom - value / 100 * side;
        var lx = lightness.Left + lightness.Width / 2;
        var dpi = VisualTreeHelper.GetDpi(this).PixelsPerDip;
        void Label(string text, double x, double y)
        {
            var label = ChartDrawing.Formatted(text, 10, SystemColors.ControlTextBrush, dpi);
            dc.DrawText(label, new Point(x - label.Width / 2, y - label.Height / 2));
        }
        dc.DrawRectangle(AColors, GridPen, plane);
        dc.DrawRectangle(BColors, null, plane);
        dc.DrawRectangle(LightnessColors, null, lightness);
        for (var value = -100; value <= 100; value += 50)
        {
            var pen = value == 0 ? AxisPen : GridPen;
            dc.DrawLine(pen, new Point(X(value), plane.Top), new Point(X(value), plane.Bottom));
            dc.DrawLine(pen, new Point(plane.Left, Y(value)), new Point(plane.Right, Y(value)));
        }
        dc.DrawLine(AxisPen, new Point(lx, lightness.Top), new Point(lx, lightness.Bottom));
        for (var value = 0; value <= 100; value += 10)
            dc.DrawLine(GridPen, new Point(lightness.Left, L(value)), new Point(lightness.Right, L(value)));

        var linkPen = new Pen(SystemColors.HighlightBrush, 1);
        var marks = new List<(Point Center, ComparisonSample Sample)>();
        foreach (var sample in samples)
        {
            if (sample.D50Lab is not { } lab) continue;
            var ab = new Point(X(lab.Second), Y(lab.Third));
            var l = new Point(lx, L(lab.First));
            var hasAB = lab.Second is >= -100 and <= 100 && lab.Third is >= -100 and <= 100;
            var hasL = lab.First is >= 0 and <= 100;
            if (hasAB && hasL) dc.DrawLine(linkPen, ab, l);
            if (hasAB) marks.Add((ab, sample));
            if (hasL) marks.Add((l, sample));
        }
        foreach (var (center, sample) in marks)
            DrawMarker(dc, center, sample.Entry, sample.D50Lab, "D50", colors, 5.5);

        for (var value = -50; value <= 100; value += 50)
        {
            Label(value.ToString(), X(value), plane.Bottom + 8);
            Label(value.ToString(), plane.Left - 12, Y(value));
        }
        Label("-100", plane.Left - 9, plane.Bottom + 8);
        Label("−a*", plane.Left - 28, Y(0));
        Label("+a*", plane.Right + 13, Y(0));
        Label("+b*", X(0), plane.Top - 9);
        Label("−b*", X(0), plane.Bottom + 22);
        Label("L*", lx, lightness.Top - 9);
        for (var value = 0; value <= 100; value += 10) Label(value.ToString(), lightness.Left - 12, L(value));
    }

    private void DrawMarker(DrawingContext dc, Point center, MeasurementHistoryEntry entry, Vector3? lab,
        string? whitePoint, DisplayColorContext? colors, double radius)
    {
        Brush? fill = null;
        if (lab is { IsFinite: true })
        {
            if (colors != null) fill = colors.LabBrush(lab, whitePoint);
            else
            {
                var rgb = LabColorConverter.Convert(lab, whitePoint).Srgb;
                fill = new SolidColorBrush(Color.FromRgb(rgb.RedByte, rgb.GreenByte, rgb.BlueByte));
            }
        }
        dc.DrawEllipse(fill, AxisPen, center, radius, radius);
        _targets.Add((center, entry));
    }

    private static LinearGradientBrush Gradient(Color negative, Color positive, bool vertical)
    {
        var brush = new LinearGradientBrush
        {
            StartPoint = vertical ? new Point(0, 1) : new Point(0, 0),
            EndPoint = vertical ? new Point(0, 0) : new Point(1, 0), Opacity = 0.16,
            GradientStops = new GradientStopCollection { new(negative, 0), new(Colors.Transparent, 0.5), new(positive, 1) }
        };
        brush.Freeze();
        return brush;
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        var pointer = e.GetPosition(this);
        _tooltip.Show(pointer, HitEntry(pointer));
    }

    internal MeasurementHistoryEntry? HitEntry(Point pointer)
    {
        MeasurementHistoryEntry? found = null;
        double best = ShowLab ? 49 : 64;
        foreach (var (center, entry) in _targets)
        {
            var distance = (pointer - center).LengthSquared;
            if (distance <= best) { found = entry; best = distance; }
        }
        return found;
    }
}
