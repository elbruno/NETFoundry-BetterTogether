// Goal: expose an optimizer-ready support agent through the Foundry Responses protocol.
// A: Load the candidate configuration. B: Create the model-backed agent.
// C: Host it with a read-only, fictional policy tool.
using System.ComponentModel;
using Azure.AI.AgentServer.Optimization;
using Azure.AI.AgentServer.Responses;
using Azure.AI.OpenAI;
using Azure.Core;
using Azure.Identity;
using Microsoft.Agents.AI;
using Microsoft.Extensions.AI;

ResponsesServer.Run<SupportHandler>(args, builder =>
{
    builder.WebApplicationBuilder.Configuration.AddOptimizationConfigSource("AgentOptimization");
    CandidateDeployConfig? candidate = builder.Configuration.GetOptimizationConfig();

    string endpoint = Environment.GetEnvironmentVariable("FOUNDRY_PROJECT_ENDPOINT")
        ?? throw new InvalidOperationException("Set FOUNDRY_PROJECT_ENDPOINT.");
    string deployment = candidate?.Model ?? Environment.GetEnvironmentVariable("AZURE_AI_MODEL_DEPLOYMENT_NAME")
        ?? throw new InvalidOperationException("Set AZURE_AI_MODEL_DEPLOYMENT_NAME.");
    string instructions = candidate?.Instructions
        ?? File.ReadAllText(".agent_configs/baseline/instructions.md");

    TokenCredential credential = string.IsNullOrEmpty(Environment.GetEnvironmentVariable("FOUNDRY_HOSTING_ENVIRONMENT"))
        ? new AzureCliCredential()
        : new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned);
    AzureOpenAIClient client = new(new Uri(new Uri(endpoint).GetLeftPart(UriPartial.Authority)), credential);
    AIAgent agent = client.GetChatClient(deployment).AsIChatClient().AsAIAgent(
        name: "SyntheticSupportAgent",
        instructions: instructions,
        tools: [AIFunctionFactory.Create(FindPolicy)]);

    builder.Services.AddSingleton(agent);
});

[Description("Look up the fictional support policy. This tool performs no external operations.")]
static string FindPolicy() =>
    "Fictional support policy: do not ask for passwords. For a locked account, direct the user to the account recovery page. For billing, direct the user to the billing page.";
