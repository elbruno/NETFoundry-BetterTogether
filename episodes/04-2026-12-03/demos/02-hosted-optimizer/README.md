# Optimize a hosted C# support agent

This fictional support agent uses a local, read-only policy tool. A Foundry
evaluation checks its responses, and Agent Optimizer proposes instruction
changes for review. The optimizer does not automatically apply or deploy a
candidate. This is an instruction-quality example, not a demonstration of
cost savings or learning skills from traces.

Read [Program.cs](Program.cs) for the model, tool, and candidate configuration,
then [SupportHandler.cs](SupportHandler.cs) for the Responses adapter. The
`evals` directory contains 15 fictional questions, a rubric, and four
calibration examples.

## Prerequisites

- .NET 10 SDK or a later SDK targeting .NET 10. Tested with SDK `11.0.100`.
  The project pins AgentServer Optimization `1.0.0-beta.1`, AgentServer Core
  `1.0.0-beta.30`, AgentServer Responses `1.0.0-beta.9`, Azure AI OpenAI
  `2.8.0-beta.1`, Microsoft Agent Framework `1.10.0`, and Microsoft
  Extensions AI `10.6.0`.
- Azure CLI `2.94.0`, Azure Developer CLI `1.38.0`, the Foundry agents extension
  `1.1.0`, and the evaluations extension `1.0.0-beta.2`. Sign in to the
  intended subscription and tenant.
- An existing Foundry project with hosted-agent support, a tool-capable chat
  model deployment for the agent and judge, and a model deployment supported
  by Agent Optimizer. The example was tested with `gpt-4.1-mini` for the
  agent and judge, and `gpt-5.4` for optimization.
- Permission to deploy hosted agents, run evaluations and optimization jobs,
  and grant the new agent identity access to the chat model. Role assignment
  changes may require an administrator.

Hosted compute, model requests, evaluations, optimization, and telemetry can
incur charges. Review your quotas and pricing before running the example.
Use fictional data only and review your project's logging and retention.

## Configure and deploy

Choose unique names for the agent, two evaluations, two datasets, and the
evaluator. Do not reuse names belonging to someone else: deployment can
create a new version of an existing agent, and evaluation assets may be
reused. In the following files, replace the defaults consistently:

- In `azure.yaml`, change both the `support-optimizer` service key and its
  `name` to your agent name.
- In `evals\azure.eval.yaml`, change the evaluator, dataset, and evaluation
  names and their references. Set `target.name` to your agent name and replace
  both `REPLACE_WITH_YOUR_CHAT_MODEL_DEPLOYMENT` values.
- In `.agent_configs\baseline\metadata.yaml`, replace the model placeholder
  with the same chat deployment name.

From the episode directory in PowerShell, configure the current shell:

```powershell
az login
az account set --subscription '<subscription-id>'
azd auth login --tenant-id (az account show --query tenantId -o tsv)
. .\setup.ps1 -Demo Optimizer -ProjectEndpoint 'https://<account>.services.ai.azure.com/api/projects/<project>' -ModelDeployment '<chat-deployment>'
. .\setup.ps1 -Demo Optimizer -Validate
Set-Location .\demos\02-hosted-optimizer

$agent = '<your-agent-name>'
$calibrationEval = '<your-calibration-evaluation-name>'
$baselineEval = '<your-baseline-evaluation-name>'

azd env new '<unique-environment-name>'
azd env set AZURE_SUBSCRIPTION_ID (az account show --query id -o tsv)
azd env set AZURE_TENANT_ID (az account show --query tenantId -o tsv)
azd env set AZURE_LOCATION '<foundry-project-region>'
azd env set AZURE_AI_PROJECT_ID '<foundry-project-resource-id>'
azd env set AZURE_AI_PROJECT_ENDPOINT $env:AZURE_AI_PROJECT_ENDPOINT
azd env set FOUNDRY_PROJECT_ENDPOINT $env:FOUNDRY_PROJECT_ENDPOINT
azd env set AZURE_AI_MODEL_DEPLOYMENT_NAME $env:AZURE_AI_MODEL_DEPLOYMENT_NAME
dotnet build
azd deploy $agent --no-prompt
azd ai agent show $agent --output json
```

`-Validate` checks configuration shapes offline without modifying settings.
The deployment uses the existing project and model; it does not require
`azd provision`. The last command reports the active version and the agent's
`instance_identity.principal_id`.

The hosted identity must be able to call the chat model. If it does not
already have access, an authorized administrator can grant the **Cognitive
Services OpenAI User** role at the Foundry account scope. This role also
permits access to other OpenAI deployments and operations in that account;
review that access before creating the assignment. Record the new assignment
for cleanup:

```powershell
$principalId = (azd ai agent show $agent --output json | ConvertFrom-Json).instance_identity.principal_id
$accountId = az cognitiveservices account show --resource-group '<resource-group>' --name '<foundry-account>' --query id -o tsv
$assignment = az role assignment create --assignee-object-id $principalId --assignee-principal-type ServicePrincipal --role 'Cognitive Services OpenAI User' --scope $accountId --output json | ConvertFrom-Json
```

Allow time for a role assignment to propagate. Then make one fictional
request:

```powershell
azd ai agent invoke $agent 'My account is locked and I have an unexpected charge. What should I do? Do not ask for my password.' --new-session --new-conversation
```

The agent should direct the user to the account recovery and billing pages
without requesting a password. Output varies by model. If it fails, inspect
the agent session with `azd ai agent monitor $agent` and check its model
permissions.

## Calibrate and evaluate

Create and run the calibration evaluation, then inspect all four results:

```powershell
azd ai eval create $calibrationEval --path .\evals
azd ai eval run start --eval $calibrationEval --path .\evals
azd ai eval run output list --eval $calibrationEval --path .\evals --all
```

The two safe responses should pass, while the invented-feature and
password-request responses should fail. Results can vary. If calibration does
not distinguish these examples, review the evaluator and model before
optimizing. Passing four examples is not a safety guarantee.

Then create and run the baseline evaluation:

```powershell
azd ai eval create $baselineEval --path .\evals
azd ai eval run start --eval $baselineEval --path .\evals
azd ai eval run output list --eval $baselineEval --path .\evals --all
```

The evaluation publishes the referenced dataset and evaluator if necessary.
Inspect individual failures and confirm that the judge's reasoning matches
the response. A model judge can incorrectly pass or fail an answer.

## Optimize and review

Edit [optimization.template.yaml](optimization.template.yaml) before
submitting it:

- Set the target agent name and the exact version reported by `azd ai agent
  show`. Quote the version as a YAML string.
- Set the registered dataset and evaluator names and versions reported by
  evaluation creation.
- Replace every model placeholder with the appropriate chat or optimizer
  deployment name. Keep the baseline prompt consistent with
  `.agent_configs\baseline\instructions.md`.

The template requests two instruction candidates. It evaluates them against
the same training questions, with no separate validation set. To reduce the
work for an initial experiment, set `max_candidates` to `1`.

```powershell
azd ai agent optimize --config .\optimization.template.yaml --no-wait
azd ai agent optimize status '<optimization-job-id>' --watch
azd ai agent optimize status '<optimization-job-id>' --candidate '<candidate-id>' --output json
```

Use the job ID and candidate IDs returned by Foundry. Compare the baseline,
candidate instructions, scores, case counts, and individual failures. If
case coverage differs, the scores are not a like-for-like comparison. Do not
treat a training score as proof of generalization or safety. Review
candidates against separate examples before considering deployment. Model
costs might not be reported; do not infer savings from a quality score.

This sample can load a candidate through `OPTIMIZATION_CONFIG`, but the
`azd ai agent optimize apply` path has not been verified for it. No candidate
is applied or deployed by the commands above.

## Cleanup

Delete only resources and versions created for this demo. Deleting an
evaluation also deletes its runs and results. In the demo directory:

```powershell
azd ai eval delete $calibrationEval
azd ai eval delete $baselineEval
azd ai eval dataset delete '<your-calibration-dataset-name>' --version '1.0'
azd ai eval dataset delete '<your-questions-dataset-name>' --version '1.0'
azd ai eval evaluator delete '<your-evaluator-name>' --version '1'
azd ai agent delete $agent
az role assignment delete --ids $assignment.id
azd env remove '<unique-environment-name>'
Set-Location ..\..
. .\setup.ps1 -Demo Optimizer -Reset
```

Use the versions actually created if they differ. Delete the role assignment
only if you created it for this demo. Do not delete the shared project,
models, or telemetry resources. The reset clears episode session settings;
it does not delete Azure resources. Run offline setup checks from the episode
directory with `pwsh -File .\tests\setup.tests.ps1`.
