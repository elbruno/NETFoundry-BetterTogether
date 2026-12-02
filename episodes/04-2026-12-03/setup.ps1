param(
    [switch] $Validate,
    [switch] $Reset,
    [ValidateSet('All', 'Judge', 'Voice')]
    [string] $Demo = 'All',
    [string] $ProjectEndpoint = $env:AZURE_AI_PROJECT_ENDPOINT,
    [string] $JudgeDeployment = $env:DECISION_JUDGE_DEPLOYMENT
)

if ($Reset) {
    if ($Validate) { throw 'Choose either -Validate or -Reset.' }
    Remove-Item Env:AZURE_AI_PROJECT_ENDPOINT -ErrorAction SilentlyContinue
    Remove-Item Env:FOUNDRY_PROJECT_ENDPOINT -ErrorAction SilentlyContinue
    Remove-Item Env:DECISION_JUDGE_DEPLOYMENT -ErrorAction SilentlyContinue
    Write-Host 'Episode settings removed from this PowerShell session.'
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
