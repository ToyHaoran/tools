using System.Text.Json.Serialization;

namespace LiveCaptionsTranslator.models
{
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
}
