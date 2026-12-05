using System.Text.Json;
using System.Text.RegularExpressions;

namespace QuickDock.Core;

public enum ProfileStatus { Match, Missing, Ambiguous }
public sealed record ProfileResult(ProfileStatus Status, string? Directory = null);
public sealed record ChromiumProfile(string Directory, string Name, string? Email);

public static partial class ChromiumProfiles
{
    [GeneratedRegex(@"\A(?:Default|Profile [0-9]+)\z", RegexOptions.CultureInvariant)]
    private static partial Regex ProfileName();

    public static ProfileResult Match(Stream metadata, string account, Func<string, bool> profileExists)
    {
        string[] matches = List(metadata, profileExists)
            .Where(x => string.Equals(x.Email, account.Trim(), StringComparison.OrdinalIgnoreCase))
            .Select(x => x.Directory).Distinct().Take(2).ToArray();

        return matches.Length switch
        {
            1 => new(ProfileStatus.Match, matches[0]),
            2 => new(ProfileStatus.Ambiguous),
            _ => new(ProfileStatus.Missing)
        };
    }
    public static ChromiumProfile[] List(Stream metadata, Func<string, bool> profileExists)
    {
        using var document = JsonDocument.Parse(metadata);
        var root = document.RootElement;
        if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("profile", out var profile)
            || profile.ValueKind != JsonValueKind.Object || !profile.TryGetProperty("info_cache", out var cache)
            || cache.ValueKind != JsonValueKind.Object)
            return [];

        var profiles = new List<ChromiumProfile>();
        foreach (var entry in cache.EnumerateObject())
        {
            if (!ProfileName().IsMatch(entry.Name) || entry.Value.ValueKind != JsonValueKind.Object
                || !profileExists(entry.Name))
                continue;
            string? Read(string key) => entry.Value.TryGetProperty(key, out var value)
                && value.ValueKind == JsonValueKind.String ? value.GetString()?.Trim() : null;
            profiles.Add(new(entry.Name, Read("name") ?? entry.Name, Read("user_name")));
        }
        return profiles.ToArray();
    }
}
