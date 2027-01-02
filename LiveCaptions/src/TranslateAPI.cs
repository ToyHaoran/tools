using System.IO;
using System.Net.Http;
using System.Net;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Text;
using LiveCaptionsTranslator.models;

namespace LiveCaptionsTranslator.apis;

public static partial class TranslateAPI
{
    [GeneratedRegex(@"^(https?:\/\/)")]
    private static partial Regex HttpPrefix();

    [GeneratedRegex(@"\/{2,}")]
    private static partial Regex MultipleSlashes();

    [GeneratedRegex(@"<think>.*?<\/think>")]
    private static partial Regex ModelThinking();

    private static string NormalizeUrl(string url)
    {
        var protocolMatch = HttpPrefix().Match(url);
        string protocol = protocolMatch.Success ? protocolMatch.Value : "";

        string rest = url.Substring(protocol.Length);
        rest = MultipleSlashes().Replace(rest, "/");
        rest = rest.TrimEnd('/');

        return protocol + rest;
    }

    public static readonly Dictionary<string, Func<string, CancellationToken, Task<string>>>
        TRANSLATE_FUNCTIONS = new()
    {
        { "Google", Google },
        { "Google2", Google2 },
        { "Ollama", Ollama },
        { "OpenAI", OpenAI },
        { "LMStudio", LMStudio },
        { "DeepL", DeepL },
        { "OpenRouter", OpenRouter },
        { "Youdao", Youdao },
        { "MTranServer", MTranServer },
        { "Baidu", Baidu },
        { "LibreTranslate", LibreTranslate },
    };
    internal static async Task<string> RequestAsync(string text, CancellationToken token)
    {
        var settings = Translator.Setting;
        var translate = TRANSLATE_FUNCTIONS[settings.ApiName];
        int retries = settings.Timing.Retries;
        for (int attempt = 0; ; attempt++)
        {
            if (attempt > 0) await Task.Delay(180, token);
            token.ThrowIfCancellationRequested();
            if (settings.OriginalOnly) throw new OperationCanceledException(token);
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
            if (settings.ApiName == "Google") timeout.CancelAfter(attempt == 0 ? 2500 : 3500);
            try
            {
                string output = (await translate(text, timeout.Token)).Replace("🔤", "").Trim();
                token.ThrowIfCancellationRequested();
                if (output.Length == 0) throw new InvalidDataException();
                if (output.StartsWith("[ERROR]")) throw new InvalidOperationException();
                return output;
            }
            catch (Exception ex) when (attempt < retries && !token.IsCancellationRequested && IsTransient(ex)) { }
        }
    }

    private static bool IsTransient(Exception error) => error switch
    {
        HttpRequestException http => http.StatusCode is null or HttpStatusCode.RequestTimeout
            || (int)http.StatusCode >= 500,
        OperationCanceledException or InvalidDataException => true,
        JsonException => Translator.Setting.ApiName == "Google",
        _ => false
    };
    public static string Prompt => Translator.Setting.Prompt;

    private static readonly HttpClient client = new HttpClient()
    {
        Timeout = TimeSpan.FromSeconds(8)
    };
    private static int openai_fallback_index = 0;

    private static List<BaseLLMConfig.Message> BuildMessages(string text, string language)
    {
        var messages = new List<BaseLLMConfig.Message>
        {
            new() { role = "system", content = string.Format(Prompt, language) }
        };
        foreach (var (source, translation) in Translator.Context)
        {
            messages.Add(new() { role = "user", content = $"🔤 {source} 🔤" });
            messages.Add(new() { role = "assistant", content = translation });
        }
        messages.Add(new() { role = "user", content = $"🔤 {text} 🔤" });
        return messages;
    }

    private static StringContent JsonBody(object data) =>
        new(JsonSerializer.Serialize(data, data.GetType()), Encoding.UTF8, "application/json");

    private static async Task<HttpResponseMessage> PostAsync(
        string url, HttpContent content, CancellationToken token, string? authorization = null)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, url) { Content = content };
        if (authorization != null)
            request.Headers.Add("Authorization", authorization);
        return await client.SendAsync(request, token);
    }

    private static async Task<string> ReadChatCompletion(HttpResponseMessage response)
    {
        using var doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        var message = doc.RootElement.GetProperty("choices")[0].GetProperty("message");
        return ModelThinking().Replace(message.GetProperty("content").GetString() ?? "", "");
    }

    public static async Task<string> OpenAI(string text, CancellationToken token = default)
    {
        var config = (OpenAIConfig)Translator.Setting["OpenAI"];
        string language = config.ResolveLanguage(Translator.Setting.TargetLanguage);

        var messages = BuildMessages(text, language);

        var url = NormalizeUrl(config.ApiUrl);
        var index = openai_fallback_index;
        while (true)
        {
            var data = LLMRequestDataFactory.Create(index, config.ModelName, messages, config.Temperature);
            var content = JsonBody(data);
            using var response = await PostAsync(url, content, token, $"Bearer {config.ApiKey}");
            if (response.IsSuccessStatusCode)
            {
                openai_fallback_index = index;
                return await ReadChatCompletion(response);
            }

            if (response.StatusCode is not (HttpStatusCode.BadRequest or HttpStatusCode.UnprocessableEntity))
                throw new HttpRequestException(null, null, response.StatusCode);

            if (++index >= LLMRequestDataFactory.FallbackCount)
            {
                openai_fallback_index = 0;
                throw new HttpRequestException(null, null, response.StatusCode);
            }
            await Task.Delay(15, token);
        }
    }

    public static async Task<string> Ollama(string text, CancellationToken token = default)
    {
        var config = (OllamaConfig)Translator.Setting["Ollama"];
        string language = config.ResolveLanguage(Translator.Setting.TargetLanguage);
        string apiUrl = NormalizeUrl(config.ApiUrl + "/api/chat");

        var messages = BuildMessages(text, language);

        var requestData = new OllamaRequestData(config.ModelName, messages, config.Temperature);
        requestData.keep_alive = config.Keep_alive;
        var content = JsonBody(requestData);

        using var response = await PostAsync(apiUrl, content, token);

        if (response.IsSuccessStatusCode)
        {
            string responseString = await response.Content.ReadAsStringAsync();
            var responseObj = JsonSerializer.Deserialize<OllamaConfig.Response>(responseString) ?? throw new JsonException();
            var output = responseObj.message.content;
            return ModelThinking().Replace(output, "");
        }
        else
            throw new HttpRequestException(null, null, response.StatusCode);
    }

    public static async Task<string> LMStudio(string text, CancellationToken token = default)
    {
        var config = (LMStudioConfig)Translator.Setting["LMStudio"];
        string language = config.ResolveLanguage(Translator.Setting.TargetLanguage);
        string apiUrl = NormalizeUrl(config.ApiUrl) + "/chat";

        string systemPrompt = string.Format(Prompt, language);

        var lines = Translator.Context.Select(pair => $"🔤 {pair.Source} 🔤 → {pair.Translation}");
        var input = string.Join("\n", lines.Append($"🔤 {text} 🔤"));

        var requestData = new
        {
            model = config.ModelName,
            system_prompt = systemPrompt,
            input = input,
            temperature = config.Temperature
        };

        var content = JsonBody(requestData);

        using var response = await PostAsync(apiUrl, content, token);

        if (response.IsSuccessStatusCode)
        {
            string responseString = await response.Content.ReadAsStringAsync();
            using var doc = JsonDocument.Parse(responseString);
            var root = doc.RootElement;

            // LMStudio native /api/v1/chat response:
            // { "output": [ { "type": "message", "content": "..." }, ... ] }
            if (root.TryGetProperty("output", out var outputArray) &&
                outputArray.ValueKind == JsonValueKind.Array)
            {
                foreach (var item in outputArray.EnumerateArray())
                {
                    if (item.TryGetProperty("type", out var typeProp) &&
                        typeProp.GetString() == "message" &&
                        item.TryGetProperty("content", out var contentProp))
                    {
                        return ModelThinking().Replace(contentProp.GetString() ?? "", "");
                    }
                }
            }

            return "[ERROR] Translation Failed: Unexpected response format";
        }
        else
        {
            throw new HttpRequestException(null, null, response.StatusCode);
        }
    }

    public static async Task<string> OpenRouter(string text, CancellationToken token = default)
    {
        var config = (OpenRouterConfig)Translator.Setting["OpenRouter"];
        string language = config.ResolveLanguage(Translator.Setting.TargetLanguage);
        string apiUrl = "https://openrouter.ai/api/v1/chat/completions";

        var messages = BuildMessages(text, language);

        var requestData = new OpenRouterRequestData(config.ModelName, messages, config.Temperature);

        var content = JsonBody(requestData);

        using var response = await PostAsync(apiUrl, content, token, $"Bearer {config.ApiKey}");

        return response.IsSuccessStatusCode
            ? await ReadChatCompletion(response)
            : throw new HttpRequestException(null, null, response.StatusCode);
    }

    public static async Task<string> Google(string text, CancellationToken token = default)
    {
        string language = Uri.EscapeDataString(Translator.Setting.TargetLanguage);
        var url = $"https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl={language}&q={Uri.EscapeDataString(text)}";
        using var response = await client.GetAsync(url, token);
        response.EnsureSuccessStatusCode();
        using var doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync(token));
        if (doc.RootElement.ValueKind != JsonValueKind.Array) throw new JsonException();
        var pieces = new List<string>();
        foreach (var row in doc.RootElement.EnumerateArray())
        {
            var value = row.ValueKind == JsonValueKind.Array && row.GetArrayLength() > 0 ? row[0] : row;
            if (value.ValueKind == JsonValueKind.String && !string.IsNullOrWhiteSpace(value.GetString()))
                pieces.Add(value.GetString()!);
        }
        return string.Join(" ", pieces);
    }

    public static async Task<string> Google2(string text, CancellationToken token = default)
    {
        var config = (Google2Config)Translator.Setting["Google2"];
        if (string.IsNullOrWhiteSpace(config.ApiKey)) throw new InvalidOperationException();
        string apiKey = Uri.EscapeDataString(config.ApiKey);
        var language = Translator.Setting.TargetLanguage;
        string strategy = "2";

        string encodedText = Uri.EscapeDataString(text);
        string url = $"https://dictionaryextension-pa.googleapis.com/v1/dictionaryExtensionData?" +
                     $"language={language}&" +
                     $"key={apiKey}&" +
                     $"term={encodedText}&" +
                     $"strategy={strategy}";

        using var request = new HttpRequestMessage(HttpMethod.Get, url);
        request.Headers.Add("x-referer", "chrome-extension://mgijmajocgfcbeboacabfgobmjgjcoja");

        using var response = await client.SendAsync(request, token);

        if (response.IsSuccessStatusCode)
        {
            string responseBody = await response.Content.ReadAsStringAsync();

            using var jsonDoc = JsonDocument.Parse(responseBody);
            var root = jsonDoc.RootElement;

            if (root.TryGetProperty("translateResponse", out JsonElement translateResponse))
            {
                return translateResponse.GetProperty("translateText").GetString() ?? "";
            }
            else
                return "[ERROR] Translation Failed: Unexpected API response format";
        }
        else
            throw new HttpRequestException(null, null, response.StatusCode);
    }

    public static async Task<string> DeepL(string text, CancellationToken token = default)
    {
        var config = (DeepLConfig)Translator.Setting["DeepL"];
        string language = config.ResolveLanguage(Translator.Setting.TargetLanguage);
        string apiUrl = NormalizeUrl(config.ApiUrl);

        var requestData = new
        {
            text = new[] { text },
            target_lang = language
        };

        var content = JsonBody(requestData);

        using var response = await PostAsync(apiUrl, content, token, $"DeepL-Auth-Key {config.ApiKey}");

        if (response.IsSuccessStatusCode)
        {
            string responseString = await response.Content.ReadAsStringAsync();
            using var doc = JsonDocument.Parse(responseString);

            if (doc.RootElement.TryGetProperty("translations", out var translations) &&
                translations.ValueKind == JsonValueKind.Array && translations.GetArrayLength() > 0)
            {
                return translations[0].GetProperty("text").GetString() ?? "";
            }
            return "[ERROR] Translation Failed: No valid feedback";
        }
        else
            throw new HttpRequestException(null, null, response.StatusCode);
    }

    public static async Task<string> Youdao(string text, CancellationToken token = default)
    {
        var config = (YoudaoConfig)Translator.Setting["Youdao"];
        string language = config.ResolveLanguage(Translator.Setting.TargetLanguage);

        string salt = DateTime.Now.Millisecond.ToString();
        string sign = BitConverter.ToString(
            MD5.Create().ComputeHash(
                Encoding.UTF8.GetBytes($"{config.AppKey}{text}{salt}{config.AppSecret}"))).Replace("-", "").ToLower();

        var parameters = new Dictionary<string, string>
        {
            ["q"] = text,
            ["from"] = "auto",
            ["to"] = language,
            ["appKey"] = config.AppKey,
            ["salt"] = salt,
            ["sign"] = sign
        };

        var content = new FormUrlEncodedContent(parameters);

        using var response = await PostAsync(config.ApiUrl, content, token);

        if (response.IsSuccessStatusCode)
        {
            string responseString = await response.Content.ReadAsStringAsync();
            var responseObj = JsonSerializer.Deserialize<YoudaoConfig.TranslationResult>(responseString) ?? throw new JsonException();

            if (responseObj.errorCode != "0")
                return $"[ERROR] Translation Failed: Youdao Error - {responseObj.errorCode}";

            return responseObj.translation?.FirstOrDefault() ?? "";
        }
        else
        {
            throw new HttpRequestException(null, null, response.StatusCode);
        }
    }

    public static async Task<string> MTranServer(string text, CancellationToken token = default)
    {
        var config = (MTranServerConfig)Translator.Setting["MTranServer"];
        string targetLanguage = config.ResolveLanguage(Translator.Setting.TargetLanguage);
        string sourceLanguage = config.SourceLanguage;
        string apiUrl = NormalizeUrl(config.ApiUrl);

        var requestData = new
        {
            text = text,
            to = targetLanguage,
            from = sourceLanguage
        };

        var content = JsonBody(requestData);

        using var response = await PostAsync(apiUrl, content, token, $"Bearer {config.ApiKey}");

        if (response.IsSuccessStatusCode)
        {
            string responseString = await response.Content.ReadAsStringAsync();
            var responseObj = JsonSerializer.Deserialize<MTranServerConfig.Response>(responseString) ?? throw new JsonException();
            return responseObj.result;
        }
        else
            throw new HttpRequestException(null, null, response.StatusCode);
    }

    public static async Task<string> Baidu(string text, CancellationToken token = default)
    {
        var config = (BaiduConfig)Translator.Setting["Baidu"];
        string language = config.ResolveLanguage(Translator.Setting.TargetLanguage);

        string salt = DateTime.Now.Millisecond.ToString();
        string sign = BitConverter.ToString(
            MD5.Create().ComputeHash(
                Encoding.UTF8.GetBytes($"{config.AppId}{text}{salt}{config.AppSecret}"))).Replace("-", "").ToLower();

        var parameters = new Dictionary<string, string>
        {
            ["q"] = text,
            ["from"] = "auto",
            ["to"] = language,
            ["appid"] = config.AppId,
            ["salt"] = salt,
            ["sign"] = sign
        };

        var content = new FormUrlEncodedContent(parameters);

        using var response = await PostAsync(config.ApiUrl, content, token);

        if (response.IsSuccessStatusCode)
        {
            string responseString = await response.Content.ReadAsStringAsync();
            var responseObj = JsonSerializer.Deserialize<BaiduConfig.TranslationResult>(responseString) ?? throw new JsonException();

            if (responseObj.error_code is not null && responseObj.error_code != "0")
                return $"[ERROR] Translation Failed: Baidu Error - {responseObj.error_code}";

            return responseObj.trans_result?.FirstOrDefault()?.dst ?? "";
        }
        else
        {
            throw new HttpRequestException(null, null, response.StatusCode);
        }
    }

    public static async Task<string> LibreTranslate(string text, CancellationToken token = default)
    {
        var config = (LibreTranslateConfig)Translator.Setting["LibreTranslate"];
        string targetLanguage = config.ResolveLanguage(Translator.Setting.TargetLanguage);
        string apiUrl = NormalizeUrl(config.ApiUrl);

        var requestData = new
        {
            q = text,
            target = targetLanguage,
            source = "auto",
            format = "text",
            api_key = config.ApiKey
        };

        var content = JsonBody(requestData);

        using var response = await PostAsync(apiUrl, content, token);

        if (response.IsSuccessStatusCode)
        {
            string responseString = await response.Content.ReadAsStringAsync();
            var responseObj = JsonSerializer.Deserialize<LibreTranslateConfig.Response>(responseString) ?? throw new JsonException();
            return responseObj.translatedText;
        }
        else
            throw new HttpRequestException(null, null, response.StatusCode);
    }
}

internal static class LLMRequestDataFactory
{
    // Try combined parameters first, then provider-specific formats, then the base request.
    private static readonly Func<string, List<BaseLLMConfig.Message>, double, BaseLLMRequestData>[] Formats =
    [
        (model, messages, temp) => new IntegratedLLMRequestData(model, messages, temp),
        (model, messages, temp) => new AliyunRequestData(model, messages, temp),
        (model, messages, temp) => new AnthropicRequestData(model, messages, temp),
        (model, messages, temp) => new OllamaRequestData(model, messages, temp),
        (model, messages, temp) => new OpenRouterRequestData(model, messages, temp),
        (model, messages, temp) => new OpenAIRequestData(model, messages, temp),
        (model, messages, temp) => new XAIRequestData(model, messages, temp),
        (model, messages, temp) => new BaseLLMRequestData(model, messages, temp),
    ];

    public static int FallbackCount => Formats.Length;

    public static BaseLLMRequestData Create(int index, string model, List<BaseLLMConfig.Message> messages, double temperature)
        => Formats[index](model, messages, temperature);
}
