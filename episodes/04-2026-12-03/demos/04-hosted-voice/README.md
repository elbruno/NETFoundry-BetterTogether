# Hosted voice with a C# conversation engine

This demo connects a hosted .NET conversation engine to a separate Foundry Voice wrapper. Voice Live handles speech recognition, turn detection and speech synthesis. The engine receives text and returns a fixed story; it does not call an LLM or respond differently to different questions.

The engine implements Voice Live Bridge Protocol 1.0 at `/voice_conversation_engine`. This is not a general-purpose audio WebSocket or a Responses agent. Voice is generally available, but hosted-agent and SDK components used here may be preview features.

The C# source and tests are adapted from Microsoft's [Voice Live Bridge basic .NET sample](https://github.com/microsoft-foundry/foundry-samples/tree/main/samples/csharp/hosted-agents/bring-your-own/conversation_engine/basic). They are distributed under the included [MIT license](LICENSE).

## Prerequisites

- .NET 10 runtime and SDK; tested with SDK 11.0.100 targeting .NET 10. The engine uses `Azure.AI.AgentServer.Invocations` 1.0.0-beta.8.
- For deployment, Azure CLI, Azure Developer CLI 1.38.0 and Foundry extension 1.1.0, authenticated to your subscription. The Foundry project must support hosted agents, Voice Live and `voice_conversation_engine` 1.0.0.
- Permission to deploy hosted and voice agents to an existing Foundry project. The project resource ID and region are available in the Foundry portal under **Manage** > **Project details**.
- For interactive use, a browser with microphone permission and a supported voice playground.

Hosted compute and Voice Live speech services can incur charges, including while deployed. Check your subscription's pricing. No model deployment is used by this engine.

## Local protocol test

From this directory, start the engine in one PowerShell window:

```powershell
dotnet run --project .\src\VoiceLiveBridgeBasic.csproj
```

In another window, from this directory, run:

```powershell
dotnet run --project .\src\smoke\VoiceLiveBridgeBasic.SmokeTest.csproj
dotnet test .\src\tests\VoiceHostedAgent.Tests.csproj
```

The smoke client checks the bridge protocol, including the streamed story beginning "Once a little rabbit". Local testing does not test speech or the deployed wrapper.

## Deploy to an existing project

The names in `azure.yaml` are examples. Before deploying to a shared project, use unique names for both agents and update their references in the manifest. Deploying with names that already exist can create new versions of those agents.

From the episode directory, configure the current PowerShell session:

```powershell
. .\setup.ps1 -Demo Voice -ProjectEndpoint 'https://<account>.services.ai.azure.com/api/projects/<project>'
. .\setup.ps1 -Demo Voice -Validate
Set-Location .\demos\04-hosted-voice
azd env new '<unique-environment-name>'
azd env set AZURE_SUBSCRIPTION_ID (az account show --query id -o tsv)
azd env set AZURE_LOCATION '<foundry-project-region>'
azd env set AZURE_AI_PROJECT_ID '<foundry-project-resource-id>'
azd env set FOUNDRY_PROJECT_ENDPOINT $env:FOUNDRY_PROJECT_ENDPOINT
$env:AZD_ALPHA_ENABLE_AGENTS_VOICE = 'true'
azd deploy
```

This creates or updates the hosted engine first, then its voice wrapper. The endpoint and project ID are saved in the ignored local `.azure` environment. Do not commit that directory. The episode setup script sets `AZURE_AI_PROJECT_ENDPOINT` and `FOUNDRY_PROJECT_ENDPOINT` in the current shell; `-Validate` checks the endpoint format offline without changing settings.

Open the deployed voice wrapper in the Foundry voice playground and speak to it. The expected response is the fixed story, synthesized as speech. An automated text-driven test of this configuration returned the expected transcript and audio bytes; microphone input, listening, turn-taking and interruption still require manual verification. The local protocol smoke client cannot test the wrapper's audio path.

## Cleanup

Remove only the two agent names you created, including their versions, using the Foundry portal or `azd ai agent delete <agent-name>`. Delete the wrapper before the engine. Do not delete shared projects or existing agents. Remove the local azd environment with `azd env remove <environment-name>`, and from the episode directory run `. .\setup.ps1 -Reset` to clear the episode settings in the current shell. Also remove `$env:AZD_ALPHA_ENABLE_AGENTS_VOICE` when no longer needed.

## More information

- [Voice-first with a hosted agent](https://learn.microsoft.com/azure/foundry/how-to/voice-first-with-hosted-agent)
- [Microsoft's upstream sample](https://github.com/microsoft-foundry/foundry-samples/tree/main/samples/csharp/hosted-agents/bring-your-own/conversation_engine/basic)
