// Goal: trace a tool-using external agent without exposing a public endpoint.
// A: Configure trace export. B: Wire up the model and tools. C: Handle a synthetic request.
using System.Diagnostics;
using System.Reflection;
using System.Text.Json;
using Azure.AI.OpenAI;
using Azure.Core;
using Azure.Identity;
using Azure.Monitor.OpenTelemetry.Exporter;
using Microsoft.Agents.AI;
using Microsoft.Extensions.AI;
using ModelContextProtocol.Client;
using OpenTelemetry;
using OpenTelemetry.Resources;
using OpenTelemetry.Trace;

if (args is ["--mcp"])
{
    HostApplicationBuilder mcp = Host.CreateApplicationBuilder();
    mcp.Logging.ClearProviders();
    mcp.Services.AddMcpServer().WithStdioServerTransport().WithTools<OrderTools>();
    await mcp.Build().RunAsync();
    return;
}

if (args is ["--invoke"] or ["--invoke", _] or ["--invoke-loop"])
{
    bool loop = args is ["--invoke-loop"];
    using CancellationTokenSource stop = new();
    using CancellationTokenSource finished = new();
    Task keyboard = loop && !Console.IsInputRedirected ? WatchKeyboard(stop, finished.Token) : Task.CompletedTask;
    using HttpClient client = new();
    string[] scenarios = loop ? ["sum", "both", "order", "returns"] : [args.Length == 2 ? args[1] : "recovery"];
    int index = 0;
    try
    {
        do
        {
            string scenario = scenarios[index];
            if (loop)
                Console.WriteLine($"[agent] Sending {scenario}...");
            using HttpResponseMessage response = await client.PostAsJsonAsync("http://127.0.0.1:8080/invoke",
                new { scenario }, stop.Token);
            response.EnsureSuccessStatusCode();
            Console.WriteLine(await response.Content.ReadAsStringAsync(stop.Token));
            if (!loop)
                break;
            index = (index + 1) % scenarios.Length;
            await Task.Delay(TimeSpan.FromSeconds(10), stop.Token);
        }
        while (!stop.IsCancellationRequested);
    }
    catch (OperationCanceledException) when (stop.IsCancellationRequested)
    {
        Console.WriteLine("[agent] Stopped.");
    }
    finally
    {
        await finished.CancelAsync();
        await keyboard;
    }
    return;
}

const string telemetrySource = "Episode04.ExternalTools";
const string agentName = "FictionalSupportAgent";
string agentId = Required("OTEL_AGENT_ID");
string projectId = Required("FOUNDRY_PROJECT_RESOURCE_ID");
string deployment = Required("AZURE_AI_MODEL_DEPLOYMENT_NAME");
string connection = Required("APPLICATIONINSIGHTS_CONNECTION_STRING");
Uri endpoint = new(Required("FOUNDRY_PROJECT_ENDPOINT"));

WebApplicationBuilder builder = WebApplication.CreateBuilder(args);
builder.WebHost.UseUrls("http://127.0.0.1:8080");
builder.Services.AddOpenTelemetry()
    .ConfigureResource(resource => resource.AddService(agentId))
    .WithTracing(tracing => tracing.AddSource(telemetrySource)
        .AddAspNetCoreInstrumentation(options => options.Filter = context => context.Request.Path == "/invoke")
        .AddProcessor(new FoundryProjectProcessor(projectId))
        .AddAzureMonitorTraceExporter(options =>
        {
            options.ConnectionString = connection;
            options.TracesPerSecond = null;
            options.SamplingRatio = 1;
        }));

using ActivitySource source = new(telemetrySource);
// The MCP server is a local child process. Its only transport is stdin/stdout.
await using McpClient mcpClient = await McpClient.CreateAsync(new StdioClientTransport(new()
{
    Name = "Fictional support tools",
    Command = "dotnet",
    Arguments = [Assembly.GetExecutingAssembly().Location, "--mcp"]
}));
IList<McpClientTool> tools = await mcpClient.ListToolsAsync();
TokenCredential credential = Environment.GetEnvironmentVariable("USE_MANAGED_IDENTITY") == "true"
    ? new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned)
    : new AzureCliCredential();
AzureOpenAIClient model = new(new Uri(endpoint.GetLeftPart(UriPartial.Authority)), credential);
// The chat middleware records model requests, responses and token usage. Only demo data goes through it.
IChatClient chat = new ChatClientBuilder(model.GetChatClient(deployment).AsIChatClient())
    .UseOpenTelemetry(sourceName: telemetrySource, configure: telemetry => telemetry.EnableSensitiveData = true)
    .Build();
AIAgent agent = chat.AsAIAgent(name: agentName, instructions:
    "You support a fictional store. Always call add_numbers for sums, lookup_order for order facts, lookup_return_policy for return rules, and lookup_support_policy for account, password, or billing questions. For a question about both order facts and returns, call both tools. Answer briefly using the tool results.",
    tools: [.. tools]);

WebApplication app = builder.Build();
app.MapGet("/health", () => Results.Ok());
app.MapPost("/invoke", async (Invocation request, CancellationToken cancellationToken) =>
{
    string? prompt = request.Scenario switch
    {
        "order" => "Where is my fictional order DEMO-104?",
        "returns" => "What is the fictional store return policy?",
        "both" => "What happened to fictional order DEMO-205 and what is the return policy?",
        "sum" => "Use the calculator to add 17 and 25. What is the sum?",
        "recovery" => "How should I recover a locked account?",
        "billing" => "Where can I get help with a billing question?",
        "password" => "Should I send my password to support?",
        _ => null
    };
    if (prompt is null)
        return Results.BadRequest("Unknown synthetic scenario.");

    using Activity span = source.StartActivity($"invoke_agent {agentName}", ActivityKind.Internal)
        ?? throw new InvalidOperationException("The agent trace listener is not available.");
    span.SetTag("gen_ai.operation.name", "invoke_agent");
    span.SetTag("gen_ai.agent.id", agentId);
    span.SetTag("gen_ai.agent.name", agentName);
    span.SetTag("gen_ai.request.model", deployment);
    span.SetTag("gen_ai.input.messages", Message("user", prompt));
    try
    {
        AgentResponse result = await agent.RunAsync(prompt, cancellationToken: cancellationToken);
        span.SetTag("gen_ai.usage.input_tokens", result.Usage?.InputTokenCount);
        span.SetTag("gen_ai.usage.output_tokens", result.Usage?.OutputTokenCount);
        span.SetTag("gen_ai.output.messages", Message("assistant", result.Text));
        return Results.Ok(new { prompt, response = result.Text, traceId = span.TraceId.ToString() });
    }
    catch (Exception error)
    {
        span.SetStatus(ActivityStatusCode.Error, error.GetType().Name);
        throw;
    }
});
await app.RunAsync();

static string Required(string name) =>
    Environment.GetEnvironmentVariable(name) is { } value && !string.IsNullOrWhiteSpace(value)
        ? value : throw new InvalidOperationException($"Set {name}.");

static string Message(string role, string content) =>
    JsonSerializer.Serialize(new[] { new { role, parts = new[] { new { type = "text", content } } } });

static async Task WatchKeyboard(CancellationTokenSource stop, CancellationToken done)
{
    while (!done.IsCancellationRequested)
    {
        if (Console.KeyAvailable && Console.ReadKey(intercept: true).Key == ConsoleKey.Q)
        {
            await stop.CancelAsync();
            return;
        }
        await Task.Delay(100);
    }
}

record Invocation(string Scenario);

sealed class FoundryProjectProcessor(string projectId) : BaseProcessor<Activity>
{
    public override void OnStart(Activity activity) => activity.SetTag("microsoft.foundry.project.id", projectId);
}
