$ErrorActionPreference = 'Stop'
$setup = Join-Path $PSScriptRoot '..\setup.ps1'
$originalEndpoint = $env:AZURE_AI_PROJECT_ENDPOINT
$originalFoundryEndpoint = $env:FOUNDRY_PROJECT_ENDPOINT
$originalJudge = $env:DECISION_JUDGE_DEPLOYMENT
$originalModel = $env:AZURE_AI_MODEL_DEPLOYMENT_NAME
$externalKeys = @('EXTERNAL_AGENT_SUBSCRIPTION_ID', 'EXTERNAL_AGENT_RESOURCE_GROUP', 'EXTERNAL_AGENT_CONTAINER_APP',
    'TOOLS_AGENT_SUBSCRIPTION_ID', 'TOOLS_AGENT_RESOURCE_GROUP', 'TOOLS_AGENT_CONTAINER_APP')
$originalExternal = @{}
foreach ($key in $externalKeys) {
    $originalExternal[$key] = [Environment]::GetEnvironmentVariable($key)
}
$singleProject = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\demos\05-external-agents\SingleConsole\ExternalConsole.csproj'))
$loopProject = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\demos\05-external-agents\Console\ExternalToolsConsole.csproj'))
$secretStores = @{
    $singleProject = @{ UnrelatedSetting = 'keep-single' }
    $loopProject = @{ UnrelatedSetting = 'keep-loop' }
}
$secretCommands = [Collections.Generic.List[object]]::new()
$failSecretWrite = $false

# Simulate the CLI so offline tests never touch the current user's real secrets.
function dotnet {
    if ($args[0] -ne 'user-secrets') { throw 'Unexpected dotnet command.' }
    $target = [IO.Path]::GetFullPath($args[-1])
    $json = @($input) -join "`n"
    $script:secretCommands.Add(@{ Arguments = @($args); Input = $json; Project = $target })
    if ($script:failSecretWrite) {
        $global:LASTEXITCODE = 1
        return
    }
    if ($args[1] -eq 'set') {
        if ($args.Count -ne 4 -or $args[2] -ne '--project') { throw 'Secret values must be sent through stdin.' }
        $values = $json | ConvertFrom-Json -AsHashtable
        foreach ($key in $values.Keys) {
            $script:secretStores[$target][$key] = $values[$key]
        }
    }
    elseif ($args[1] -eq 'remove') {
        if ($args.Count -ne 5 -or $args[3] -ne '--project') { throw 'Unexpected user-secrets removal arguments.' }
        $script:secretStores[$target].Remove($args[2])
    }
    else { throw 'Unexpected user-secrets command.' }
    $global:LASTEXITCODE = 0
}

try {
    $env:AZURE_AI_PROJECT_ENDPOINT = 'original'
    $env:FOUNDRY_PROJECT_ENDPOINT = 'original'
    $env:DECISION_JUDGE_DEPLOYMENT = 'original'
    $env:AZURE_AI_MODEL_DEPLOYMENT_NAME = 'original-model'
    . $setup -Validate -ProjectEndpoint 'https://example.services.ai.azure.com/api/projects/demo' -JudgeDeployment 'judge'
    if ($env:AZURE_AI_PROJECT_ENDPOINT -ne 'original' -or $env:FOUNDRY_PROJECT_ENDPOINT -ne 'original' -or $env:DECISION_JUDGE_DEPLOYMENT -ne 'original') {
        throw 'Validation changed the environment.'
    }

    . $setup -Demo Voice -Validate -ProjectEndpoint 'https://example.test/api/projects/demo' -JudgeDeployment ''
    if ($env:AZURE_AI_PROJECT_ENDPOINT -ne 'original' -or $env:FOUNDRY_PROJECT_ENDPOINT -ne 'original' -or $env:DECISION_JUDGE_DEPLOYMENT -ne 'original') {
        throw 'Voice validation changed the environment.'
    }

    . $setup -Demo HostedTools -Validate -ProjectEndpoint 'https://example.test/api/projects/demo' -ModelDeployment 'model'
    if ($env:AZURE_AI_MODEL_DEPLOYMENT_NAME -ne 'original-model' -or $env:AZURE_AI_PROJECT_ENDPOINT -ne 'original') {
        throw 'Hosted tools validation changed the environment.'
    }
    $failed = $false
    try { . $setup -Demo HostedTools -ProjectEndpoint 'https://example.test/api/projects/demo' -ModelDeployment ' ' } catch { $failed = $true }
    if (-not $failed -or $env:AZURE_AI_MODEL_DEPLOYMENT_NAME -ne 'original-model') {
        throw 'Hosted tools accepted an empty model or changed the environment.'
    }
    . $setup -Demo HostedTools -ProjectEndpoint 'https://example.test/api/projects/demo' -ModelDeployment ' model '
    if ($env:AZURE_AI_MODEL_DEPLOYMENT_NAME -ne 'model' -or $env:FOUNDRY_PROJECT_ENDPOINT -ne 'https://example.test/api/projects/demo' -or $env:DECISION_JUDGE_DEPLOYMENT -ne 'original') {
        throw 'Hosted tools setup did not set its model or preserve the judge setting.'
    }

    . $setup -Demo Optimizer -Validate -ProjectEndpoint 'https://example.test/api/projects/demo' -ModelDeployment 'optimizer-model'
    if ($env:AZURE_AI_MODEL_DEPLOYMENT_NAME -ne 'model' -or $env:FOUNDRY_PROJECT_ENDPOINT -ne 'https://example.test/api/projects/demo') {
        throw 'Optimizer validation changed the environment.'
    }
    $failed = $false
    try { . $setup -Demo Optimizer -ProjectEndpoint 'https://example.test/api/projects/demo' -ModelDeployment ' ' } catch { $failed = $true }
    if (-not $failed -or $env:AZURE_AI_MODEL_DEPLOYMENT_NAME -ne 'model') {
        throw 'Optimizer accepted an empty model or changed the environment.'
    }
    . $setup -Demo Optimizer -ProjectEndpoint 'https://example.test/api/projects/optimizer/' -ModelDeployment ' optimizer-model '
    if ($env:AZURE_AI_MODEL_DEPLOYMENT_NAME -ne 'optimizer-model' -or $env:FOUNDRY_PROJECT_ENDPOINT -ne 'https://example.test/api/projects/optimizer' -or $env:DECISION_JUDGE_DEPLOYMENT -ne 'original') {
        throw 'Optimizer setup did not set its model or preserve the judge setting.'
    }
    . $setup -Demo Optimizer -Reset
    if ($env:AZURE_AI_MODEL_DEPLOYMENT_NAME -or $env:FOUNDRY_PROJECT_ENDPOINT) {
        throw 'Optimizer reset did not remove its session settings.'
    }
    $env:AZURE_AI_PROJECT_ENDPOINT = 'original'
    $env:FOUNDRY_PROJECT_ENDPOINT = 'original'
    $env:DECISION_JUDGE_DEPLOYMENT = 'original'
    $env:AZURE_AI_MODEL_DEPLOYMENT_NAME = 'original-model'

    $failed = $false
    try { . $setup -Validate -ProjectEndpoint 'http://example.test/api/projects/demo' -JudgeDeployment 'judge' }
    catch { $failed = $true }
    if (-not $failed) { throw 'Validation accepted a non-HTTPS endpoint.' }

    $failed = $false
    try { . $setup -ProjectEndpoint 'https://example.test/api/projects/demo' -JudgeDeployment ' ' }
    catch { $failed = $true }
    if (-not $failed -or $env:AZURE_AI_PROJECT_ENDPOINT -ne 'original') {
        throw 'Invalid configuration was accepted or partially applied.'
    }

    . $setup -Demo Voice -ProjectEndpoint 'https://example.test/api/projects/voice/' -JudgeDeployment ''
    if ($env:AZURE_AI_PROJECT_ENDPOINT -ne 'https://example.test/api/projects/voice' -or
        $env:FOUNDRY_PROJECT_ENDPOINT -ne 'https://example.test/api/projects/voice' -or
        $env:DECISION_JUDGE_DEPLOYMENT -ne 'original') {
        throw 'Voice setup did not preserve the judge setting.'
    }

    . $setup -ProjectEndpoint 'https://example.test/api/projects/demo/' -JudgeDeployment ' judge '
    if ($env:AZURE_AI_PROJECT_ENDPOINT -ne 'https://example.test/api/projects/demo' -or
        $env:DECISION_JUDGE_DEPLOYMENT -ne 'judge') {
        throw 'Setup did not apply normalized settings.'
    }
    $external = @{
        Demo = 'External'
        SubscriptionId = '00000000-0000-0000-0000-000000000001'
        ResourceGroup = 'rg-demo'
        RegisteredApp = 'demo-one'
        UnregisteredApp = 'demo-two'
    }
    . $setup -Validate @external
    if ($secretCommands.Count -ne 0) { throw 'Validation called the secrets CLI.' }
    foreach ($key in $externalKeys) {
        if ([Environment]::GetEnvironmentVariable($key) -ne $originalExternal[$key]) {
            throw "External validation changed $key."
        }
    }
    . $setup @external
    if ($secretCommands.Count -ne 2 -or
        $secretStores[$singleProject].EXTERNAL_AGENT_CONTAINER_APP -ne 'demo-one' -or
        $secretStores[$loopProject].TOOLS_AGENT_CONTAINER_APP -ne 'demo-two' -or
        $secretStores[$singleProject].EXTERNAL_AGENT_SUBSCRIPTION_ID -ne $external.SubscriptionId -or
        $secretStores[$loopProject].TOOLS_AGENT_RESOURCE_GROUP -ne 'rg-demo') {
        throw 'External setup did not save each project''s settings separately.'
    }
    foreach ($key in $externalKeys) {
        if ([Environment]::GetEnvironmentVariable($key) -ne $originalExternal[$key]) {
            throw "External setup still relies on changing the terminal setting $key."
        }
    }
    $external.UnregisteredApp = 'demo-one'
    $failed = $false
    try { . $setup @external } catch { $failed = $true }
    if (-not $failed -or $secretCommands.Count -ne 2) {
        throw 'External setup accepted duplicate targets or wrote secrets before validating.'
    }

    $external.UnregisteredApp = 'demo-two'
    $failSecretWrite = $true
    $failed = $false
    try { . $setup @external } catch { $failed = $true }
    $failSecretWrite = $false
    if (-not $failed -or $secretCommands.Count -ne 3) {
        throw 'External setup ignored a CLI failure or continued to another project.'
    }
    $failed = $false
    try { . $setup -Reset -Validate } catch { $failed = $true }
    if (-not $failed -or $secretCommands.Count -ne 3) {
        throw 'Reset with validation wrote secrets.'
    }

    . $setup -Demo Voice -Reset
    if ($secretCommands.Count -ne 3 -or $secretStores[$singleProject].EXTERNAL_AGENT_CONTAINER_APP -ne 'demo-one') {
        throw 'Resetting another demo changed external console secrets.'
    }
    $failSecretWrite = $true
    $failed = $false
    try { . $setup -Demo External -Reset } catch { $failed = $true }
    $failSecretWrite = $false
    if (-not $failed -or $secretCommands.Count -ne 4) {
        throw 'Reset ignored a secrets CLI failure or continued removing keys.'
    }
    . $setup -Reset
    if ($secretCommands.Count -ne 10 -or
        $secretStores[$singleProject].Count -ne 1 -or $secretStores[$loopProject].Count -ne 1 -or
        $secretStores[$singleProject].UnrelatedSetting -ne 'keep-single' -or
        $secretStores[$loopProject].UnrelatedSetting -ne 'keep-loop') {
        throw 'Reset did not remove only the console-owned secrets.'
    }
    if ($env:AZURE_AI_PROJECT_ENDPOINT -or $env:FOUNDRY_PROJECT_ENDPOINT -or $env:DECISION_JUDGE_DEPLOYMENT -or $env:AZURE_AI_MODEL_DEPLOYMENT_NAME) {
        throw 'Reset did not remove episode settings.'
    }
    foreach ($key in $externalKeys) {
        if ([Environment]::GetEnvironmentVariable($key)) { throw "Reset did not remove $key." }
    }
    Write-Host 'All episode setup tests passed.'
}
finally {
    $env:AZURE_AI_PROJECT_ENDPOINT = $originalEndpoint
    $env:FOUNDRY_PROJECT_ENDPOINT = $originalFoundryEndpoint
    $env:DECISION_JUDGE_DEPLOYMENT = $originalJudge
    $env:AZURE_AI_MODEL_DEPLOYMENT_NAME = $originalModel
    foreach ($key in $externalKeys) {
        [Environment]::SetEnvironmentVariable($key, $originalExternal[$key])
    }
}
