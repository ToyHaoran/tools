using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;
using LiveCaptionsTranslator.apis;

namespace LiveCaptionsTranslator.models;

[JsonConverter(typeof(JsonStringEnumConverter<CaptionMode>))]
public enum CaptionMode { TranslationFirst, OriginalFirst, OriginalOnly, TranslationOnly }

public sealed record TranslationTiming
{
    public int FinalDelayMs { get; init; } = 0;
    public int PartialDelayMs { get; init; } = 600;
    public int PreviewIntervalMs { get; init; } = 2000;
    public int ReorderDelayMs { get; init; } = 350;
    public int Retries { get; init; } = 1;

    public TranslationTiming Validated() => this with
    {
        FinalDelayMs = Math.Clamp(FinalDelayMs, 0, 10000),
        PartialDelayMs = Math.Clamp(PartialDelayMs, 0, 10000),
        PreviewIntervalMs = Math.Clamp(PreviewIntervalMs, 100, 60000),
        ReorderDelayMs = Math.Clamp(ReorderDelayMs, 0, 10000),
        Retries = Math.Clamp(Retries, 0, 5)
    };
}

public sealed class Setting
{
    private static readonly string FileName = Path.Combine(AppContext.BaseDirectory, "setting.json");
    public string ApiName { get; set; } = "Google";
    public string TargetLanguage { get; set; } = "zh-CN";
    public string Prompt { get; set; } = "Translate the text between 🔤 into {0}. Output only the translation.";
    public bool ContextAware { get; set; }
    public TranslationTiming Timing { get; set; } = new();
    public CaptionMode Mode { get; set; }
    [JsonIgnore] public bool OriginalOnly => Mode == CaptionMode.OriginalOnly;
    public int FontSize { get; set; } = 26;
    public int? SourceFontSize { get; set; }
    public string TranslationFont { get; set; } = "Microsoft YaHei UI";
    public string SourceFont { get; set; } = "Segoe UI";
    public double TranslationShare { get; set; } = 0.5;
    public int? Height { get; set; }
    public int Width { get; set; } = 960;
    public int Opacity { get; set; } = 90;
    public double? Left { get; set; }
    public double? Top { get; set; }
    public Dictionary<string, List<JsonElement>> Configs { get; set; } = new();
    public Dictionary<string, int> ConfigIndices { get; set; } = new();

    [JsonIgnore] public TranslateAPIConfig Active { get; private set; } = new();
    public TranslateAPIConfig this[string name] => name == ApiName ? Active : throw new InvalidOperationException();

    public void Select(string name, int index)
    {
        var type = name switch
        {
            "Ollama" => typeof(OllamaConfig),
            "OpenAI" => typeof(OpenAIConfig),
            "OpenRouter" => typeof(OpenRouterConfig),
            "LMStudio" => typeof(LMStudioConfig),
            "DeepL" => typeof(DeepLConfig),
            "Youdao" => typeof(YoudaoConfig),
            "Baidu" => typeof(BaiduConfig),
            "MTranServer" => typeof(MTranServerConfig),
            "LibreTranslate" => typeof(LibreTranslateConfig),
            _ => typeof(TranslateAPIConfig)
        };
        if (!Configs.TryGetValue(name, out var list) || index < 0 || index >= list.Count)
            index = 0;
        Active = (TranslateAPIConfig)((list?.Count > 0 ? list[index].Deserialize(type) : null)
            ?? Activator.CreateInstance(type)!);
        ApiName = name;
        ConfigIndices[name] = index;
    }

    public static Setting Load()
    {
        var s = new Setting();
        if (File.Exists(FileName))
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(FileName));
            s = doc.RootElement.Deserialize<Setting>() ?? new();
            // Preserve the original-only preference from versions before display modes.
            if (!doc.RootElement.TryGetProperty(nameof(Mode), out _) &&
                doc.RootElement.TryGetProperty(nameof(OriginalOnly), out var legacy) &&
                legacy.ValueKind == JsonValueKind.True)
                s.Mode = CaptionMode.OriginalOnly;
        }
        if (!TranslateAPI.TRANSLATE_FUNCTIONS.ContainsKey(s.ApiName)) s.ApiName = "Google";
        s.Timing = s.Timing?.Validated() ?? new();
        s.SourceFontSize ??= (int)Math.Round(s.FontSize * 0.86);
        s.Select(s.ApiName, s.ConfigIndices.GetValueOrDefault(s.ApiName));
        return s;
    }

    public void Save()
    {
        var item = JsonSerializer.SerializeToElement(Active, Active.GetType());
        if (!Configs.TryGetValue(ApiName, out var list) || list.Count == 0)
            Configs[ApiName] = [item];
        else
            list[ConfigIndices[ApiName]] = item;
        File.WriteAllText(FileName + ".tmp", JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true }));
        File.Move(FileName + ".tmp", FileName, true);
    }
}
