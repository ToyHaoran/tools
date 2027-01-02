using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Windows.Automation;
using LiveCaptionsTranslator.apis;
using LiveCaptionsTranslator.models;

namespace LiveCaptionsTranslator;

internal sealed class Translator : IDisposable
{
    public static Setting Setting { get; } = Setting.Load();
    private sealed class Sentence(string source)
    {
        public string Source = source;
        public long Changed = Environment.TickCount64;
        public long PreviewStart = Environment.TickCount64;
        public string Translation = "";
        public bool Muted = Setting.OriginalOnly;
        public bool Published, Failed;
        public CancellationTokenSource? Request;
    }

    private static readonly List<Sentence> buffer = [];
    private static readonly AsyncLocal<Sentence?> translating = new();
    public static IEnumerable<(string Source, string Translation)> Context => Setting.ContextAware
        ? buffer.TakeWhile(x => x != (translating.Value ?? buffer.LastOrDefault()))
            .Where(x => !x.Failed && x.Translation.Length > 0).TakeLast(2).Select(x => (x.Source, x.Translation))
        : [];

    private readonly CaptionStream stream = new();
    private readonly SemaphoreSlim slots = new(3);
    private readonly LiveCaptionsHandler captions = new();
    private readonly CancellationTokenSource stop = new();
    private string previous = "", current = "";
    public bool HasSource => buffer.Count != 0;
    public void SaveTranscript() => stream.SaveTranscript();
    public bool SystemVisible => captions.Visible;
    public void ShowSystem() => captions.Show(!captions.Visible);

    public event Action<string, string, string>? Display;
    private void RefreshSource()
    {
        string source = buffer.Count == 0 ? "等待语音…" : string.Join(" ", buffer.Select(x => x.Source));
        Display?.Invoke(source, previous, current);
    }

    private void PublishReady(bool allowGaps = false)
    {
        // Prefer ordered results, but do not stall live captions on one slow request.
        var lines = buffer.Where(x => !x.Muted);
        var ready = (allowGaps ? lines.Where(x => x.Translation.Length > 0)
                               : lines.TakeWhile(x => x.Translation.Length > 0)).ToArray();
        if (ready.Length == 0 || ready.All(x => x.Published)) return;
        if (!allowGaps && buffer.Any(x => x.Published && !ready.Contains(x))) return;
        foreach (var line in ready) line.Published = true;
        previous = string.Join(" ", ready.SkipLast(1).Select(x => x.Translation));
        current = ready[^1].Translation;
        RefreshSource();
    }

    public void Reset()
    {
        previous = current = "";
        foreach (var line in buffer)
        {
            line.Request?.Cancel();
            // A settings change should not enqueue a replay of the entire transcript.
            line.Muted |= Setting.OriginalOnly || line != buffer[^1];
            line.Translation = "";
            line.Published = line.Failed = false;
            if (!line.Muted)
            {
                line.PreviewStart = line.Changed = Environment.TickCount64;
                _ = TranslateAsync(line, !IsComplete(line.Source));
            }
        }
        RefreshSource();
    }

    public async Task RunAsync()
    {
        var token = stop.Token;
        try
        {
            while (!token.IsCancellationRequested)
            {
                try
                {
                    var raw = await captions.ReadAsync(token);
                    if (raw == null && buffer.Count == 0)
                    {
                        Display?.Invoke("请在 Windows 实时字幕中完成语言包设置", "", "");
                        await Task.Delay(800, token);
                        continue;
                    }
                    if (!string.IsNullOrWhiteSpace(raw)) Update(raw);
                    else if (buffer.Count == 0) Display?.Invoke("等待语音…", "", "");
                }
                catch (Exception) when (!token.IsCancellationRequested)
                {
                    captions.Reset();
                    if (buffer.Count == 0) Display?.Invoke("正在重新连接 Windows 实时字幕…", "", "");
                    await Task.Delay(2000, token);
                }
                await Task.Delay(100, token);
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { }
    }

    private static bool IsComplete(string source)
    {
        int end = source.Length - 1;
        while (end >= 0 && source[end] is '"' or '”' or '’' or ')' or '）') end--;
        return end >= 0 && CaptionStream.EndMarks.Contains(source[end]);
    }

    private void Update(string raw)
    {
        var parts = stream.Read(raw);
        if (parts == null) return;

        // A revision gets its own debounce timer. Unchanged sentences keep theirs.
        var old = buffer.ToList();
        var scheduled = new List<(Sentence Line, bool Partial)>();
        buffer.Clear();
        for (int i = 0; i < parts.Length; i++)
        {
            string part = parts[i];
            int index = old.FindIndex(x => x.Source == part);
            if (index >= 0)
            {
                buffer.Add(old[index]);
                old.RemoveAt(index);
                continue;
            }

            bool partial = i == parts.Length - 1 && !IsComplete(part);
            if (partial && old.Count == 1 && !old[0].Muted && !Setting.OriginalOnly &&
                !IsComplete(old[0].Source) &&
                part.StartsWith(old[0].Source, StringComparison.Ordinal))
            {
                // Keep the preview deadline while words are appended. A correction
                // or final punctuation instead invalidates the old request.
                var growing = old[0];
                old.Clear();
                buffer.Add(growing);
                growing.Source = part;
                long now = Environment.TickCount64;
                if (now - growing.Changed >= Setting.Timing.PartialDelayMs) growing.PreviewStart = now;
                growing.Changed = now;
                if (growing.Request == null) scheduled.Add((growing, true));
                continue;
            }

            var line = new Sentence(part);
            buffer.Add(line);
            if (!line.Muted) scheduled.Add((line, partial));
        }
        foreach (var removed in old) removed.Request?.Cancel();
        RefreshSource();
        if (!Setting.OriginalOnly) PublishReady();
        foreach (var (line, partial) in scheduled) _ = TranslateAsync(line, partial);
    }

    private async Task TranslateAsync(Sentence sentence, bool partial = false)
    {
        using var pending = CancellationTokenSource.CreateLinkedTokenSource(stop.Token);
        sentence.Request = pending;
        string submitted = sentence.Source;
        try
        {
            if (partial)
            {
                while (true)
                {
                    long due = Math.Min(sentence.PreviewStart + Setting.Timing.PreviewIntervalMs,
                        sentence.Changed + Setting.Timing.PartialDelayMs);
                    long wait = due - Environment.TickCount64;
                    if (wait <= 0) break;
                    await Task.Delay((int)wait, pending.Token);
                }
            }
            else if (Setting.Timing.FinalDelayMs > 0)
                await Task.Delay(Setting.Timing.FinalDelayMs, pending.Token);
            await slots.WaitAsync(pending.Token);
            try
            {
                pending.Token.ThrowIfCancellationRequested();
                if (Setting.OriginalOnly || sentence.Muted) return;
                translating.Value = sentence;
                submitted = sentence.Source;
                sentence.PreviewStart = Environment.TickCount64;
                string output = await TranslateAPI.RequestAsync(submitted, pending.Token);
                pending.Token.ThrowIfCancellationRequested();
                sentence.Failed = false;
                sentence.Translation = output;
            }
            finally { slots.Release(); }
        }
        catch (OperationCanceledException) when (pending.IsCancellationRequested) { return; }
        catch (Exception ex)
        {
            if (pending.IsCancellationRequested) return;
            sentence.Failed = true;
            sentence.Translation = ex switch
            {
                OperationCanceledException => "〔翻译超时〕",
                InvalidOperationException when Setting.Active is Google2Config google && string.IsNullOrWhiteSpace(google.ApiKey)
                    => "〔请在 API 设置中填写 Google2 API Key〕",
                HttpRequestException { StatusCode: System.Net.HttpStatusCode.TooManyRequests } => "〔接口限流〕",
                HttpRequestException { StatusCode: { } code } => $"〔翻译接口 HTTP {(int)code}〕",
                HttpRequestException => "〔网络连接失败〕",
                InvalidDataException => "〔接口未返回译文〕",
                JsonException => "〔接口响应异常〕",
                _ => "〔翻译失败〕"
            };
        }
        finally
        {
            if (sentence.Request == pending) sentence.Request = null;
        }
        if (Setting.OriginalOnly || pending.IsCancellationRequested) return;
        if (sentence.Source != submitted)
        {
            _ = TranslateAsync(sentence, true);
            if (sentence.Failed) return;
        }
        sentence.Published = false;
        PublishReady();
        if (!sentence.Published)
        {
            await Task.Delay(Setting.Timing.ReorderDelayMs);
            if (!Setting.OriginalOnly && !sentence.Published && buffer.Contains(sentence)
                && sentence.Translation.Length > 0) PublishReady(allowGaps: true);
        }
    }

    public void Dispose()
    {
        stop.Cancel();
        buffer.Clear();
        captions.Dispose();
        stop.Dispose();
    }
}

// Windows supplies a rolling, revisable snapshot, not a stream of individual sentences.
internal sealed class CaptionStream
{
    internal static readonly char[] EndMarks = ".?!。？！".ToCharArray();
    private readonly StringBuilder transcript = new();
    private string snapshot = "";
    private static readonly Regex boundaries = new(
        @"(?:[。！？!?]+|(?<!\d)\.+(?!\w)|(?<=\d)\.+(?!\d))[""”’）)]*|\n",
        RegexOptions.Compiled);

    public string[]? Read(string raw)
    {
        var next = Regex.Replace(raw, @"\s+", " ").Trim();
        if (next.Length == 0 || snapshot == next) return null;
        if (snapshot.Length != 0)
        {
            int start = FindStart(snapshot, next);
            if (start < 0)
            {
                // A fresh, disjoint block must not overwrite an unfinished sentence.
                transcript.Append(snapshot).Append('\n');
            }
            else if (start > 0)
                transcript.Append(snapshot, 0, start);
        }
        snapshot = next;
        // Limit display and translation work without trimming the session transcript.
        int length = Math.Min(transcript.Length, 16384);
        string prefix = transcript.ToString(transcript.Length - length, length);
        return Split(prefix + snapshot).TakeLast(64).ToArray();
    }

    public void SaveTranscript()
    {
        if (snapshot.Length == 0) return;
        string stamp = DateTime.Now.ToString("yyyyMMddHHmmss", System.Globalization.CultureInfo.InvariantCulture);
        for (int i = 0; ; i++)
        {
            string name = i == 0 ? $"{stamp}.log" : $"{stamp}_{i}.log";
            string path = Path.Combine(AppContext.BaseDirectory, name);
            FileStream file;
            try { file = new FileStream(path, FileMode.CreateNew, FileAccess.Write); }
            catch (IOException) when (File.Exists(path)) { continue; }

            using var writer = new StreamWriter(file);
            foreach (string line in Split(transcript.ToString() + snapshot))
                writer.WriteLine(line);
            return;
        }
    }

    private static int FindStart(string old, string next)
    {
        if (next.StartsWith(old, StringComparison.Ordinal) || old.StartsWith(next, StringComparison.Ordinal))
            return 0;

        // Similar short sentences can be consecutive, even when the old block vanished.
        if (CaptionStream.EndMarks.Contains(old[^1]) && old.IndexOfAny(CaptionStream.EndMarks) == old.Length - 1)
        {
            string stem = old[..^1];
            if (stem.Length > 0 && next.StartsWith(stem, StringComparison.OrdinalIgnoreCase)) return 0;
            if (CaptionStream.EndMarks.Contains(next[^1])) return -1;
        }

        // Match the start of the new viewport even if its last words were corrected.
        int longest = 0, position = -1;
        for (int i = old.IndexOf(next[0]); i >= 0; i = old.IndexOf(next[0], i + 1))
        {
            int n = 0;
            while (n < next.Length && i + n < old.Length && old[i + n] == next[n]) n++;
            if (n > longest && (n >= 8 || (i + n == old.Length && n >= 2) ||
                (i == 0 && (n >= 3 || !CaptionStream.EndMarks.Contains(old[^1])))))
            {
                longest = n;
                position = i;
            }
            if (n == next.Length || n == old.Length - i && n >= 8) break;
        }
        return position;
    }

    private static IEnumerable<string> Split(string text)
    {
        int offset = 0;
        foreach (int end in boundaries.Matches(text).Select(m => m.Index + m.Length).Append(text.Length))
        {
            string part = text[offset..end].Trim();
            offset = end;
            while (part.Length > 220)
            {
                int cut = part.LastIndexOf(' ', 219);
                if (cut < 100) cut = char.IsLowSurrogate(part[220]) ? 219 : 220;
                yield return part[..cut];
                part = part[cut..].TrimStart();
            }
            if (part.Length > 0) yield return part;
        }
    }
}

internal sealed class LiveCaptionsHandler : IDisposable
{
    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(nint hwnd, nint after, int x, int y, int width, int height, uint flags);
    [StructLayout(LayoutKind.Sequential)]
    private struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")]
    private static extern bool GetWindowRect(nint hwnd, out Rect rect);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern nint FindWindow(string className, string? title);

    private static nint Find() => FindWindow("LiveCaptionsDesktopWindow", null);
    private AutomationElement? text;
    private Process? started;
    private nint handle, moved;
    private int left, top;
    public bool Visible { get; private set; }

    // Keep the UI Automation provider active. Minimizing can invalidate CaptionsTextBlock.
    public void Show(bool visible)
    {
        Visible = visible;
        if (handle == 0 || handle != Find()) return;
        const uint keepSizeOrderAndFocus = 0x0015;
        if (visible && moved == handle)
        {
            SetWindowPos(handle, 0, left, top, 0, 0, keepSizeOrderAndFocus);
            moved = 0;
        }
        else if (!visible && moved != handle && GetWindowRect(handle, out var rect))
        {
            left = rect.Left == -30000 ? 100 : rect.Left;
            top = rect.Top == -30000 ? 100 : rect.Top;
            if (SetWindowPos(handle, 0, -30000, -30000, 0, 0, keepSizeOrderAndFocus))
                moved = handle;
        }
    }

    public async Task<string?> ReadAsync(CancellationToken token)
    {
        var current = Find();
        if (current == 0)
        {
            if (started == null || started.HasExited)
            {
                started?.Dispose();
                started = Process.Start(new ProcessStartInfo("LiveCaptions.exe") { UseShellExecute = true });
            }
            for (int i = 0; i < 80 && current == 0; i++)
            {
                await Task.Delay(150, token);
                current = Find();
            }
            if (current == 0) throw new InvalidOperationException("无法打开 Windows 实时字幕");
        }
        if (handle != current)
        {
            handle = current;
            text = null;
        }
        var cached = text;
        var result = await Task.Run(() =>
        {
            var element = cached ?? AutomationElement.FromHandle(current).FindFirst(TreeScope.Descendants,
                new PropertyCondition(AutomationElement.AutomationIdProperty, "CaptionsTextBlock"));
            return (element, value: element?.Current.Name);
        }, token);
        token.ThrowIfCancellationRequested();
        text = result.element;
        if (text != null && !Visible && moved != handle) Show(false);
        return result.value;
    }

    public void Reset() => text = null;

    public void Dispose()
    {
        Show(true);
        try
        {
            if (started is { HasExited: false }) started.CloseMainWindow();
        }
        catch (InvalidOperationException) { }
        finally { started?.Dispose(); }
    }
}
