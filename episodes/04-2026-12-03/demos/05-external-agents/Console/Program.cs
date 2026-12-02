// Goal: stream tool-using agent replies through one private Container Apps exec session.
// A: Open one session. B: Print each answer and trace ID. C: Stop with Q.
using System.Diagnostics;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.Extensions.Configuration;

bool once = args is ["--once"];
if (!once && (args.Length != 0 || Console.IsInputRedirected))
    throw new ArgumentException("Run interactively or pass --once.");

IConfiguration configuration = new ConfigurationBuilder().AddUserSecrets<Program>(optional: true).Build();
string app = RequiredName("TOOLS_AGENT_CONTAINER_APP");
string group = RequiredName("TOOLS_AGENT_RESOURCE_GROUP");
if (!Guid.TryParseExact(configuration["TOOLS_AGENT_SUBSCRIPTION_ID"], "D", out Guid subscription))
    throw new InvalidOperationException("Set TOOLS_AGENT_SUBSCRIPTION_ID in project user secrets using the episode setup.ps1 script.");

ProcessStartInfo start = new()
{
    FileName = OperatingSystem.IsWindows() ? "cmd.exe" : "az",
    UseShellExecute = false,
    RedirectStandardOutput = true,
    RedirectStandardError = true
};
if (OperatingSystem.IsWindows())
    foreach (string argument in new[] { "/d", "/s", "/c", "az" })
        start.ArgumentList.Add(argument);
foreach (string argument in new[]
{
    "containerapp", "exec", "--name", app, "--resource-group", group,
    "--subscription", subscription.ToString(), "--command",
    once ? "dotnet /app/ExternalAgent.dll --invoke sum" : "dotnet /app/ExternalAgent.dll --invoke-loop",
    "--only-show-errors"
})
    start.ArgumentList.Add(argument);

using Process process = Process.Start(start) ?? throw new InvalidOperationException("Could not start Azure CLI.");
Task<string> stderr = process.StandardError.ReadToEndAsync();
using CancellationTokenSource stop = new();
using CancellationTokenSource finished = new();
Task keyboard = once ? Task.CompletedTask : WatchKeyboard(finished.Token);
int replies = 0;
bool remoteStopped = false;
try
{
    while (true)
    {
        using CancellationTokenSource deadline = CancellationTokenSource.CreateLinkedTokenSource(stop.Token);
        deadline.CancelAfter(TimeSpan.FromSeconds(90));
        string? line;
        try
        {
            line = await process.StandardOutput.ReadLineAsync(deadline.Token);
            if (line is null)
                await process.WaitForExitAsync(deadline.Token);
        }
        catch (OperationCanceledException) when (!stop.IsCancellationRequested)
        {
            throw new TimeoutException("Azure CLI did not produce output within 90 seconds.");
        }
        if (line is null)
        {
            string errors = await stderr;
            if (process.ExitCode != 0 || (!remoteStopped && replies == 0) || (once && replies != 1))
                throw new InvalidOperationException($"Azure CLI ended without the expected agent replies (exit code {process.ExitCode}). {errors}");
            break;
        }
        line = line.Trim();
        if (line.StartsWith("[agent] ", StringComparison.Ordinal))
        {
            remoteStopped |= line == "[agent] Stopped.";
            Console.WriteLine($"\n[{DateTimeOffset.Now:T}] {line["[agent] ".Length..]}");
            continue;
        }
        if (!line.StartsWith('{'))
            continue;
        using JsonDocument reply = JsonDocument.Parse(line);
        JsonElement row = reply.RootElement;
        Console.WriteLine($"Question: {row.GetProperty("prompt").GetString()}");
        Console.WriteLine($"Agent:    {row.GetProperty("response").GetString()}");
        Console.WriteLine($"Trace ID: {row.GetProperty("traceId").GetString()}");
        replies++;
    }
}
catch (OperationCanceledException) when (stop.IsCancellationRequested)
{
    Console.WriteLine("Stopped.");
}
finally
{
    await finished.CancelAsync();
    try
    {
        if (!process.HasExited)
            process.Kill(entireProcessTree: true);
    }
    catch (InvalidOperationException) when (process.HasExited) { }
    await process.WaitForExitAsync();
    await stderr;
    await keyboard;
}

async Task WatchKeyboard(CancellationToken done)
{
    Console.WriteLine("Press Q to stop.");
    while (!done.IsCancellationRequested)
    {
        if (Console.KeyAvailable && Console.ReadKey(intercept: true).Key == ConsoleKey.Q)
        {
            await stop.CancelAsync();
            return;
        }
        await Task.Delay(100);
    }
}

string RequiredName(string key) =>
    configuration[key] is { } value && Regex.IsMatch(value, @"\A[a-zA-Z0-9._-]+\z")
        ? value : throw new InvalidOperationException($"Set {key} in project user secrets using the episode setup.ps1 script.");
