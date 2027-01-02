using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;

namespace LiveCaptionsTranslator;

internal sealed class CaptionRows : StackPanel
{
    private readonly TextBlock probe = new() { TextWrapping = TextWrapping.Wrap };
    private readonly Run run = new();
    private string text = "", rendered = "";
    private double width, scale;

    public CaptionRows() => probe.Inlines.Add(run);
    public event Action<int>? RowsRemoved;

    public string Text
    {
        get => text;
        set
        {
            if (text == value) return;
            text = value;
            InvalidateMeasure();
        }
    }

    public void SetFont(FontFamily family, double size)
    {
        if (probe.FontFamily.Equals(family) && probe.FontSize == size) return;
        probe.FontFamily = family;
        probe.FontSize = size;
        width = 0;
        InvalidateMeasure();
    }

    // Use the same physical pixel height for every row and the scroll viewport.
    public double LineHeight
    {
        get
        {
            double dpi = VisualTreeHelper.GetDpi(this).DpiScaleY;
            return Math.Round(Math.Ceiling(probe.FontFamily.LineSpacing * probe.FontSize) * dpi) / dpi;
        }
    }

    protected override Size MeasureOverride(Size available)
    {
        var dpi = VisualTreeHelper.GetDpi(this);
        if (available.Width > 0 && double.IsFinite(available.Width))
        {
            if (width != available.Width || scale != dpi.DpiScaleY)
            {
                width = available.Width;
                scale = dpi.DpiScaleY;
                VisualTreeHelper.SetRootDpi(probe, dpi);
                Children.Clear();
                rendered = "";
            }
            if (rendered != text) UpdateRows();
        }
        return base.MeasureOverride(available);
    }

    // CaptionStream drops old sentences from the front of its rolling history.
    // Shorten the first surviving row without repacking the rows below it.
    private void TrimHistory()
    {
        const int anchor = 64;
        if (text.Length < anchor || rendered.Length <= anchor) return;
        int skip = rendered.AsSpan().IndexOf(text.AsSpan(0, anchor), StringComparison.Ordinal);
        if (skip <= 0) return;

        int count = 0;
        while (skip > 0)
        {
            var row = (TextBlock)Children[count];
            if (skip < row.Text.Length)
            {
                row.Text = row.Text[skip..];
                break;
            }
            skip -= row.Text.Length;
            count++;
        }
        if (count == 0) return;
        Children.RemoveRange(0, count);
        RowsRemoved?.Invoke(count);
    }

    private void UpdateRows()
    {
        TrimHistory();
        int offset = 0, index = 0;
        // Keep completed rows, including their trailing spaces. Reopen the
        // last row so that a growing word can still wrap as a whole.
        while (index < Children.Count - 1)
        {
            string row = ((TextBlock)Children[index]).Text;
            if (!text.AsSpan(offset).StartsWith(row.AsSpan(), StringComparison.Ordinal)) break;
            offset += row.Length;
            index++;
        }

        // Ask WPF for the actual line breaks, including CJK and surrogate pairs.
        string tail = text[offset..];
        run.Text = tail;
        probe.Measure(new Size(width, double.PositiveInfinity));
        probe.Arrange(new Rect(0, 0, width, probe.DesiredSize.Height));
        var start = run.ContentStart;
        int from = 0;
        for (var next = start.GetLineStartPosition(1); next != null; next = next.GetLineStartPosition(1))
        {
            int to = start.GetOffsetToPosition(next);
            SetRow(index++, tail[from..to]);
            from = to;
        }
        if (from < tail.Length) SetRow(index++, tail[from..]);
        if (Children.Count > index) Children.RemoveRange(index, Children.Count - index);
        rendered = text;
    }

    private void SetRow(int index, string value)
    {
        if (index == Children.Count)
            Children.Add(new TextBlock
            {
                FontFamily = probe.FontFamily, FontSize = probe.FontSize,
                Height = LineHeight, LineHeight = LineHeight,
                LineStackingStrategy = LineStackingStrategy.BlockLineHeight,
                TextAlignment = TextAlignment.Left
            });
        var row = (TextBlock)Children[index];
        if (row.Text != value) row.Text = value;
    }
}
