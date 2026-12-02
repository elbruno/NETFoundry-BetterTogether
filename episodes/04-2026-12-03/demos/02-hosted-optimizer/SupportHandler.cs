// Goal: adapt Responses requests to the support agent.
// A: Read the user message. B: Run the agent. C: Return its text.
using System.Text.Json;
using Azure.AI.AgentServer.Responses;
using Azure.AI.AgentServer.Responses.Models;
using Microsoft.Agents.AI;

internal sealed class SupportHandler(AIAgent agent) : ResponseHandler
{
    public override IAsyncEnumerable<ResponseStreamEvent> CreateAsync(
        CreateResponse request, ResponseContext context, CancellationToken cancellationToken)
    {
        return new TextResponse(context, request, async ct =>
        {
            string input = ReadInput(request.Input);
            AgentResponse response = await agent.RunAsync(input, cancellationToken: ct);
            return response.Text;
        });
    }

    private static string ReadInput(BinaryData? input)
    {
        if (input is null)
            throw new ArgumentException("The request must contain a user message.");
        using JsonDocument document = JsonDocument.Parse(input.ToMemory());
        JsonElement root = document.RootElement;
        if (root.ValueKind == JsonValueKind.String)
            return root.GetString() ?? throw new ArgumentException("The user message is empty.");
        if (root.ValueKind != JsonValueKind.Array)
            throw new ArgumentException("Expected a text message or an array of messages.");

        foreach (JsonElement message in root.EnumerateArray().Reverse())
        {
            if (!message.TryGetProperty("role", out JsonElement role) || role.GetString() != "user")
                continue;
            JsonElement content = message.GetProperty("content");
            if (content.ValueKind == JsonValueKind.String)
                return content.GetString() ?? throw new ArgumentException("The user message is empty.");
            if (content.ValueKind == JsonValueKind.Array)
                return string.Join(" ", content.EnumerateArray()
                    .Where(part => part.TryGetProperty("text", out _))
                    .Select(part => part.GetProperty("text").GetString()));
        }
        throw new ArgumentException("The request must contain a text user message.");
    }
}
