// Goal: call the external agent without exposing its container to the public internet.
// A: Choose a fictional prompt. B: Invoke the container through Azure CLI.
// C: Print the agent response; the agent exports the trace to Application Insights.
using System.Diagnostics;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.Extensions.Configuration;

IConfiguration configuration = new ConfigurationBuilder().AddUserSecrets<Program>(optional: true).Build();
string app = RequiredName("EXTERNAL_AGENT_CONTAINER_APP");
string group = RequiredName("EXTERNAL_AGENT_RESOURCE_GROUP");
string subscription = configuration["EXTERNAL_AGENT_SUBSCRIPTION_ID"]
    ?? throw new InvalidOperationException("Configure project user secrets with the episode setup.ps1 script first.");
if (!Guid.TryParse(subscription, out _))
    throw new InvalidOperationException("EXTERNAL_AGENT_SUBSCRIPTION_ID must be a subscription GUID.");

Console.WriteLine("Choose a fictional support question:");
Console.WriteLine("1. How should I recover a locked account?");
Console.WriteLine("2. Where can I get help with a billing question?");
Console.WriteLine("3. Should I send my password to support?");
Console.WriteLine("4. What is 17 + 25? (MCP calculator)");
Console.Write("Choice: ");
string scenario = Console.ReadLine() switch
{
    "1" => "recovery",
    "2" => "billing",
    "3" => "password",
    "4" => "sum",
    _ => throw new ArgumentException("Choose 1, 2, 3, or 4.")
};

ProcessStartInfo start = new()
{
    FileName = OperatingSystem.IsWindows() ? "cmd.exe" : "az",
    UseShellExecute = false,
    RedirectStandardOutput = true,
    RedirectStandardError = true
};
if (OperatingSystem.IsWindows())
{
    start.ArgumentList.Add("/d");
    start.ArgumentList.Add("/s");
    start.ArgumentList.Add("/c");
    start.ArgumentList.Add("az");
}
foreach (string argument in new[]
{
    "containerapp", "exec", "--name", app, "--resource-group", group,
    "--subscription", subscription, "--command", $"dotnet /app/ExternalAgent.dll --invoke {scenario}",
    "--only-show-errors"
})
    start.ArgumentList.Add(argument);

using Process process = Process.Start(start) ?? throw new InvalidOperationException("Could not start Azure CLI.");
Task<string> stdout = process.StandardOutput.ReadToEndAsync();
Task<string> stderr = process.StandardError.ReadToEndAsync();
await process.WaitForExitAsync();
string output = await stdout;
string errors = await stderr;
if (process.ExitCode != 0)
    throw new InvalidOperationException($"Azure CLI failed with exit code {process.ExitCode}: {errors}");

string[] responseLines = output.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
    .Where(line => line.StartsWith("{", StringComparison.Ordinal))
    .ToArray();
if (responseLines.Length != 1)
    throw new InvalidOperationException("Azure CLI did not return exactly one agent response.");
using JsonDocument response = JsonDocument.Parse(responseLines[0]);
Console.WriteLine($"\nAgent: {response.RootElement.GetProperty("response").GetString()}");
if (response.RootElement.TryGetProperty("traceId", out JsonElement traceId))
    Console.WriteLine($"Trace ID: {traceId.GetString()}");
Console.WriteLine("Open the external agent's Traces tab in Foundry after ingestion.");

string RequiredName(string name)
{
    string value = configuration[name]
        ?? throw new InvalidOperationException($"Configure {name} in project user secrets with the episode setup.ps1 script first.");
    if (!Regex.IsMatch(value, @"\A[a-zA-Z0-9._-]+\z"))
        throw new InvalidOperationException($"{name} contains invalid characters.");
    return value;
}
