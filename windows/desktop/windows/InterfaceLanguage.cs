using System.Text.Json;

namespace Cage.Windows;

internal static class InterfaceLanguage
{
    public const string ProductName = "Claude C++";
    private static Dictionary<string, string> messages = new();

    public static async Task Refresh()
    {
        try
        {
            var (exit, data) = await Backend.Json(["interface-language", "--json"], deadline: TimeSpan.FromSeconds(3)).ConfigureAwait(false);
            if (exit == 0 && data.TryGetProperty("messages", out var value))
                messages = value.Deserialize<Dictionary<string, string>>() ?? new();
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or OperationCanceledException or JsonException or System.ComponentModel.Win32Exception)
        {
            // An incomplete installation can still display the recovery UI.
        }
    }

    // Keep the shared language keys and controller protocol intact. Only app
    // copy is branded, before inserting file names or other user values.
    public static string Display(string text) => System.Text.RegularExpressions.Regex.Replace(text,
        @"(?<![a-zA-Z0-9_./\\@-])(Claude[- ]+)?Cage(?![a-zA-Z0-9_/\\]|\.[A-Za-z0-9]|-(?!ka(?:aga)?\b)[A-Za-z0-9])",
        match => match.Groups[1].Success ? ProductName : "C++");

    public static string Text(string source) => Display(messages.GetValueOrDefault(source, source));

    // Translations are whole sentences; only the {0} detail is inserted, so word order, spacing and punctuation stay per-language.
    public static string Format(string source, string detail) => Text(source).Replace("{0}", detail);
}
