// Goal: continuously invoke a private Container App and print trace IDs for Foundry.
// A: Cycle through fixed prompts. B: Print each answer. C: Wait two seconds or stop with Q.
using System.Diagnostics;
using System.Text.Json;
using System.Text.RegularExpressions;

bool once = args is ["--once"];
if (!once && (args.Length != 0 || Console.IsInputRedirected))
    throw new ArgumentException("Run interactively or pass --once.");

string app = RequiredName("TOOLS_AGENT_CONTAINER_APP");
string group = RequiredName("TOOLS_AGENT_RESOURCE_GROUP");
if (!Guid.TryParseExact(Environment.GetEnvironmentVariable("TOOLS_AGENT_SUBSCRIPTION_ID"), "D", out Guid subscription))
    throw new InvalidOperationException("Set TOOLS_AGENT_SUBSCRIPTION_ID to a subscription GUID.");

using CancellationTokenSource stop = new();
using CancellationTokenSource finished = new();
Task keyboard = once ? Task.CompletedTask : WatchKeyboard(finished.Token);
string[] scenarios = ["sum", "both", "order", "returns"];
int index = 0;
try
{
    while (!stop.IsCancellationRequested)
    {
        Console.WriteLine($"\n[{DateTimeOffset.Now:T}] Sending {scenarios[index]}...");
        using JsonDocument reply = await Invoke(scenarios[index], stop.Token);
        JsonElement row = reply.RootElement;
        Console.WriteLine($"Question: {row.GetProperty("prompt").GetString()}");
        Console.WriteLine($"Agent:    {row.GetProperty("response").GetString()}");
        Console.WriteLine($"Trace ID: {row.GetProperty("traceId").GetString()}");
        if (once)
            break;
        index = (index + 1) % scenarios.Length;
        await Task.Delay(TimeSpan.FromSeconds(2), stop.Token);
    }
}
catch (OperationCanceledException) when (stop.IsCancellationRequested)
{
    Console.WriteLine("Stopped.");
}
finally
{
    await finished.CancelAsync();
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

async Task<JsonDocument> Invoke(string scenario, CancellationToken cancellationToken)
{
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
        "--subscription", subscription.ToString(), "--command", $"dotnet /app/ExternalAgent.dll --invoke {scenario}",
        "--only-show-errors"
    })
        start.ArgumentList.Add(argument);

    using Process process = Process.Start(start) ?? throw new InvalidOperationException("Could not start Azure CLI.");
    Task<string> stdout = process.StandardOutput.ReadToEndAsync();
    Task<string> stderr = process.StandardError.ReadToEndAsync();
    using CancellationTokenSource deadline = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
    deadline.CancelAfter(TimeSpan.FromSeconds(90));
    try
    {
        await process.WaitForExitAsync(deadline.Token);
    }
    catch (OperationCanceledException) when (deadline.IsCancellationRequested)
    {
        try { process.Kill(entireProcessTree: true); }
        catch (InvalidOperationException) when (process.HasExited) { }
        cancellationToken.ThrowIfCancellationRequested();
        throw new TimeoutException("Azure CLI did not finish within 90 seconds.");
    }
    string errors = await stderr;
    string[] lines = (await stdout).Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
        .Where(line => line.StartsWith('{')).ToArray();
    if (process.ExitCode != 0 || lines.Length != 1)
        throw new InvalidOperationException($"Azure CLI did not return one agent reply (exit code {process.ExitCode}). {errors}");
    return JsonDocument.Parse(lines[0]);
}

static string RequiredName(string key) =>
    Environment.GetEnvironmentVariable(key) is { } value && Regex.IsMatch(value, @"\A[a-zA-Z0-9._-]+\z")
        ? value : throw new InvalidOperationException($"Set {key} to a valid Azure resource name.");
