// Goal: look up fictional orders using typed or spoken-digit identifiers.
// A: Normalize the identifier. B: Return only known fictional order details.
using System;
using System.Linq;
using System.Text.RegularExpressions;

public static class OrderLookup
{
    public static string Lookup(string orderId)
    {
        string normalized = string.Concat(
            Regex.Matches(orderId.ToUpperInvariant(), @"[A-Z]+|[0-9]+")
                .Select(match => match.Value switch
                {
                    "ZERO" or "OH" or "O" => "0",
                    "ONE" => "1",
                    "TWO" => "2",
                    "THREE" => "3",
                    "FOUR" => "4",
                    "FIVE" => "5",
                    "SIX" => "6",
                    "SEVEN" => "7",
                    "EIGHT" => "8",
                    "NINE" => "9",
                    _ => match.Value
                }));

        return normalized switch
        {
            "DEMO104" or "104" => "Fictional order DEMO 104 has shipped and is expected on Friday.",
            "DEMO205" or "205" => "Fictional order DEMO 205 was delivered on Monday.",
            _ => "That fictional order was not found."
        };
    }
}
