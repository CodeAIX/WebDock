using System.Buffers.Binary;
using System.Globalization;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace QuickDock.Core;

public sealed record Website(Guid Id, string DisplayName, double SortIndex,
    DateTimeOffset CreatedAt, DateTimeOffset UpdatedAt, DateTimeOffset? DeletedAt,
    string NormalizedURLString, string? PreferredBrowserFamilyRaw, string? TargetAccountEmail,
    Guid? GroupID, string? IconMode = null, string? IconAssetID = null, string? IconSourceURL = null)

{
    [JsonPropertyName("normalizedURLString")]
    public string NormalizedURLString { get; init; } = NormalizedURLString;

    [JsonPropertyName("groupID")]
    public Guid? GroupID { get; init; } = GroupID;

    [JsonPropertyName("iconAssetID")]
    public string? IconAssetID { get; init; } = IconAssetID;

    [JsonPropertyName("iconSourceURL")]
    public string? IconSourceURL { get; init; } = IconSourceURL;
}

public sealed record Group(Guid Id, string Name, double SortIndex, DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt, DateTimeOffset? DeletedAt);

public sealed record Snapshot(int SchemaVersion, Website[] Shortcuts, Group[] Groups,
    DateTimeOffset GeneratedAt, Dictionary<string, byte[]>? IconAssets = null)
{
    public static Snapshot Empty => new(1, [], [], DateTimeOffset.UnixEpoch);

    public Snapshot Merge(Snapshot remote)
    {
        var websites = MergeRecords(Shortcuts, remote.Shortcuts, x => x.Id, x => x.UpdatedAt);
        var groups = MergeRecords(Groups, remote.Groups, x => x.Id, x => x.UpdatedAt);
        var assets = new Dictionary<string, byte[]>(IconAssets ?? []);
        foreach (var asset in remote.IconAssets ?? [])
            assets.TryAdd(asset.Key, asset.Value);

        return (this with { Shortcuts = websites, Groups = groups, IconAssets = assets,
            GeneratedAt = Library.Now }).WithReferencedIcons();
    }

    public Snapshot WithReferencedIcons()
    {
        var references = Shortcuts.Where(x => x.DeletedAt is null).Select(x => x.IconAssetID).ToHashSet();
        var assets = IconAssets?.Where(x => references.Contains(x.Key)).ToDictionary();
        return this with { IconAssets = assets is { Count: > 0 } ? assets : null };
    }

    public bool SameLibrary(Snapshot other)
    {
        return Shortcuts.OrderBy(x => x.Id).SequenceEqual(other.Shortcuts.OrderBy(x => x.Id))
            && Groups.OrderBy(x => x.Id).SequenceEqual(other.Groups.OrderBy(x => x.Id))
            && (IconAssets?.Count ?? 0) == (other.IconAssets?.Count ?? 0)
            && (IconAssets is null || IconAssets.All(x => other.IconAssets?.TryGetValue(x.Key, out var bytes) == true
                && x.Value.AsSpan().SequenceEqual(bytes)));
    }

    private static T[] MergeRecords<T>(T[] local, T[] remote, Func<T, Guid> id,
        Func<T, DateTimeOffset> updated)
    {
        var records = local.ToDictionary(id);
        foreach (var record in remote)
        {
            if (!records.TryGetValue(id(record), out var previous) || updated(record) > updated(previous))
                records[id(record)] = record;
        }
        return records.Values.OrderBy(id).ToArray();
    }
}

public sealed record LocalLaunch(Guid Id, string Name, string Path, string? Interpreter,
    string? WorkDirectory, string[] Arguments, Dictionary<string, string> Environment,
    string? InstalledAppId = null, Guid? ProxyId = null, string? Locale = null, string? TimeZone = null,
    bool Independent = false, Guid? FollowUpId = null);
public sealed record Backup(string FormatIdentifier, int FormatVersion, DateTimeOffset CreatedAt,
    string AppVersion, string Kind, Snapshot Canonical);

public sealed partial class Library(string root)
{
    public string Root => root;
    private const string BackupFormat = "io.github.codeaix.WebDock.backup";
    public const int MaximumSize = 48 * 1024 * 1024;
    public static DateTimeOffset Now => DateTimeOffset.FromUnixTimeSeconds(DateTimeOffset.UtcNow.ToUnixTimeSeconds());

    public static DateTimeOffset NextEdit(DateTimeOffset previous) =>
        Now > previous ? Now : previous.AddSeconds(1);

    public static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        PropertyNameCaseInsensitive = false,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
        WriteIndented = true,
        Converters = { new PortableDateConverter() }
    };

    public Snapshot Read() => File.Exists(CanonicalPath) ? Parse(ReadBytes(CanonicalPath)) : Snapshot.Empty;
    private string CanonicalPath => Path.Combine(root, "Canonical.json");
    private string LocalPath => Path.Combine(root, "LocalLaunches.json");

    public LocalLaunch[] ReadLocal() => File.Exists(LocalPath)
        ? JsonSerializer.Deserialize<LocalLaunch[]>(ReadBytes(LocalPath), Json)
          ?? throw new InvalidDataException("Invalid local launch library.")
        : [];

    public void WriteLocal(LocalLaunch[] records) =>
        AtomicWrite(LocalPath, JsonSerializer.SerializeToUtf8Bytes(records, Json));

    public void Write(Snapshot snapshot) => AtomicWrite(CanonicalPath, Encode(snapshot));

    public void SaveSafetyCopy(Snapshot current)
    {
        var path = Path.Combine(root, "Backups", $"Before-{Now:yyyyMMdd-HHmmss}-{Guid.NewGuid():N}.webdockbackup");
        Export(path, current);
    }

    public static Snapshot Import(string path)
    {
        var envelope = JsonSerializer.Deserialize<Backup>(ReadBytes(path), Json);
        if (envelope is not { FormatIdentifier: BackupFormat, FormatVersion: 1, Kind: "portable" or "localSnapshot" })
            throw new InvalidDataException("Unsupported QuickDock backup format.");
        return Validate(envelope.Canonical).WithReferencedIcons();
    }

    public static void Export(string path, Snapshot snapshot)
    {
        var envelope = new Backup(BackupFormat, 1, Now, "1.0.0", "portable",
            Validate(snapshot).WithReferencedIcons());
        AtomicWrite(path, JsonSerializer.SerializeToUtf8Bytes(envelope, Json));
    }

    public static Snapshot Parse(byte[] bytes) => Validate(JsonSerializer.Deserialize<Snapshot>(bytes, Json));

    public static byte[] Encode(Snapshot snapshot)
    {
        var bytes = JsonSerializer.SerializeToUtf8Bytes(Validate(snapshot), Json);
        if (bytes.Length > MaximumSize)
            throw new InvalidDataException("The website library exceeds the portable file size limit.");
        return bytes;
    }

    public static bool IsWebAddress(string? value) => Uri.TryCreate(value, UriKind.Absolute, out var uri)
        && uri.Scheme is "http" or "https" && !string.IsNullOrEmpty(uri.Host);

    public static byte[] ReadBytes(string path)
    {
        using var stream = File.OpenRead(path);
        return ReadLimitedAsync(stream).GetAwaiter().GetResult();
    }

    public static async Task<byte[]> ReadLimitedAsync(Stream source, CancellationToken cancellationToken = default)
    {
        using var buffer = new MemoryStream();
        byte[] chunk = new byte[81920];
        int size;
        while ((size = await source.ReadAsync(chunk, cancellationToken).ConfigureAwait(false)) > 0)
        {
            if (buffer.Length + size > MaximumSize)
                throw new InvalidDataException("The backup or library is larger than 48 MiB.");
            buffer.Write(chunk, 0, size);
        }
        return buffer.ToArray();
    }

    public static void AtomicWrite(string path, byte[] bytes)
    {
        if (bytes.Length > MaximumSize)
            throw new InvalidDataException("The backup or library is larger than 48 MiB.");
        string directory = Path.GetDirectoryName(Path.GetFullPath(path))!;
        Directory.CreateDirectory(directory);
        string temporary = Path.Combine(directory, $".quickdock-{Guid.NewGuid():N}.tmp");
        try
        {
            using (var stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                stream.Write(bytes);
                stream.Flush(flushToDisk: true);
            }
            File.Move(temporary, path, overwrite: true);
        }
        finally
        {
            File.Delete(temporary);
        }
    }

    private static Snapshot Validate(Snapshot? snapshot)
    {
        if (snapshot is not { SchemaVersion: 1, Shortcuts: not null, Groups: not null }
            || snapshot.Shortcuts.Any(x => x is null || x.Id == Guid.Empty || x.DisplayName is null
                || x.NormalizedURLString is null || (x.DeletedAt is null && !IsWebAddress(x.NormalizedURLString)))
            || snapshot.Groups.Any(x => x is null || x.Id == Guid.Empty || x.Name is null)
            || snapshot.Shortcuts.Select(x => x.Id).Distinct().Count() != snapshot.Shortcuts.Length
            || snapshot.Groups.Select(x => x.Id).Distinct().Count() != snapshot.Groups.Length)
            throw new InvalidDataException("Unsupported or damaged QuickDock website library.");

        var references = snapshot.Shortcuts.Select(x => x.IconAssetID).OfType<string>()
            .ToHashSet(StringComparer.Ordinal);
        var assets = snapshot.IconAssets ?? [];
        if (assets.Count > 512 || assets.Values.Sum(x => (long)(x?.Length ?? 0)) > 32 * 1024 * 1024)
            throw new InvalidDataException("The library exceeds the portable icon limits.");
        if (references.Any(id => id.Length != 64 || id.Any(c => !char.IsAsciiHexDigitLower(c))))
            throw new InvalidDataException("Invalid website icon reference.");
        foreach (var (id, data) in assets)
        {
            if (!references.Contains(id) || data is not { Length: >= 33 and <= 4 * 1024 * 1024 }
                || !HasPortablePngHeader(data)
                || !string.Equals(Convert.ToHexStringLower(SHA256.HashData(data)), id, StringComparison.Ordinal))
                throw new InvalidDataException("A website icon failed its integrity check.");
        }

        return snapshot;
    }

    private static bool HasPortablePngHeader(ReadOnlySpan<byte> data)
    {
        ReadOnlySpan<byte> signature = [137, 80, 78, 71, 13, 10, 26, 10];
        return data[..8].SequenceEqual(signature) && data[12..16].SequenceEqual("IHDR"u8)
            && BinaryPrimitives.ReadInt32BigEndian(data[16..20]) is > 0 and <= 512
            && BinaryPrimitives.ReadInt32BigEndian(data[20..24]) is > 0 and <= 512;
    }

    private sealed class PortableDateConverter : JsonConverter<DateTimeOffset>
    {
        public override DateTimeOffset Read(ref Utf8JsonReader reader, Type type, JsonSerializerOptions options) =>
            reader.GetDateTimeOffset();

        public override void Write(Utf8JsonWriter writer, DateTimeOffset value, JsonSerializerOptions options) =>
            writer.WriteStringValue(value.UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture));
    }
}
