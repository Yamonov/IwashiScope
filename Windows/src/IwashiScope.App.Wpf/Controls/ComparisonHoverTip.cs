using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using IwashiScope.Core.History;

namespace IwashiScope.App.Wpf.Controls;

internal sealed class ComparisonHoverTip
{
    private readonly FrameworkElement _owner;
    private readonly ToolTip _tip = new() { IsHitTestVisible = false, Placement = PlacementMode.RelativePoint };
    private MeasurementHistoryEntry? _entry;

    internal ComparisonHoverTip(FrameworkElement owner)
    {
        _owner = owner;
        _tip.PlacementTarget = owner;
        owner.MouseLeave += (_, _) => Close();
        owner.Unloaded += (_, _) => Close();
        owner.IsVisibleChanged += (_, _) => { if (!owner.IsVisible) Close(); };
    }

    internal static string Text(MeasurementHistoryEntry entry)
    {
        var values = entry.Measurement.Lab is { IsFinite: true } lab
            ? $"Lab:{lab.First:F1}/{lab.Second:F1}/{lab.Third:F1}" : "Lab:—";
        return string.IsNullOrEmpty(entry.Name) ? values : entry.Name + Environment.NewLine + values;
    }

    internal void Show(Point pointer, MeasurementHistoryEntry? entry)
    {
        if (entry == null) { Close(); return; }
        if (!ReferenceEquals(entry, _entry))
        {
            _entry = entry;
            _tip.Content = Text(entry);
        }
        _tip.HorizontalOffset = Math.Clamp(pointer.X - _tip.ActualWidth / 2, 0, Math.Max(0, _owner.ActualWidth - _tip.ActualWidth));
        _tip.VerticalOffset = pointer.Y >= _tip.ActualHeight + 8 ? pointer.Y - _tip.ActualHeight - 8 : pointer.Y + 8;
        _tip.IsOpen = true;
    }

    internal void Close() { _tip.IsOpen = false; _entry = null; }
}
