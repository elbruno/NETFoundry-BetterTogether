param(
    [switch] $Validate,
    [switch] $Reset,
    [ValidateSet('All', 'Judge', 'Voice', 'HostedTools', 'Optimizer', 'External')]
    [string] $Demo = 'All',
    [string] $ProjectEndpoint = $env:AZURE_AI_PROJECT_ENDPOINT,
    [string] $JudgeDeployment = $env:DECISION_JUDGE_DEPLOYMENT,
    [string] $ModelDeployment = $env:AZURE_AI_MODEL_DEPLOYMENT_NAME,
    [string] $SubscriptionId = $env:TOOLS_AGENT_SUBSCRIPTION_ID,
    [string] $ResourceGroup = $env:TOOLS_AGENT_RESOURCE_GROUP,
    [string] $RegisteredApp = $env:EXTERNAL_AGENT_CONTAINER_APP,
    [string] $UnregisteredApp = $env:TOOLS_AGENT_CONTAINER_APP
)

$externalProjects = @(
    @{
        Path = Join-Path $PSScriptRoot 'demos\05-external-agents\SingleConsole\ExternalConsole.csproj'
        Settings = @{
            EXTERNAL_AGENT_SUBSCRIPTION_ID = $SubscriptionId
            EXTERNAL_AGENT_RESOURCE_GROUP = $ResourceGroup
            EXTERNAL_AGENT_CONTAINER_APP = $RegisteredApp
        }
    },
    @{
        Path = Join-Path $PSScriptRoot 'demos\05-external-agents\Console\ExternalToolsConsole.csproj'
        Settings = @{
            TOOLS_AGENT_SUBSCRIPTION_ID = $SubscriptionId
            TOOLS_AGENT_RESOURCE_GROUP = $ResourceGroup
            TOOLS_AGENT_CONTAINER_APP = $UnregisteredApp
        }
    }
)

if ($Reset) {
    if ($Validate) { throw 'Choose either -Validate or -Reset.' }
    if ($Demo -in @('All', 'External')) {
        Get-Command dotnet -ErrorAction Stop | Out-Null
        foreach ($project in $externalProjects) {
            foreach ($key in $project.Settings.Keys) {
                dotnet user-secrets remove $key --project $project.Path | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    throw "Could not remove console settings from $($project.Path) (exit code $LASTEXITCODE)."
                }
            }
        }
    }
    Remove-Item Env:AZURE_AI_PROJECT_ENDPOINT -ErrorAction SilentlyContinue
    Remove-Item Env:FOUNDRY_PROJECT_ENDPOINT -ErrorAction SilentlyContinue
    Remove-Item Env:DECISION_JUDGE_DEPLOYMENT -ErrorAction SilentlyContinue
    if ($Demo -in @('All', 'HostedTools', 'Optimizer')) {
        Remove-Item Env:AZURE_AI_MODEL_DEPLOYMENT_NAME -ErrorAction SilentlyContinue
    }
    foreach ($project in $externalProjects) {
        foreach ($key in $project.Settings.Keys) {
            Remove-Item "Env:$key" -ErrorAction SilentlyContinue
        }
    }
    Write-Host 'Selected console user secrets and episode environment settings removed. Azure resources were not changed.'
    return
}

if ($Demo -eq 'External') {
    $subscription = [Guid]::Empty
    if (-not [Guid]::TryParseExact($SubscriptionId, 'D', [ref] $subscription)) {
        throw 'SubscriptionId must be an Azure subscription GUID.'
    }
    if ($ResourceGroup -notmatch '\A[a-zA-Z0-9._-]+\z' -or
        $RegisteredApp -cnotmatch '\A[a-z][a-z0-9-]*[a-z0-9]\z' -or
        $UnregisteredApp -cnotmatch '\A[a-z][a-z0-9-]*[a-z0-9]\z' -or
        $RegisteredApp -eq $UnregisteredApp) {
        throw 'Provide a resource group and two distinct Container App names.'
    }
    if (-not $Validate) {
        Get-Command dotnet -ErrorAction Stop | Out-Null
        foreach ($project in $externalProjects) {
            $project.Settings | ConvertTo-Json -Compress | dotnet user-secrets set --project $project.Path | Out-Null
            if ($LASTEXITCODE -ne 0) {
                throw "Could not save console settings to $($project.Path) (exit code $LASTEXITCODE)."
            }
        }
    }
    Write-Host $(if ($Validate) { 'External agent settings have valid shapes. No changes were made.' } else { 'Saved settings in each console project''s .NET User Secrets. New terminals can use cd and dotnet run without setup.' })
    return
}

$uri = $null
if (-not [Uri]::TryCreate($ProjectEndpoint, [UriKind]::Absolute, [ref] $uri) -or
    $uri.Scheme -ne 'https' -or
    $uri.AbsolutePath -notmatch '^/api/projects/[^/]+/?$' -or
    $uri.UserInfo -or $uri.Query -or $uri.Fragment) {
    throw 'ProjectEndpoint must be an HTTPS Foundry project URL ending in /api/projects/<project>.'
}
if ($Demo -in @('All', 'Judge') -and [string]::IsNullOrWhiteSpace($JudgeDeployment)) {
    throw 'JudgeDeployment must name an existing Microsoft-Decision-1 deployment.'
}
if ($Demo -in @('HostedTools', 'Optimizer') -and [string]::IsNullOrWhiteSpace($ModelDeployment)) {
    throw 'ModelDeployment must name an existing tool-capable model deployment.'
}

if ($Validate) {
    Write-Host 'Episode settings have valid shapes. No local or Azure resources were changed.'
    return
}

$env:AZURE_AI_PROJECT_ENDPOINT = $uri.AbsoluteUri.TrimEnd('/')
if ($Demo -ne 'Judge') {
    $env:FOUNDRY_PROJECT_ENDPOINT = $env:AZURE_AI_PROJECT_ENDPOINT
}
if ($Demo -in @('All', 'Judge')) {
    $env:DECISION_JUDGE_DEPLOYMENT = $JudgeDeployment.Trim()
}
if ($Demo -in @('HostedTools', 'Optimizer') -or ($Demo -eq 'All' -and -not [string]::IsNullOrWhiteSpace($ModelDeployment))) {
    $env:AZURE_AI_MODEL_DEPLOYMENT_NAME = $ModelDeployment.Trim()
}
Write-Host 'Episode settings are available in this PowerShell session.'
