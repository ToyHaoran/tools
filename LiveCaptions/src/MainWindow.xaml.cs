using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using LiveCaptionsTranslator.apis;
using LiveCaptionsTranslator.models;
using Forms = System.Windows.Forms;
using Item = System.Windows.Forms.ToolStripMenuItem;

namespace LiveCaptionsTranslator;

public partial class MainWindow : Window
{
    private readonly Translator translator = new();
    private readonly Setting settings = Translator.Setting;
    private readonly Forms.ContextMenuStrip menu = new();
    private readonly Forms.NotifyIcon tray = new();

    private (int X, int Y) edge;
    private Point dragOrigin;
    private Rect initialBounds;
    private bool resizing, positioning, dragging;

    [STAThread]
    public static void Main()
    {
        var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
        app.Run(new MainWindow());
    }

    public MainWindow()
    {
        InitializeComponent();
        System.Windows.Forms.Integration.WindowsFormsHost.EnableWindowsFormsInterop();
        ApplyLayout();
        SizeChanged += (_, _) =>
        {
            LayoutLines();
            if (!resizing && !dragging) Position();
        };
        LocationChanged += (_, _) =>
        {
            if (IsLoaded && IsVisible && !positioning && !resizing && !dragging)
                RememberPosition();
        };
        Closing += (_, _) => SaveOnExit();
        translator.Display += Render;
        menu.Items.Add("实时字幕");
        menu.Opening += (_, e) =>
        {
            while (menu.Items.Count > 0) menu.Items[0].Dispose();
            BuildMenu();
            e.Cancel = false;
        };
        tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!);
        tray.Text = "实时字幕";
        tray.ContextMenuStrip = menu;
        tray.MouseClick += (_, e) => { if (e.Button == Forms.MouseButtons.Left) Toggle(); };
        tray.Visible = true;
        SourceLine.RowsRemoved += count =>
        {
            if (reading.Contains(SourceView)) ScrollByLines(SourceView, -count);
        };
        DpiChanged += (_, _) => LayoutLines();
        Loaded += Start;
        Closed += (_, _) =>
        {
            tray.Visible = false;
            tray.Dispose();
            menu.Dispose();
            translator.Dispose();
        };
    }

    private async void Start(object sender, RoutedEventArgs e)
    {
        Loaded -= Start;
        RestoreVisiblePosition();
        await translator.RunAsync();
    }

    private void Render(string source, string previous, string current)
    {
        if (SourceLine.Text != source) SourceLine.Text = source;
        if (previous.Length > 0 && current.Length > 0) current = " " + current;
        if (Previous.Text != previous) Previous.Text = previous;
        if (Current.Text != current) Current.Text = current;
        LayoutLines();
    }

    private readonly HashSet<ScrollViewer> reading = new();

    private void ScrollPane(object sender, MouseWheelEventArgs e)
    {
        var view = settings.Mode == CaptionMode.TranslationOnly || TranslatedView.IsMouseOver
            ? TranslatedView : SourceView;
        ScrollByLines(view, -Math.Sign(e.Delta) * 3);
        e.Handled = true;
    }

    private void ScrollByLines(ScrollViewer view, int lines)
    {
        double line = view == SourceView ? SourceLine.LineHeight : Translation.LineHeight;
        double target = Math.Clamp(view.VerticalOffset + line * lines, 0, view.ScrollableHeight);
        if (target < view.ScrollableHeight) reading.Add(view);
        else reading.Remove(view);
        view.ScrollToVerticalOffset(target);
    }

    private void FollowText(object sender, ScrollChangedEventArgs e)
    {
        var view = (ScrollViewer)sender;
        if (view.ScrollableHeight == 0) reading.Remove(view);
        if (!reading.Contains(view) && (e.ExtentHeightChange != 0 || e.ViewportHeightChange != 0))
            view.ScrollToBottom();
    }

    private void LayoutLines()
    {
        bool fixedHeight = SizeToContent == SizeToContent.Manual && double.IsFinite(Height);
        bool originalFirst = settings.Mode == CaptionMode.OriginalFirst;
        bool onlyTranslation = settings.Mode == CaptionMode.TranslationOnly;
        bool hasTranslation = Previous.Text.Length + Current.Text.Length > 0;
        bool showTranslation = onlyTranslation || (!settings.OriginalOnly && hasTranslation);
        bool dual = showTranslation && !onlyTranslation;

        Grid.SetRow(TranslatedView, originalFirst ? 2 : 0);
        Grid.SetRow(SourceView, originalFirst ? 0 : 2);
        SourceView.Visibility = onlyTranslation ? Visibility.Collapsed : Visibility.Visible;
        TranslatedView.Visibility = showTranslation ? Visibility.Visible : Visibility.Collapsed;
        Divider.Visibility = dual ? Visibility.Visible : Visibility.Collapsed;
        string waiting = onlyTranslation && !hasTranslation
            ? (translator.HasSource ? "等待译文…" : SourceLine.Text) : "";
        if (Waiting.Text != waiting) Waiting.Text = waiting;

        double source = SourceLine.LineHeight, translation = Translation.LineHeight;
        double padding = Panel.Padding.Top + Panel.Padding.Bottom + (dual ? Divider.Height : 0);
        MinHeight = padding + (onlyTranslation ? 0 : source) + (showTranslation ? translation : 0);
        double room = Math.Max(MinHeight, fixedHeight ? Height : MaxHeight) - padding;
        double translatedSpace = onlyTranslation ? room : 0;
        if (dual)
            translatedSpace = Math.Clamp(room * settings.TranslationShare, translation, Math.Max(translation, room - source));
        double sourceSpace = room - translatedSpace;
        var sourceRow = originalFirst ? TopRow : BottomRow;
        var translationRow = originalFirst ? BottomRow : TopRow;
        sourceRow.Height = fixedHeight ? new GridLength(sourceSpace, GridUnitType.Star) : GridLength.Auto;
        translationRow.Height = fixedHeight ? new GridLength(translatedSpace, GridUnitType.Star) : GridLength.Auto;

        double limit = fixedHeight ? double.PositiveInfinity : 5;
        TranslatedView.MaxHeight = Math.Min(limit, Math.Floor(translatedSpace / translation)) * translation;
        SourceView.MaxHeight = Math.Min(limit, Math.Floor(sourceSpace / source + 1e-6)) * source;
    }

    private double splitHeight;

    private void BeginSplit(object sender, DragStartedEventArgs e)
    {
        splitHeight = ActualHeight;
        SizeToContent = SizeToContent.Manual;
        Height = splitHeight;
    }

    private void ChangeSplit(object sender, DragDeltaEventArgs e)
    {
        double room = splitHeight - Divider.Height - Panel.Padding.Top - Panel.Padding.Bottom;
        double offset = Mouse.GetPosition(Panel).Y - Panel.Padding.Top - Divider.Height / 2;
        double topShare = Math.Clamp(offset / room, 0.05, 0.95);
        settings.TranslationShare = settings.Mode == CaptionMode.OriginalFirst ? 1 - topShare : topShare;
        LayoutLines();
    }

    private void EndSplit(object sender, DragCompletedEventArgs e)
    {
        settings.Height = (int)Math.Round(splitHeight);
        Save();
    }

    private void ApplyLayout()
    {
        Width = Math.Clamp(settings.Width, MinWidth, SystemParameters.VirtualScreenWidth);
        Translation.FontFamily = new FontFamily(settings.TranslationFont);
        Translation.FontSize = Math.Clamp(settings.FontSize, 12, 48);
        SourceLine.SetFont(new FontFamily(settings.SourceFont), Math.Clamp(settings.SourceFontSize ?? 22, 12, 48));
        Translation.LineHeight = Math.Ceiling(Translation.FontFamily.LineSpacing * Translation.FontSize);
        MaxHeight = SystemParameters.WorkArea.Height;
        SizeToContent = settings.Height.HasValue ? SizeToContent.Manual : SizeToContent.Height;
        Height = settings.Height.HasValue ? Math.Clamp(settings.Height.Value, 1, MaxHeight) : double.NaN;
        LayoutLines();
        var alpha = (byte)(Math.Clamp(settings.Opacity, 10, 100) * 255 / 100);
        Panel.Background = new SolidColorBrush(Color.FromArgb(alpha, 102, 99, 92));
        Position();
    }

    private double DockTop => Math.Max(SystemParameters.WorkArea.Top,
        SystemParameters.WorkArea.Bottom - ActualHeight - 6);

    private void Position()
    {
        var area = SystemParameters.WorkArea;
        double x = settings.Left ?? area.Left + (area.Width - Width) / 2;
        double y = settings.Top ?? DockTop;
        if (settings.Height == null && area.Contains(new Point(x, y)))
            y = Math.Clamp(y, area.Top, Math.Max(area.Top, area.Bottom - ActualHeight));

        positioning = true;
        try
        {
            Left = x;
            Top = y;
        }
        finally { positioning = false; }
    }

    private void RestoreVisiblePosition()
    {
        Position();
        // Check physical screen bounds after WPF has applied the monitor's DPI.
        var start = PointToScreen(new Point(0, 0));
        var end = PointToScreen(new Point(ActualWidth, ActualHeight));
        var bounds = new Rect(start, end);
        foreach (var monitor in Forms.Screen.AllScreens)
        {
            var area = monitor.WorkingArea;
            var overlap = Rect.Intersect(bounds, new Rect(area.Left, area.Top, area.Width, area.Height));
            if (overlap.Width >= 40 && overlap.Height >= Math.Min(16, bounds.Height)) return;
        }
        settings.Left = settings.Top = null;
        Position();
    }

    private void RememberPosition()
    {
        if (WindowState != WindowState.Normal || !double.IsFinite(Left) || !double.IsFinite(Top)) return;
        // Null coordinates mean automatic centering/docking. Allow for DPI rounding.
        bool docked = settings.Top == null && Math.Abs(Top - DockTop) <= 1;
        var area = SystemParameters.WorkArea;
        if (!docked || settings.Left.HasValue || Math.Abs(Left - (area.Left + (area.Width - Width) / 2)) > 1)
            settings.Left = Left;
        if (!docked) settings.Top = Top;
    }

    private void SaveOnExit()
    {
        try { translator.SaveTranscript(); }
        catch (Exception ex) when (ex is System.IO.IOException or UnauthorizedAccessException)
        {
            Notify("无法保存字幕原文，请检查运行目录权限和磁盘空间");
        }

        if (IsLoaded && WindowState == WindowState.Normal)
        {
            RememberPosition();
            if (double.IsFinite(Width)) settings.Width = (int)Math.Round(Width);
            settings.Height = SizeToContent == SizeToContent.Manual && double.IsFinite(Height)
                ? (int)Math.Round(Height) : null;
        }
        WriteSettings();
    }

    private (int X, int Y) HitEdge(Point point)
    {
        const int grip = 7;
        int x = point.X < grip ? -1 : point.X >= ActualWidth - grip ? 1 : 0;
        int y = point.Y < grip ? -1 : point.Y >= ActualHeight - grip ? 1 : 0;
        return (x, y);
    }

    private void MoveBar(object sender, MouseButtonEventArgs e)
    {
        if (e.LeftButton != MouseButtonState.Pressed || Divider.IsMouseOver) return;
        e.Handled = true;
        edge = HitEdge(e.GetPosition(this));
        if (edge != (0, 0))
        {
            dragOrigin = PointToScreen(e.GetPosition(this));
            initialBounds = new Rect(Left, Top, ActualWidth, ActualHeight);
            resizing = CaptureMouse();
            return;
        }
        dragging = true;
        try { DragMove(); }
        finally { dragging = false; }
        settings.Left = Left;
        settings.Top = Top;
        Save();
    }

    private void PointerMove(object sender, MouseEventArgs e)
    {
        if (!resizing && (Divider.IsMouseOver || Divider.IsDragging)) return;
        var point = e.GetPosition(this);
        if (!resizing)
        {
            Cursor = HitEdge(point) switch
            {
                (0, 0) => Cursors.Arrow,
                (0, _) => Cursors.SizeNS,
                (_, 0) => Cursors.SizeWE,
                (-1, -1) or (1, 1) => Cursors.SizeNWSE,
                _ => Cursors.SizeNESW
            };
            return;
        }
        var dpi = VisualTreeHelper.GetDpi(this);
        var delta = PointToScreen(point) - dragOrigin;
        ResizeBy(delta.X / dpi.DpiScaleX, delta.Y / dpi.DpiScaleY);
    }

    private void ResizeBy(double dx, double dy)
    {
        if (edge.X != 0)
        {
            Width = Math.Clamp(initialBounds.Width + edge.X * dx, MinWidth, SystemParameters.VirtualScreenWidth);
            if (edge.X < 0) Left = initialBounds.Right - Width;
        }
        if (edge.Y != 0)
        {
            SizeToContent = SizeToContent.Manual;
            Height = Math.Clamp(initialBounds.Height + edge.Y * dy, MinHeight, MaxHeight);
            if (edge.Y < 0) Top = initialBounds.Bottom - Height;
        }
    }

    private void EndResize(object sender, MouseButtonEventArgs e)
    {
        if (resizing) ReleaseMouseCapture();
    }

    private void FinishResize(object sender, MouseEventArgs e)
    {
        if (!resizing || IsMouseCaptured) return;
        resizing = false;
        settings.Width = (int)Math.Round(Width);
        settings.Left = Left;
        if (edge.Y != 0 && double.IsFinite(Height))
        {
            settings.Height = (int)Math.Round(Height);
            settings.Top = Top;
        }
        Save();
    }

    private void OpenMenu(object sender, MouseButtonEventArgs e) => menu.Show(Forms.Cursor.Position);
    private void Toggle() { if (IsVisible) Hide(); else Show(); }

    private void Save(bool reset = false)
    {
        if (reset)
        {
            reading.Clear();
            translator.Reset();
        }
        ApplyLayout();
        WriteSettings();
    }

    private void WriteSettings()
    {
        try { settings.Save(); }
        catch (Exception) { Notify("无法写入 setting.json，请检查目录权限"); }
    }

    private void Notify(string message) =>
        tray.ShowBalloonTip(3000, "实时字幕", message, Forms.ToolTipIcon.Warning);

    private static Item Add(Forms.ToolStripItemCollection items, string title, Action? click = null, bool check = false)
    {
        var item = new Item(title) { Checked = check };
        if (click != null) item.Click += (_, _) => click();
        items.Add(item);
        return item;
    }

    private void AddMode(string label, CaptionMode mode)
    {
        Add(menu.Items, label, () =>
        {
            if (settings.Mode == mode) return;
            bool wasOriginalOnly = settings.OriginalOnly;
            settings.Mode = mode;
            Save(reset: wasOriginalOnly != settings.OriginalOnly);
        }, settings.Mode == mode);
    }

    private void BuildMenu()
    {
        var root = menu.Items;
        Add(root, IsVisible ? "隐藏字幕" : "显示字幕", Toggle);
        Add(root, "贴靠任务栏", () => { settings.Left = settings.Top = null; Save(); }, settings.Top == null);
        root.Add(new Forms.ToolStripSeparator());
        AddMode("译文在上，原文在下", CaptionMode.TranslationFirst);
        AddMode("原文在上，译文在下", CaptionMode.OriginalFirst);
        AddMode("仅显示原文", CaptionMode.OriginalOnly);
        AddMode("仅显示译文", CaptionMode.TranslationOnly);
        root.Add(new Forms.ToolStripSeparator());
        var services = Add(root, "翻译服务  ·  " + settings.ApiName).DropDownItems;
        foreach (string name in TranslateAPI.TRANSLATE_FUNCTIONS.Keys)
            Add(services, name, () => SelectService(name, settings.ConfigIndices.GetValueOrDefault(name)), name == settings.ApiName);

        if (settings.Configs.TryGetValue(settings.ApiName, out var profiles) && profiles.Count > 1)
        {
            var group = Add(root, "接口配置").DropDownItems;
            foreach (int index in Enumerable.Range(0, profiles.Count))
                Add(group, $"配置 {index + 1}", () => SelectService(settings.ApiName, index),
                    index == settings.ConfigIndices[settings.ApiName]);
        }
        AddApiFields(root);
        AddTranslationTiming(root);
        var languages = Add(root, "目标语言  ·  " + settings.TargetLanguage).DropDownItems;
        foreach (var code in settings.Active.SupportedLanguages.Keys)
        {
            string label;
            try { label = CultureInfo.GetCultureInfo(code).DisplayName; }
            catch (CultureNotFoundException) { label = code; }
            Add(languages, label, () => { settings.TargetLanguage = code; Save(true); }, code == settings.TargetLanguage);
        }
        if (settings.Active is BaseLLMConfig)
            Add(root, "使用前两句上下文", () => { settings.ContextAware = !settings.ContextAware; Save(true); }, settings.ContextAware);

        Add(root, translator.SystemVisible ? "隐藏 Windows 实时字幕" : "显示 Windows 实时字幕 / 切换源语言", () =>
        {
            try { translator.ShowSystem(); }
            catch (Exception) { Notify("请按 Win + Ctrl + L 调整源语言"); }
        });
        root.Add(new Forms.ToolStripSeparator());
        FontMenu("译文字体", settings.TranslationFont, settings.FontSize,
            font => settings.TranslationFont = font, size => settings.FontSize = size);
        FontMenu("原文字体", settings.SourceFont, settings.SourceFontSize ?? 22,
            font => settings.SourceFont = font, size => settings.SourceFontSize = size);
        Add(root, "自动适应高度", () =>
        {
            settings.Height = settings.Height.HasValue ? null : (int)Math.Ceiling(ActualHeight);
            Save();
        }, !settings.Height.HasValue);
        Choices("字幕宽度", [560, 760, 960, 1200, 1440], settings.Width, x => settings.Width = x);
        Choices("背景不透明度", [20, 40, 60, 75, 90, 100], settings.Opacity, x => settings.Opacity = x, "%");
        root.Add(new Forms.ToolStripSeparator());
        Add(root, "退出", Close);
    }

    private void SelectService(string name, int index)
    {
        settings.Select(name, index);
        Save(true);
    }

    private void FontMenu(string label, string family, int size, Action<string> setFont, Action<int> setSize)
    {
        var group = Add(menu.Items, $"{label}  ·  {family}  {size}").DropDownItems;
        var fonts = new Forms.ToolStripComboBox
        {
            AutoSize = false, Width = 210, DropDownStyle = Forms.ComboBoxStyle.DropDownList,
            MaxDropDownItems = 14
        };
        fonts.Items.AddRange(FontNames.Value);
        fonts.SelectedItem = family;
        fonts.ComboBox.SelectionChangeCommitted += (_, _) =>
        {
            if (fonts.SelectedItem is string name) { setFont(name); Save(); }
        };
        group.Add(fonts);
        group.Add(new Forms.ToolStripSeparator());
        foreach (int value in new[] { 12, 14, 15, 16, 18, 20, 22, 24, 26, 28, 30, 32, 36, 42, 48 })
            Add(group, value.ToString(), () => { setSize(value); Save(); }, size == value);
    }

    private static readonly Lazy<string[]> FontNames = new(() => Fonts.SystemFontFamilies
        .Select(font => font.Source).OrderBy(name => name).ToArray());

    private void Choices(string label, int[] values, int selected, Action<int> set, string suffix = "")
    {
        var group = Add(menu.Items, label).DropDownItems;
        foreach (var value in values)
            Add(group, value + suffix, () => { set(value); Save(); }, value == selected);
    }

    private void AddTranslationTiming(Forms.ToolStripItemCollection root)
    {
        var items = Add(root, "翻译参数").DropDownItems;
        var table = new Forms.TableLayoutPanel
        {
            AutoSize = true, AutoSizeMode = Forms.AutoSizeMode.GrowAndShrink,
            ColumnCount = 2, Padding = new Forms.Padding(6, 3, 6, 3),
            BackColor = System.Drawing.SystemColors.Menu, Font = menu.Font
        };

        Forms.NumericUpDown Field(string title, int value, int step = 50, int min = 0, int max = 10000)
        {
            var number = new Forms.NumericUpDown
            {
                Minimum = min, Maximum = max, Increment = step, Value = value,
                Width = 90, TextAlign = Forms.HorizontalAlignment.Right
            };
            table.Controls.Add(new Forms.Label { Text = title, AutoSize = true, Anchor = Forms.AnchorStyles.Left });
            table.Controls.Add(number);
            return number;
        }

        var timing = settings.Timing;
        var final = Field("完整句等待（毫秒）", timing.FinalDelayMs);
        var partial = Field("未完成句等待（毫秒）", timing.PartialDelayMs);
        var preview = Field("连续讲话预译间隔（毫秒）", timing.PreviewIntervalMs, 100, 100, 60000);
        var reorder = Field("等待前句上限（毫秒）", timing.ReorderDelayMs);
        var retries = Field("临时失败重试（次）", timing.Retries, 1, 0, 5);
        items.Add(new Forms.ToolStripControlHost(table));
        items.Add(new Forms.ToolStripSeparator());
        Add(items, "保存并应用", () =>
        {
            settings.Timing = new TranslationTiming
            {
                FinalDelayMs = (int)final.Value,
                PartialDelayMs = (int)partial.Value,
                PreviewIntervalMs = (int)preview.Value,
                ReorderDelayMs = (int)reorder.Value,
                Retries = (int)retries.Value
            };
            Save();
        });
        Add(items, "恢复默认值", () =>
        {
            settings.Timing = new TranslationTiming();
            Save();
        });
    }

    private void AddApiFields(Forms.ToolStripItemCollection root)
    {
        var config = settings.Active;
        if (config.GetType() == typeof(TranslateAPIConfig)) return;
        var fields = Add(root, "API 设置").DropDownItems;
        var changes = new List<Action>();
        foreach (var (name, label) in new Dictionary<string, string>
        {
            ["ApiUrl"] = "接口地址", ["ModelName"] = "模型名称", ["ApiKey"] = "API Key",
            ["AppId"] = "App ID", ["AppKey"] = "App Key", ["AppSecret"] = "App Secret",
            ["SourceLanguage"] = "源语言代码"
        })
        {
            var property = config.GetType().GetProperty(name);
            if (property == null) continue;
            fields.Add(new Forms.ToolStripLabel(label));
            var box = new Forms.ToolStripTextBox { AutoSize = false, Width = 320 };
            box.TextBox.UseSystemPasswordChar = name is "ApiKey" or "AppSecret" or "AppKey";
            box.Text = (string?)property.GetValue(config) ?? "";
            fields.Add(box);
            changes.Add(() => property.SetValue(config, box.Text.Trim()));
        }
        Add(fields, "保存并应用", () =>
        {
            foreach (var change in changes) change();
            Save(true);
        });
    }
}
