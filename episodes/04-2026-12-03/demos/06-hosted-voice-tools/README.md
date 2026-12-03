# Hosted C# tools and Voice Live

This hosted Responses agent uses three local, read-only C# functions for a
fictional store: order lookup, return policy and addition. The agent calls a
Foundry model to choose and use tools. Read [Program.cs](src/Program.cs) to
see the model, tool registration and hosting steps, and
[OrderLookup.cs](src/OrderLookup.cs) for the order lookup.

The fictional orders are `DEMO 104` and `DEMO 205`. You can say the digits
separately, for example "demo one oh four", or type the number alone. The
older hyphenated forms, such as `DEMO-104`, are also accepted. Unknown orders
are not matched.

The sample is adapted from Microsoft's [local-tools sample](https://github.com/microsoft-foundry/foundry-samples/tree/main/samples/csharp/hosted-agents/agent-framework/local-tools)
under the included [MIT license](LICENSE).

## Prerequisites

- .NET 10 SDK or a later SDK targeting .NET 10; tested with SDK `11.0.100`.
  The project pins Foundry Hosting `1.22.0-preview.260918.1` and Azure AI
  Projects `3.0.0-beta.2`.
- Azure CLI and Azure Developer CLI `1.38.0` with the `microsoft.foundry`
  extension `1.1.0`, signed in to the intended subscription.
- An existing Foundry project with hosted-agent support and a tool-capable
  model deployment. The test used `gpt-4.1-mini`, version `2025-04-14`.
  The user and hosted agent identity need access to the project and model.
- A linked Application Insights resource to view traces. Voice Live requires
  a supported region, a microphone, speakers and browser permission.

Model calls, hosted compute, Voice Live and telemetry can incur charges.
The deployment captures prompt, response and tool content; use fictional
data only and review access and retention before using real data.

## Configure and run locally

From the episode directory in PowerShell, dot-source the setup script. Its
validation mode checks shapes offline and makes no changes.

```powershell
az login
. .\setup.ps1 -Demo HostedTools -ProjectEndpoint 'https://<account>.services.ai.azure.com/api/projects/<project>' -ModelDeployment '<deployment>'
. .\setup.ps1 -Demo HostedTools -Validate
Set-Location .\demos\06-hosted-voice-tools
azd env new '<unique-environment-name>'
azd env set AZURE_SUBSCRIPTION_ID (az account show --query id -o tsv)
azd env set AZURE_TENANT_ID (az account show --query tenantId -o tsv)
azd env set AZURE_LOCATION '<foundry-project-region>'
azd env set AZURE_AI_PROJECT_ID '<foundry-project-resource-id>'
azd env set AZURE_AI_PROJECT_ENDPOINT $env:AZURE_AI_PROJECT_ENDPOINT
azd env set FOUNDRY_PROJECT_ENDPOINT $env:FOUNDRY_PROJECT_ENDPOINT
azd env set AZURE_AI_MODEL_DEPLOYMENT_NAME $env:AZURE_AI_MODEL_DEPLOYMENT_NAME
azd ai agent run episode04-voice-tools --no-client
```

In another terminal from this demo directory:

```powershell
azd ai agent invoke episode04-voice-tools --local 'For fictional order DEMO 205, what is the order status and return policy? Use both tools.'
```

The expected answer says the order was delivered on Monday and unused items
can be returned within 30 days. Stop the local server with Ctrl+C.

From this demo directory, run the offline order lookup checks without calling
Azure:

```powershell
pwsh -NoProfile -File .\tests\order-lookup.tests.ps1
```

## Deploy and explore

Before deploying, choose a unique agent name in `azure.yaml`, updating both
the service key and `name`. Reusing an existing name creates a new version.
Use that name instead of `episode04-voice-tools` in the commands below.
The manifest uses the existing project and model; do not run `azd provision`
unless you intend infrastructure changes.

```powershell
azd deploy episode04-voice-tools --no-prompt
azd ai agent show episode04-voice-tools
azd ai agent invoke episode04-voice-tools 'For fictional order DEMO 205, what is the order status and return policy? Use both tools.'
```

The deployed agent uses the Responses protocol; this deployment does not
create a Voice agent or enable Voice mode. The [Voice Live playground quickstart](https://learn.microsoft.com/azure/ai-services/speech-service/voice-live-agents-quickstart)
describes the **Voice mode** toggle. The [hosted-agent integration guide](https://learn.microsoft.com/azure/ai-services/speech-service/how-to-voice-live-hosted-agent-integration)
also describes connecting Voice Live to a hosted Responses agent using the
SDK. Portal voice interaction and spoken traces have not been verified for
this sample.

After an invocation, open the agent's **Traces** tab and allow time for
ingestion. The hosting package instruments agent, model and tool spans;
tool span visibility depends on the project's telemetry configuration. In
one deployed text invocation, the order and return-policy tool spans appeared
in Foundry. Voice-generated tool spans have not been verified.

## Cleanup

Stop local processes and any voice session. Delete only the agent and versions
you created, using the Foundry portal or `azd ai agent delete <agent-name>`.
Remove its dedicated role assignments, if you created any. Do not delete the
shared project, model or Application Insights resource. Remove the local azd
environment with `azd env remove <environment-name>`. From the episode
directory, run `. .\setup.ps1 -Demo HostedTools -Reset` to clear session
settings. Offline setup checks: `pwsh -File .\tests\setup.tests.ps1`.
