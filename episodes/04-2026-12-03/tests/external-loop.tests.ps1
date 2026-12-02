$ErrorActionPreference = 'Stop'
$demo = Join-Path $PSScriptRoot '..\demos\05-external-agents'
$agentProject = Join-Path $demo 'Agent\ExternalToolsAgent.csproj'
$consoleProject = Join-Path $demo 'Console\ExternalToolsConsole.csproj'
dotnet build $agentProject --nologo -v quiet
if ($LASTEXITCODE -ne 0) { throw 'Agent build failed.' }
dotnet build $consoleProject --nologo -v quiet
if ($LASTEXITCODE -ne 0) { throw 'Console build failed.' }
$agentDll = Join-Path $demo 'Agent\bin\Debug\net10.0\ExternalAgent.dll'
$consoleDll = Join-Path $demo 'Console\bin\Debug\net10.0\ExternalToolsConsole.dll'
$dotnet = (Get-Command dotnet -CommandType Application).Source
$listener = [Net.HttpListener]::new()
$listener.Prefixes.Add('http://127.0.0.1:8080/')
$process = $null
$temporary = Join-Path ([IO.Path]::GetTempPath()) "external-loop-test-$([Guid]::NewGuid().ToString('N'))"
try {
    # This loop branch must work without any Azure identity, model, or telemetry configuration.
    $listener.Start()
    $start = [Diagnostics.ProcessStartInfo]::new($dotnet)
    $start.UseShellExecute = $false
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.ArgumentList.Add($agentDll)
    $start.ArgumentList.Add('--invoke-loop')
    $process = [Diagnostics.Process]::Start($start)
    $process.StandardInput.Close()
    $errors = $process.StandardError.ReadToEndAsync()
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $previousResponse = $null
    foreach ($scenario in @('sum', 'both', 'order', 'returns')) {
        $context = $listener.GetContextAsync().WaitAsync([TimeSpan]::FromSeconds(25)).GetAwaiter().GetResult()
        $arrival = $timer.Elapsed.TotalSeconds
        if ($null -ne $previousResponse -and $arrival - $previousResponse -lt 9.8) {
            throw 'The next request arrived before the ten-second post-response pause.'
        }
        $reader = [IO.StreamReader]::new($context.Request.InputStream)
        $request = $reader.ReadToEnd() | ConvertFrom-Json
        $reader.Dispose()
        if ($context.Request.Url.AbsolutePath -ne '/invoke' -or $request.scenario -ne $scenario) {
            throw "Unexpected invocation; expected $scenario."
        }
        $json = @{ prompt = $scenario; response = 'offline reply'; traceId = ('a' * 32) } | ConvertTo-Json -Compress
        $bytes = [Text.Encoding]::UTF8.GetBytes($json)
        $context.Response.ContentType = 'application/json'
        $context.Response.ContentLength64 = $bytes.Length
        $context.Response.OutputStream.Write($bytes)
        $context.Response.Close()
        $previousResponse = $timer.Elapsed.TotalSeconds
        $progress = $process.StandardOutput.ReadLineAsync().WaitAsync([TimeSpan]::FromSeconds(5)).GetAwaiter().GetResult()
        $reply = $process.StandardOutput.ReadLineAsync().WaitAsync([TimeSpan]::FromSeconds(5)).GetAwaiter().GetResult() | ConvertFrom-Json
        if ($progress -ne "[agent] Sending $scenario..." -or $reply.prompt -ne $scenario) {
            throw 'The agent did not stream each response before the next request.'
        }
    }
    $process.Kill($true)
    $process.WaitForExit()
    if ($errors.GetAwaiter().GetResult()) { throw 'The offline loop wrote unexpected errors.' }
    $process.Dispose()
    $process = $null

    $start = [Diagnostics.ProcessStartInfo]::new($dotnet)
    $start.UseShellExecute = $false
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in @($agentDll, '--invoke', 'billing')) { $start.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::Start($start)
    $process.StandardInput.Close()
    $context = $listener.GetContextAsync().WaitAsync([TimeSpan]::FromSeconds(10)).GetAwaiter().GetResult()
    $reader = [IO.StreamReader]::new($context.Request.InputStream)
    $request = $reader.ReadToEnd() | ConvertFrom-Json
    $reader.Dispose()
    if ($request.scenario -ne 'billing') { throw 'Single-invocation mode changed its scenario.' }
    $json = '{"prompt":"billing","response":"offline single reply","traceId":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}'
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    $context.Response.ContentLength64 = $bytes.Length
    $context.Response.OutputStream.Write($bytes)
    $context.Response.Close()
    if (-not $process.WaitForExit(5000) -or $process.ExitCode -ne 0) { throw 'Single invocation did not exit promptly.' }
    $reply = $process.StandardOutput.ReadToEnd() | ConvertFrom-Json
    if ($reply.response -ne 'offline single reply') { throw 'Single invocation did not return its JSON reply.' }
    $process.Dispose()
    $process = $null
    $listener.Stop()

    if ($IsWindows) {
        # A fake CLI and isolated APPDATA keep the client test offline and away from real User Secrets.
        [IO.Directory]::CreateDirectory($temporary) | Out-Null
        $store = Join-Path $temporary 'Microsoft\UserSecrets\netfoundry-episode04-external-tools-console'
        [IO.Directory]::CreateDirectory($store) | Out-Null
        [IO.File]::WriteAllText((Join-Path $store 'secrets.json'), (@{
            TOOLS_AGENT_CONTAINER_APP = 'offline-app'
            TOOLS_AGENT_RESOURCE_GROUP = 'offline-group'
            TOOLS_AGENT_SUBSCRIPTION_ID = '00000000-0000-0000-0000-000000000001'
        } | ConvertTo-Json))
        [IO.File]::WriteAllText((Join-Path $temporary 'az.cmd'), @'
@echo off
echo %* >> "%FAKE_AZ_CALLS%"
echo [agent] Sending sum...
echo {"prompt":"sum","response":"42","traceId":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}
if "%FAKE_AZ_EXIT%"=="7" echo Deliberate offline CLI failure 1>&2
exit /b %FAKE_AZ_EXIT%
'@)
        foreach ($exitCode in @(0, 7)) {
            $calls = Join-Path $temporary "calls-$exitCode.txt"
            $start = [Diagnostics.ProcessStartInfo]::new($dotnet)
            $start.UseShellExecute = $false
            $start.RedirectStandardInput = $true
            $start.RedirectStandardOutput = $true
            $start.RedirectStandardError = $true
            $start.ArgumentList.Add($consoleDll)
            $start.ArgumentList.Add('--once')
            $start.Environment['APPDATA'] = $temporary
            $start.Environment['PATH'] = "$temporary;$env:PATH"
            $start.Environment['FAKE_AZ_CALLS'] = $calls
            $start.Environment['FAKE_AZ_EXIT'] = "$exitCode"
            $process = [Diagnostics.Process]::Start($start)
            $process.StandardInput.Close()
            $output = $process.StandardOutput.ReadToEndAsync()
            $errors = $process.StandardError.ReadToEndAsync()
            if (-not $process.WaitForExit(15000)) { throw 'Offline console test hung.' }
            $text = $output.GetAwaiter().GetResult()
            $errorText = $errors.GetAwaiter().GetResult()
            if (@(Get-Content $calls).Count -ne 1 -or $text -notmatch 'Trace ID: a{32}') {
                throw 'The console did not consume the streamed reply through one CLI invocation.'
            }
            if (($exitCode -eq 0 -and $process.ExitCode -ne 0) -or
                ($exitCode -eq 7 -and ($process.ExitCode -eq 0 -or $errorText -notmatch 'Deliberate offline CLI failure'))) {
                throw 'The console did not preserve the CLI failure after a streamed reply.'
            }
            $process.Dispose()
            $process = $null
        }
    }
    Write-Host 'External loop offline tests passed: scenario cycle, streaming, ten-second pause, and CLI failures.'
}
finally {
    if ($null -ne $process) {
        if (-not $process.HasExited) { $process.Kill($true) }
        $process.WaitForExit()
        $process.Dispose()
    }
    $listener.Close()
    if ([IO.Directory]::Exists($temporary)) { [IO.Directory]::Delete($temporary, $true) }
}
