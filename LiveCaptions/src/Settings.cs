using System.IO;
using System.Text.Json.Serialization;
using System.Text.Json;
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
            "Google2" => typeof(Google2Config),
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

public class TranslateAPIConfig
{
    [JsonIgnore]
    public virtual Dictionary<string, string> SupportedLanguages => new()
    {
        { "zh-CN", "zh-CN" },
        { "zh-TW", "zh-TW" },
        { "en-US", "en-US" },
        { "en-GB", "en-GB" },
        { "ja-JP", "ja-JP" },
        { "ko-KR", "ko-KR" },
        { "fr-FR", "fr-FR" },
        { "th-TH", "th-TH" },
        { "ru-RU", "ru-RU" },
        { "es-ES", "es-ES" },
        { "pt-BR", "pt-BR" },
        { "tr-TR", "tr-TR" },
        { "ar-SA", "ar-SA" },
    };

    public string ResolveLanguage(string language) => SupportedLanguages.GetValueOrDefault(language, language);

}

public sealed class Google2Config : TranslateAPIConfig
{
    public string ApiKey { get; set; } = "";
}

public class BaseLLMConfig : TranslateAPIConfig
{
    public class Message
    {
        public string role { get; set; } = "";
        public string content { get; set; } = "";
    }

    public string ModelName { get; set; } = "";
    public double Temperature { get; set; } = 1.0;
}

public class OllamaConfig : BaseLLMConfig
{
    public class Response
    {
        public Message message { get; set; } = new();
    }

    public int Keep_alive { get; set; } = 600;
    public string ApiUrl { get; set; } = "http://localhost:11434";
}

public class OpenAIConfig : BaseLLMConfig
{

    public string ApiKey { get; set; } = "";
    public string ApiUrl { get; set; } = "";
}

public class OpenRouterConfig : BaseLLMConfig
{
    public string ApiKey { get; set; } = "";
}

public class LMStudioConfig : BaseLLMConfig
{

    public string ApiUrl { get; set; } = "http://localhost:1234/api/v1";
}

public class DeepLConfig : TranslateAPIConfig
{
    [JsonIgnore]
    public override Dictionary<string, string> SupportedLanguages => new()
    {
        { "zh-CN", "ZH-HANS" },
        { "zh-TW", "ZH-HANT" },
        { "en-US", "EN-US" },
        { "en-GB", "EN-GB" },
        { "ja-JP", "JA" },
        { "ko-KR", "KO" },
        { "fr-FR", "FR" },
        { "th-TH", "TH" },
        { "ru-RU", "RU" },
        { "es-ES", "ES" },
        { "pt-BR", "PT-BR" },
        { "tr-TR", "TR" },
        { "ar-SA", "AR" },
    };

    public string ApiKey { get; set; } = "";
    public string ApiUrl { get; set; } = "https://api.deepl.com/v2/translate";
}
public class YoudaoConfig : TranslateAPIConfig
{
    public class TranslationResult
    {
        public string errorCode { get; set; } = "";
        public List<string> translation { get; set; } = [];
    }

    [JsonIgnore]
    public override Dictionary<string, string> SupportedLanguages => new()
    {
        { "zh-CN", "zh-CHS" },
        { "zh-TW", "zh-CHT" },
        { "en-US", "en" },
        { "en-GB", "en" },
        { "ja-JP", "ja" },
        { "ko-KR", "ko" },
        { "fr-FR", "fr" },
        { "th-TH", "th" },
        { "ru-RU", "ru" },
        { "es-ES", "es" },
        { "pt-BR", "pt" },
        { "tr-TR", "tr" },
        { "ar-SA", "ar" },
    };

    public string AppKey { get; set; } = "";

    public string AppSecret { get; set; } = "";

    public string ApiUrl { get; set; } = "https://openapi.youdao.com/api";
}

public class MTranServerConfig : TranslateAPIConfig
{
    [JsonIgnore]
    public override Dictionary<string, string> SupportedLanguages => new()
    {
        { "zh-CN", "zh" },
        { "zh-TW", "zh" },
        { "en-US", "en" },
        { "en-GB", "en" },
        { "ja-JP", "ja" },
        { "ko-KR", "ko" },
        { "fr-FR", "fr" },
        { "th-TH", "th" },
        { "ru-RU", "ru" },
        { "es-ES", "es" },
        { "pt-BR", "pt" },
        { "tr-TR", "tr" },
        { "ar-SA", "ar" },
    };

    public string ApiKey { get; set; } = "";
    public string ApiUrl { get; set; } = "http://localhost:8989/translate";

    public string SourceLanguage { get; set; } = "en";

    public class Response
    {
        public string result { get; set; } = "";
    }
}

public class BaiduConfig : TranslateAPIConfig
{
    public class TransResult
    {
        public string dst { get; set; } = "";
    }

    public class TranslationResult
    {
        public string? error_code { get; set; }
        public List<TransResult> trans_result { get; set; } = [];
    }

    [JsonIgnore]
    public override Dictionary<string, string> SupportedLanguages => new()
    {
        { "zh-CN", "zh" },
        { "zh-TW", "cht" },
        { "en-US", "en" },
        { "en-GB", "en" },
        { "ja-JP", "jp" },
        { "ko-KR", "kor" },
        { "fr-FR", "fra" },
        { "th-TH", "th" },
        { "ru-RU", "ru" },
        { "es-ES", "spa" },
        { "pt-BR", "pt" },
        { "tr-TR", "tr" },
        { "ar-SA", "ara" },
    };

    public string AppId { get; set; } = "";

    public string AppSecret { get; set; } = "";

    public string ApiUrl { get; set; } = "https://fanyi-api.baidu.com/api/trans/vip/translate";
}

public class LibreTranslateConfig : TranslateAPIConfig
{
    [JsonIgnore]
    public override Dictionary<string, string> SupportedLanguages => new()
    {
        { "zh-CN", "zh" },
        { "zh-TW", "zh" },
        { "en-US", "en" },
        { "en-GB", "en" },
        { "ja-JP", "ja" },
        { "ko-KR", "ko" },
        { "fr-FR", "fr" },
        { "th-TH", "th" },
        { "ru-RU", "ru" },
        { "es-ES", "es" },
        { "pt-BR", "pt" },
        { "tr-TR", "tr" },
        { "ar-SA", "ar" },
    };

    public string ApiKey { get; set; } = "";
    public string ApiUrl { get; set; } = "http://localhost:5000/translate";

    public class Response
    {
        public string translatedText { get; set; } = "";
    }
}

// Reasoning/thinking for all LLMs is disabled or minimal to reduce response time.

public class BaseLLMRequestData(string model, List<BaseLLMConfig.Message> messages, double temperature)
{
    public string model { get; set; } = model;
    public List<BaseLLMConfig.Message> messages { get; set; } = messages;
    public double temperature { get; set; } = temperature;

    public int max_tokens { get; set; } = 512;
    public bool stream { get; set; } = false;
    public int keep_alive { get; set; } = 600;
}

public class IntegratedLLMRequestData(string model, List<BaseLLMConfig.Message> messages, double temperature)
    : BaseLLMRequestData(model, messages, temperature)
{
    // Some platforms do not return 400/422 errors; instead, they automatically ignore incorrect parameters.
    // This request data is used for these platforms to ensure that model thinking is disabled.

    public class Reasoning
    {
        public bool exclude { get; set; } = true;
        public bool enabled { get; set; } = false;
        public string effort { get; set; } = "low";
    }
    public class Thinking
    {
        public string type { get; set; } = "disabled";
    }

    public bool think { get; set; } = false;
    public bool enable_thinking { get; set; } = false;
    public string reasoning_effort { get; set; } = "low";
    public Reasoning reasoning { get; set; } = new();
    public Thinking thinking { get; set; } = new();
}

public class OllamaRequestData(string model, List<BaseLLMConfig.Message> messages, double temperature)
    : BaseLLMRequestData(model, messages, temperature)
{
    public bool think { get; set; } = false;
}

public class OpenRouterRequestData(string model, List<BaseLLMConfig.Message> messages, double temperature)
    : BaseLLMRequestData(model, messages, temperature)
{
    public class Reasoning
    {
        public bool exclude { get; set; } = true;
        public bool enabled { get; set; } = false;
    }
    public Reasoning reasoning { get; set; } = new();
}

public class AnthropicRequestData(string model, List<BaseLLMConfig.Message> messages, double temperature)
    : BaseLLMRequestData(model, messages, temperature)
{
    // Supported Platform: Anthropic, Zhipu (BigModel)
    public class Thinking
    {
        public string type { get; set; } = "disabled";
    }
    public Thinking thinking { get; set; } = new();
}

public class AliyunRequestData(string model, List<BaseLLMConfig.Message> messages, double temperature)
    : BaseLLMRequestData(model, messages, temperature)
{
    // Supported Platform: Aliyun (Bailian), Silicon Flow
    public bool enable_thinking { get; set; } = false;
}

public class OpenAIRequestData(string model, List<BaseLLMConfig.Message> messages, double temperature)
    : BaseLLMRequestData(model, messages, temperature)
{
    // Supported Platform: OpenAI, Silicon Flow (For reasoning models)
    public class Reasoning
    {
        public string effort { get; set; } = "low";
    }
    public Reasoning reasoning { get; set; } = new();
}

public class XAIRequestData(string model, List<BaseLLMConfig.Message> messages, double temperature)
    : BaseLLMRequestData(model, messages, temperature)
{
    // Supported Platform: xAI (Grok)
    public string reasoning_effort { get; set; } = "low";
}
