param(
    [switch] $Validate,
    [switch] $Reset,
    [ValidateSet('All', 'Judge', 'Voice', 'External')]
    [string] $Demo = 'All',
    [string] $ProjectEndpoint = $env:AZURE_AI_PROJECT_ENDPOINT,
    [string] $JudgeDeployment = $env:DECISION_JUDGE_DEPLOYMENT,
    [string] $SubscriptionId = $env:TOOLS_AGENT_SUBSCRIPTION_ID,
    [string] $ResourceGroup = $env:TOOLS_AGENT_RESOURCE_GROUP,
    [string] $RegisteredApp = $env:EXTERNAL_AGENT_CONTAINER_APP,
    [string] $UnregisteredApp = $env:TOOLS_AGENT_CONTAINER_APP
)

$externalSettings = @{
    EXTERNAL_AGENT_SUBSCRIPTION_ID = $SubscriptionId
    EXTERNAL_AGENT_RESOURCE_GROUP = $ResourceGroup
    EXTERNAL_AGENT_CONTAINER_APP = $RegisteredApp
    TOOLS_AGENT_SUBSCRIPTION_ID = $SubscriptionId
    TOOLS_AGENT_RESOURCE_GROUP = $ResourceGroup
    TOOLS_AGENT_CONTAINER_APP = $UnregisteredApp
}

if ($Reset) {
    if ($Validate) { throw 'Choose either -Validate or -Reset.' }
    Remove-Item Env:AZURE_AI_PROJECT_ENDPOINT -ErrorAction SilentlyContinue
    Remove-Item Env:FOUNDRY_PROJECT_ENDPOINT -ErrorAction SilentlyContinue
    Remove-Item Env:DECISION_JUDGE_DEPLOYMENT -ErrorAction SilentlyContinue
    foreach ($key in $externalSettings.Keys) {
        Remove-Item "Env:$key" -ErrorAction SilentlyContinue
    }
    Write-Host 'Episode settings removed from this PowerShell session.'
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
        foreach ($key in $externalSettings.Keys) {
            Set-Item "Env:$key" $externalSettings[$key]
        }
    }
    Write-Host $(if ($Validate) { 'External agent settings have valid shapes. No changes were made.' } else { 'External agent settings are available in this PowerShell session.' })
    return
}

$uri = $null
if (-not [Uri]::TryCreate($ProjectEndpoint, [UriKind]::Absolute, [ref] $uri) -or
    $uri.Scheme -ne 'https' -or
    $uri.AbsolutePath -notmatch '^/api/projects/[^/]+/?$' -or
    $uri.UserInfo -or $uri.Query -or $uri.Fragment) {
    throw 'ProjectEndpoint must be an HTTPS Foundry project URL ending in /api/projects/<project>.'
}
if ($Demo -ne 'Voice' -and [string]::IsNullOrWhiteSpace($JudgeDeployment)) {
    throw 'JudgeDeployment must name an existing Microsoft-Decision-1 deployment.'
}

if ($Validate) {
    Write-Host 'Episode settings have valid shapes. No local or Azure resources were changed.'
    return
}

$env:AZURE_AI_PROJECT_ENDPOINT = $uri.AbsoluteUri.TrimEnd('/')
if ($Demo -ne 'Judge') {
    $env:FOUNDRY_PROJECT_ENDPOINT = $env:AZURE_AI_PROJECT_ENDPOINT
}
if ($Demo -ne 'Voice') {
    $env:DECISION_JUDGE_DEPLOYMENT = $JudgeDeployment.Trim()
}
Write-Host 'Episode settings are available in this PowerShell session.'
