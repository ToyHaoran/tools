using LiveCaptionsTranslator.models;

namespace LiveCaptionsTranslator.apis;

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
