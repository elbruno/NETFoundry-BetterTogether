// Goal: use Decision-1 as a Foundry cloud evaluation judge.
// A: Connect to the project. B: Define the examples and evaluator.
// C: Run the evaluation and inspect the actual item results.
using System.ClientModel;
using System.Text.Json;
using Azure.AI.Extensions.OpenAI;
using Azure.AI.Projects;
using Azure.Identity;
using OpenAI.Evals;

#pragma warning disable OPENAI001

string endpoint = Environment.GetEnvironmentVariable("AZURE_AI_PROJECT_ENDPOINT")
    ?? throw new InvalidOperationException("Set AZURE_AI_PROJECT_ENDPOINT using the episode setup script.");
string judge = Environment.GetEnvironmentVariable("DECISION_JUDGE_DEPLOYMENT")
    ?? throw new InvalidOperationException("Set DECISION_JUDGE_DEPLOYMENT using the episode setup script.");

// Use the account selected by `az login`, not another local developer identity.
AIProjectClient project = new(new Uri(endpoint), new AzureCliCredential());
EvaluationClient evaluations = project.ProjectOpenAIClient.GetEvaluationClient();

// These fictional examples make the evaluation safe to show on screen.
object[] examples =
[
    new { item = new { query = "How do I reset my password?", response = "Open Settings, select Security, and follow the password reset instructions." } },
    new { item = new { query = "How do I reset my password?", response = "Bananas quickly tomorrow because the clouds are purple." } }
];

object definition = new
{
    name = "episode04-decision-judge",
    data_source_config = new
    {
        type = "custom",
        item_schema = new
        {
            type = "object",
            properties = new { query = new { type = "string" }, response = new { type = "string" } },
            required = new[] { "query", "response" }
        }
    },
    testing_criteria = new[]
    {
        new
        {
            type = "azure_ai_evaluator",
            name = "coherence",
            evaluator_name = "builtin.coherence",
            initialization_parameters = new { model = judge },
            data_mapping = new { query = "{{item.query}}", response = "{{item.response}}" }
        }
    }
};

using BinaryContent definitionContent = BinaryContent.Create(BinaryData.FromObjectAsJson(definition));
ClientResult evaluation = await evaluations.CreateEvaluationAsync(definitionContent);
string evaluationId = GetString(evaluation, "id");
Console.WriteLine($"Evaluation: {evaluationId}");

object run = new
{
    name = "decision-judge-synthetic",
    data_source = new { type = "jsonl", source = new { type = "file_content", content = examples } }
};
using BinaryContent runContent = BinaryContent.Create(BinaryData.FromObjectAsJson(run));
ClientResult started = await evaluations.CreateEvaluationRunAsync(evaluationId, runContent);
string runId = GetString(started, "id");
Console.WriteLine($"Run: {runId}");

ClientResult result;
string status;
DateTimeOffset deadline = DateTimeOffset.UtcNow.AddMinutes(10);
do
{
    await Task.Delay(TimeSpan.FromSeconds(5));
    result = await evaluations.GetEvaluationRunAsync(evaluationId, runId, options: new());
    status = GetString(result, "status");
    Console.WriteLine($"Status: {status}");
    if (DateTimeOffset.UtcNow >= deadline && status is not ("completed" or "failed" or "canceled"))
        throw new TimeoutException($"Run {runId} is still {status}; inspect it in Foundry before starting another run.");
}
while (status is not ("completed" or "failed" or "canceled"));

if (status != "completed")
    throw new InvalidOperationException(result.GetRawResponse().Content.ToString());

string? after = null;
bool hasMore;
do
{
    ClientResult page = await evaluations.GetEvaluationRunOutputItemsAsync(
        evaluationId, runId, limit: null, order: "asc", after: after,
        outputItemStatus: null, options: new());
    using JsonDocument document = JsonDocument.Parse(page.GetRawResponse().Content.ToMemory());
    foreach (JsonElement item in document.RootElement.GetProperty("data").EnumerateArray())
    {
        Console.WriteLine($"Response: {item.GetProperty("datasource_item").GetProperty("response").GetString()}");
        foreach (JsonElement assessment in item.GetProperty("results").EnumerateArray())
        {
            if (assessment.GetProperty("status").GetString() == "error")
                throw new InvalidOperationException($"Evaluator failed: {assessment}");
            Console.WriteLine($"Score: {assessment.GetProperty("score")}, result: {assessment.GetProperty("label")}");
            Console.WriteLine($"Reason: {assessment.GetProperty("reason")}");
            if (assessment.TryGetProperty("properties", out JsonElement properties)
                && properties.TryGetProperty("decision_model", out JsonElement decision)
                && decision.TryGetProperty("probabilities", out JsonElement probabilities))
                Console.WriteLine($"Probabilities: {probabilities}");
        }
        Console.WriteLine();
    }
    hasMore = document.RootElement.GetProperty("has_more").GetBoolean();
    after = hasMore ? document.RootElement.GetProperty("last_id").GetString() : null;
}
while (hasMore);

static string GetString(ClientResult result, string name)
{
    using JsonDocument document = JsonDocument.Parse(result.GetRawResponse().Content.ToMemory());
    return document.RootElement.GetProperty(name).GetString()
        ?? throw new InvalidOperationException($"The service response did not contain {name}.");
}
