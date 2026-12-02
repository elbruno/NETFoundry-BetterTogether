// Goal: host a fictional store assistant with local C# tools.
// A: Connect to the model. B: Register read-only tools. C: Host Responses.
// Adapted from Microsoft's Foundry Agent Framework local-tools sample (MIT).
using Azure.AI.AgentServer.Core;
using Azure.AI.Projects;
using Azure.Core;
using Azure.Identity;
using DotNetEnv;
using Microsoft.Agents.AI;
using Microsoft.Agents.AI.Foundry.Hosting;
using Microsoft.Extensions.AI;

Env.NoClobber().TraversePath().Load();

Uri projectEndpoint = new(Environment.GetEnvironmentVariable("FOUNDRY_PROJECT_ENDPOINT")
    ?? throw new InvalidOperationException("Set FOUNDRY_PROJECT_ENDPOINT."));
string deployment = Environment.GetEnvironmentVariable("AZURE_AI_MODEL_DEPLOYMENT_NAME")
    ?? throw new InvalidOperationException("Set AZURE_AI_MODEL_DEPLOYMENT_NAME.");
TokenCredential credential = string.IsNullOrEmpty(Environment.GetEnvironmentVariable("FOUNDRY_HOSTING_ENVIRONMENT"))
    ? new AzureCliCredential()
    : new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned);

AIAgent agent = new AIProjectClient(projectEndpoint, credential).AsAIAgent(
    model: deployment,
    instructions: """
        You are a helpful assistant for a fictional store. Keep spoken answers short.
        For order status use lookup_order. For return questions use lookup_return_policy.
        For arithmetic use add_numbers. If the customer asks about an order and returns,
        call both tools. Never invent order details. This is demo data, not a real store.
        """,
    name: "FictionalStoreAssistant",
    description: "A fictional store assistant with read-only local tools.",
    tools:
    [
        AIFunctionFactory.Create(LookupOrder, "lookup_order", "Look up a fictional order by its ID."),
        AIFunctionFactory.Create(LookupReturnPolicy, "lookup_return_policy", "Get the fictional store return policy."),
        AIFunctionFactory.Create(AddNumbers, "add_numbers", "Add two numbers.")
    ]);

var builder = AgentHost.CreateBuilder(args);
builder.Services.AddFoundryResponses(agent);
builder.RegisterProtocol("responses", endpoints => endpoints.MapFoundryResponses());
var app = builder.Build();
app.Run();

static string LookupOrder(string orderId) => orderId.ToUpperInvariant() switch
{
    "DEMO-104" => "Fictional order DEMO-104 has shipped and is expected on Friday.",
    "DEMO-205" => "Fictional order DEMO-205 was delivered on Monday.",
    _ => "That fictional order was not found."
};

static string LookupReturnPolicy() =>
    "Fictional store policy: return unused items within 30 days of delivery.";

static double AddNumbers(double first, double second) => first + second;
