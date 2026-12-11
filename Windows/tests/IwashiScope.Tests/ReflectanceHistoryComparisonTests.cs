using System.Runtime.ExceptionServices;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using IwashiScope.App.Wpf.Controls;
using IwashiScope.App.Wpf.Rendering;
using IwashiScope.Core.Calculations;
using IwashiScope.Core.History;
using IwashiScope.Core.Models;

namespace IwashiScope.Tests;

public sealed class ReflectanceHistoryComparisonTests
{
    private static MeasurementHistoryEntry Entry(Vector3? lab, double value, string? name = null) =>
        MeasurementHistoryEntry.Create(TestMeasurementFactory.Create(MeasurementMode.Reflectance) with
        {
            Lab = lab, SpectrumStart = 400, SpectrumEnd = 700, DeclaredStepCount = 2,
            PracticalSpectrumRange = null, Spectrum = [new(0, 400, value), new(1, 700, value)]
        }, name);

    [Fact]
    public void MaximaAreIndependentAndD50FallbackDoesNotInventXyOrMeasuredLab()
    {
        var a = Entry(new(50, 0, 0), 20, "見本");
        var b = Entry(new(50, 100, 0), 40);
        var c = Entry(new(85, 50, 0), 60);
        var result = ReflectanceHistoryComparison.Calculate([a, b, c], default);
        Assert.Equal(100d, result.Maximum76);
        Assert.Equal(CieColorDifference.DeltaE2000(a.Measurement.Lab!, c.Measurement.Lab!), result.Maximum00);
        Assert.All(result.Points, p => Assert.NotNull(p.Xy));
        Assert.Equal("見本" + Environment.NewLine + "Lab:50.0/0.0/0.0", ComparisonHoverTip.Text(a));
        var fallback = Entry(null, 40);
        var labOnly = b with { Measurement = b.Measurement with { Spectrum = [] } };
        result = ReflectanceHistoryComparison.Calculate([fallback, labOnly], default);
        Assert.Null(result.Points[1].Xy);
        Assert.NotNull(result.Maximum00);
        Assert.Equal("Lab:—", ComparisonHoverTip.Text(fallback));
        Assert.Null(ReflectanceHistoryComparison.Calculate([labOnly], default).Maximum00);
        Assert.Throws<OperationCanceledException>(() => ReflectanceHistoryComparison.Calculate([a, b], new CancellationToken(true)));
    }

    [Fact]
    public void EachSpectrumKeepsItsRangeAndIdentity()
    {
        var a = Entry(new(50, 0, 0), 50);
        a = a with { Measurement = a.Measurement with { PracticalSpectrumRange = new(400, 400),
            Spectrum = [new(0, 400, 35), new(1, 700, 120)] } };
        var b = Entry(null, 80);
        b = b with { Measurement = b.Measurement with { SpectrumStart = 450, SpectrumEnd = 740,
            Spectrum = [new(0, 450, 80), new(1, 740, 80)] } };
        var spectrum = ComparisonSpectrum.Create([a, b], true);
        Assert.Equal((400d, 740d, 80d), (spectrum.Start, spectrum.End, spectrum.Maximum));
        Assert.Same(a, spectrum.Curves[0].Entry);
        Assert.Single(spectrum.Curves[0].Samples);
        Assert.Equal(120d, ComparisonSpectrum.Create([a,b], false).Maximum);
        Assert.All(SpectrumYAxisConfiguration.ForMeasurementMode(MeasurementMode.Reflectance)
            .ResolveScale(double.MaxValue).TickValues, tick => Assert.True(double.IsFinite(tick)));
    }

    [Fact]
    public void RenderedWpfChartsFindOnlyVisibleLinesAndMarks()
    {
        Exception? error = null;
        var thread = new Thread(() =>
        {
            try
            {
                var a = Entry(new(50, 0, 0), 20, "A");
                var b = Entry(new(75, 50, -50), 70);
                var size = new Size(500, 338);
                void Render(FrameworkElement element)
                {
                    element.Measure(size);
                    element.Arrange(new Rect(size));
                    element.UpdateLayout();
                    var bitmap = new RenderTargetBitmap(500, 338, 96, 96, PixelFormats.Pbgra32);
                    bitmap.Render(element);
                }
                var spectrum = new ComparisonSpectrumChart { Entries = new[] { a, b },
                    Configuration = new(SpectrumYAxisMode.Fixed, 100) };
                Render(spectrum);
                var plot = ChartDrawing.PlotRect(new Rect(size));
                Assert.Same(a, spectrum.HitEntry(new(plot.Left + plot.Width / 2, plot.Bottom - plot.Height * .2)));
                Assert.Null(spectrum.HitEntry(new(plot.Left + plot.Width / 2, plot.Bottom - plot.Height * .45)));

                var diagram = new HistoryComparisonDiagram { ShowLab = true, Comparison = ReflectanceHistoryComparison.Calculate([a,b], default) };
                Render(diagram);
                // At 500 DIP the plane is 260 DIP square. L*=50 and (0,0) share a Y coordinate.
                Assert.Same(a, diagram.HitEntry(new(198, 165)));
                Assert.Same(a, diagram.HitEntry(new(408, 165)));
                Assert.Null(diagram.HitEntry(new(360, 165)));
                diagram.ShowLab = false;
                Render(diagram);
                var xy = diagram.Comparison.Points[0].Xy!.Value;
                var xyPlot = ChromaticityDrawing.Plot(new Rect(100, 0, 300, 337.5));
                // Equal-reflectance chromaticities overlap. The topmost entry wins.
                Assert.NotNull(diagram.HitEntry(new(xyPlot.Left + xy.X / .8 * xyPlot.Width, xyPlot.Bottom - xy.Y / .9 * xyPlot.Height)));
            }
            catch (Exception ex) { error = ex; }
        });
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start(); thread.Join();
        if (error != null) ExceptionDispatchInfo.Capture(error).Throw();
    }
}
