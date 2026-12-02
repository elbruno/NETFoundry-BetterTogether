$ErrorActionPreference = 'Stop'
$setup = Join-Path $PSScriptRoot '..\setup.ps1'
$originalEndpoint = $env:AZURE_AI_PROJECT_ENDPOINT
$originalFoundryEndpoint = $env:FOUNDRY_PROJECT_ENDPOINT
$originalJudge = $env:DECISION_JUDGE_DEPLOYMENT

try {
    $env:AZURE_AI_PROJECT_ENDPOINT = 'original'
    $env:FOUNDRY_PROJECT_ENDPOINT = 'original'
    $env:DECISION_JUDGE_DEPLOYMENT = 'original'
    . $setup -Validate -ProjectEndpoint 'https://example.services.ai.azure.com/api/projects/demo' -JudgeDeployment 'judge'
    if ($env:AZURE_AI_PROJECT_ENDPOINT -ne 'original' -or $env:FOUNDRY_PROJECT_ENDPOINT -ne 'original' -or $env:DECISION_JUDGE_DEPLOYMENT -ne 'original') {
        throw 'Validation changed the environment.'
    }

    . $setup -Demo Voice -Validate -ProjectEndpoint 'https://example.test/api/projects/demo' -JudgeDeployment ''
    if ($env:AZURE_AI_PROJECT_ENDPOINT -ne 'original' -or $env:FOUNDRY_PROJECT_ENDPOINT -ne 'original' -or $env:DECISION_JUDGE_DEPLOYMENT -ne 'original') {
        throw 'Voice validation changed the environment.'
    }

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
    . $setup -Reset
    if ($env:AZURE_AI_PROJECT_ENDPOINT -or $env:FOUNDRY_PROJECT_ENDPOINT -or $env:DECISION_JUDGE_DEPLOYMENT) {
        throw 'Reset did not remove episode settings.'
    }
    Write-Host 'All episode setup tests passed.'
}
finally {
    $env:AZURE_AI_PROJECT_ENDPOINT = $originalEndpoint
    $env:FOUNDRY_PROJECT_ENDPOINT = $originalFoundryEndpoint
    $env:DECISION_JUDGE_DEPLOYMENT = $originalJudge
}
