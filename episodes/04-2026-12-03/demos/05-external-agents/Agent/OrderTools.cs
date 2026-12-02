// Goal: expose deterministic demo tools through the local MCP server.
// A: Add numbers. B: Look up a fictional order. C: Return fictional policies.
using System.ComponentModel;
using ModelContextProtocol.Server;

[McpServerToolType]
sealed class OrderTools
{
    [McpServerTool(Name = "add_numbers"), Description("Add two integers and return their sum.")]
    public static long AddNumbers(int a, int b) => (long)a + b;

    [McpServerTool(Name = "lookup_order"), Description("Look up the delivery status of a fictional order.")]
    public static string LookupOrder([Description("The fictional order ID, such as DEMO-104.")] string orderId) =>
        orderId switch
        {
            "DEMO-104" => "DEMO-104 shipped and is expected Friday.",
            "DEMO-205" => "DEMO-205 was delivered yesterday.",
            _ => "That order ID is not in the fictional catalog."
        };

    [McpServerTool(Name = "lookup_return_policy"), Description("Look up the fictional store's return policy.")]
    public static string LookupReturnPolicy() => "Unused items can be returned within 30 days of delivery.";

    [McpServerTool(Name = "lookup_support_policy"), Description("Look up fictional account, password and billing support guidance.")]
    public static string LookupSupportPolicy() =>
        "Use the account recovery page for locked accounts and the billing support page for billing. Never send your password to support.";
}
