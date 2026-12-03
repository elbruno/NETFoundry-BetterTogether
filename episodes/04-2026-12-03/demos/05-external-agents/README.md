# External C# agents with MCP traces in Microsoft Foundry

The same .NET agent implementation runs in two independent Azure Container Apps. Each starts a private MCP server over standard input/output. The agent calls real MCP tools, including `add_numbers`, and sends OpenTelemetry spans to the Application Insights resource connected to your Foundry project. The consoles use Azure CLI exec with Azure RBAC and do not require ingress. Foundry registers the agent for observability, not for invocation.

## Prerequisites and deployment

- .NET 10 SDK or a later SDK that targets .NET 10 (tested with `11.0.100` and .NET 10 container images), Azure CLI with the `containerapp` extension, and access to a Foundry project, an Azure OpenAI model deployment with tool calling, Azure Container Registry, and a Container Apps environment. The sample uses the official MCP SDK `2.4.0`, Microsoft Agent Framework `1.10.0`, and Azure Monitor exporter `1.8.0`. See the [project file](Agent/ExternalToolsAgent.csproj) for the other pinned versions.
- The runtime identity needs `AcrPull` on the registry and `Cognitive Services OpenAI User` on the model resource. The person running a console needs Container Apps exec permission on that app. Registration and trace viewing require Foundry User on the project and Reader or Monitoring Reader on the connected Application Insights resource.
- Allocate enough model throughput for tool calling, which requires at least two model requests per question. The tested `gpt-4.1-mini` version `2025-04-14` GlobalStandard deployment uses capacity `60`, reporting 60 requests/minute and 60,000 tokens/minute. Capacity `1` reported only one request/minute and caused minute-long SDK retry waits. Verify the deployment's actual request/token limits, allow capacity updates to propagate, and size for all clients sharing it. GlobalStandard remains pay-per-token; higher quota is not a provisioned-throughput reservation.
- Sign in with `az login`. From this demo directory, build the image in your registry:

  ```powershell
  az acr build --registry 'your-registry-name' --image external-agent-mcp:v1 --file .\Agent\Dockerfile .\Agent
  ```

- In Azure Container Apps, create two apps in your environment without ingress. Enable a system-assigned identity on each, grant the roles above, and deploy the built image with managed identity registry authentication. Set the minimum replica count to 1 so the exec client has a running replica. Configure these variables on each app:

  | Setting | Value |
  | --- | --- |
  | `USE_MANAGED_IDENTITY` | `true` |
  | `FOUNDRY_PROJECT_ENDPOINT` | HTTPS project endpoint ending in `/api/projects/<project>` |
  | `FOUNDRY_PROJECT_RESOURCE_ID` | Full Azure resource ID of that project, ending in `/accounts/<account>/projects/<project>` |
  | `AZURE_AI_MODEL_DEPLOYMENT_NAME` | Your tool-capable chat model deployment name |
  | `OTEL_AGENT_ID` | A distinct value for each app, for example `demo-external-one` and `demo-external-two` |
  | `APPLICATIONINSIGHTS_CONNECTION_STRING` | Secret reference to the connection string of the project's linked Application Insights resource |

  Create the connection string as a Container App secret through the Azure portal. Do not put it in source, shell arguments or logs. The agent listener binds to loopback.

Choose `OTEL_AGENT_ID` for each app; it is configuration, not a hard-coded
agent name. [The agent reads it](Agent/Program.cs#L67) and
[sets `gen_ai.agent.id` on the invocation span](Agent/Program.cs#L129).
When registering the app in Foundry, use that exact value for the
**OpenTelemetry agent ID**. The registration's **Agent name** is a separate
field.

## Run and register

Run the episode-level setup script **once per machine and operating-system user**. It saves the required settings in two independent .NET User Secrets stores, one for each console project. It does not deploy or register an agent. Add `-Validate` to check the input without changing the environment or secrets. From the repository root:

```powershell
cd .\episodes\04-2026-12-03
.\setup.ps1 -Demo External -SubscriptionId '<subscription-guid>' -ResourceGroup '<resource-group>' `
    -RegisteredApp '<first-container-app>' -UnregisteredApp '<second-container-app>'
```

After setup, any new terminal can run either console without setting environment variables or rerunning the script. From the repository root:

```powershell
cd .\episodes\04-2026-12-03\demos\05-external-agents\SingleConsole
dotnet run
```

Or, in another terminal from the repository root:

```powershell
cd .\episodes\04-2026-12-03\demos\05-external-agents\Console
dotnet run
```

The Azure CLI sign-in must still be valid. User Secrets are development-only local files outside the repository, not an encrypted production secret store. Setup passes settings to `dotnet user-secrets` as JSON on standard input, without printing their values or writing them to source. Existing unrelated secrets are preserved.

In the first console, select **4** to invoke `add_numbers` with `17` and `25`. The second console opens one exec session and runs `--invoke-loop` inside the container, starting with that same question and then cycling through fictional orders and return policies. It streams each question, answer and trace ID, then waits ten seconds before the next request. It does not open a new management-plane exec connection for every question, avoiding that endpoint's connection-rate limit. Press **Q** to stop; the remote process also handles Q when Azure CLI forwards keyboard input. An invocation that already reached the server may still finish and emit telemetry. To send a single request without an interactive keyboard, append `-- --once` to the second console command. The 90-second client timeout applies to waiting for output, not the lifetime of a healthy loop.

Read `Agent/OrderTools.cs` first to see the MCP tools, then `Agent/Program.cs` for their registration with the agent and the OpenTelemetry pipeline, then `Console/Program.cs` for the continuous client.

From the episode directory, run `pwsh -File .\tests\external-loop.tests.ps1` for the offline loop checks. They use a temporary HTTP listener on loopback port 8080, which must be free, and verify scenario order, streamed replies and the measured ten-second post-response pause. On Windows they also test the console with a fake Azure CLI and isolated User Secrets, including a nonzero exit after a reply. No Azure service is called and existing secrets are not changed.

Register the first app's telemetry ID in advance. Leave the second unregistered to demonstrate the difference:

1. Run the second console before registration. It should answer `42`, but there is no agent-specific trace page yet. Telemetry still goes to Application Insights.
2. In [Microsoft Foundry](https://ai.azure.com), select the linked project. Go to **Build > Agents > New agent > Link external agent**.
3. Enter a name, such as `demo-external-two`, and set **OpenTelemetry agent ID** to the second Container App's exact `OTEL_AGENT_ID`. Submit.
4. Open the new agent's **Traces** tab, run the console again, and keep the new trace ID. Allow a few minutes for ingestion, then refresh. Traces from before registration may appear as well.
5. In the matching trace, expand `invoke_agent` and locate `execute_tool add_numbers` and the model spans. The first model response records the tool arguments and the follow-up model request records the tool result `42`; both refer to the same call ID. The `chat` spans export input and output tokens; the invocation span includes their aggregate usage. Estimated price is separate and may be unavailable.

## Data, costs and cleanup

Use only fictional data. The sample captures prompts, responses, tool definitions, arguments and results, with full trace sampling. Long-running loops, the running Container App replicas, model tokens and telemetry ingestion can all incur charges.

Stop the loop with **Q**, then run `.\setup.ps1 -Demo External -Reset` from the episode directory to remove the settings owned by these consoles from both User Secrets stores. Unrelated secrets are preserved. When retiring this demo, delete only its two Container Apps and Foundry registrations, remove their dedicated role assignments and delete the demo image if no longer used. Do not delete shared registries, environments, deployments, projects or telemetry resources.

Reference: [Register external agents for observability and evaluation](https://learn.microsoft.com/azure/foundry/agents/how-to/register-external-agent).
