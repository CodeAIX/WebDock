using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using QuickDock.Core;

static void Require(bool value, string test)
{
    if (!value)
        throw new Exception($"Failed {test}");
    Console.WriteLine($"PASS {test}");
}

string root = Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString("N"));
Directory.CreateDirectory(root);
try
{
    const string macBackup = """
        {
          "formatIdentifier": "io.github.codeaix.WebDock.backup",
          "formatVersion": 1,
          "createdAt": "2026-12-05T12:00:00Z",
          "appVersion": "1.5.0",
          "kind": "portable",
          "canonical": {
            "schemaVersion": 1,
            "generatedAt": "2026-12-05T12:00:00Z",
            "shortcuts": [{
              "id": "0E0818BE-F5CF-4DD6-A723-680351D24306",
              "displayName": "Mac Web Test",
              "normalizedURLString": "https://example.test/",
              "preferredBrowserFamilyRaw": "edge",
              "targetAccountEmail": "person@example.test",
              "groupID": "74F64226-2054-4CCB-836C-12B4D11A68E7",
              "sortIndex": 2.5,
              "createdAt": "2026-12-05T12:00:00Z",
              "updatedAt": "2026-12-05T12:00:00Z"
            }],
            "groups": [{
              "id": "74F64226-2054-4CCB-836C-12B4D11A68E7",
              "name": "Web",
              "sortIndex": 0,
              "createdAt": "2026-12-05T12:00:00Z",
              "updatedAt": "2026-12-05T12:00:00Z"
            }]
          }
        }
        """;
    string sample = Path.Combine(root, "mac.webdockbackup");
    File.WriteAllText(sample, macBackup);
    var original = Library.Import(sample);
    var item = original.Shortcuts.Single();
    Require(item.GroupID == original.Groups.Single().Id && item.PreferredBrowserFamilyRaw == "edge",
        "import macOS schema, groups, and account routing preferences");
    byte[] icon = Convert.FromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLttAAAAABJRU5ErkJggg==");
    string iconId = Convert.ToHexStringLower(SHA256.HashData(icon));
    var withIcon = original with { Shortcuts = [item with { IconAssetID = iconId }], IconAssets = new() { [iconId] = icon } };
    var output = Path.Combine(root, "windows.webdockbackup");
    Library.Export(output, withIcon);
    var roundTrip = Library.Import(output);
    using var json = JsonDocument.Parse(File.ReadAllBytes(output));
    Require(roundTrip.IconAssets![iconId].SequenceEqual(icon)
        && json.RootElement.GetProperty("canonical").GetProperty("shortcuts")[0]
            .GetProperty("normalizedURLString").GetString() == "https://example.test/"
        && !File.ReadAllText(output).Contains("deviceBindings")
        && File.ReadAllText(output).Contains("\"2026-12-05T12:00:00Z\""),
        "export Swift-compatible keys, dates and icon assets");
    var deleted = original with { Shortcuts =
        [item with { UpdatedAt = item.UpdatedAt.AddSeconds(1), DeletedAt = item.UpdatedAt.AddSeconds(1) }] };
    Require(deleted.Merge(original).Shortcuts.Single().DeletedAt is not null
        && original.Merge(deleted).Shortcuts.Single().DeletedAt is not null, "deletions survive either merge direction");

    string shared = Path.Combine(root, "WebDockSync.json");
    Library.AtomicWrite(shared, Library.Encode(deleted));
    var folder = Sync.InFolder(root, original, _ => { });
    Require(folder.Shortcuts.Single().DeletedAt is not null, "Synced Folder imports remote changes");
    int callbacks = 0;
    var unchanged = Sync.InFolder(root, deleted, _ => callbacks++);
    Require(ReferenceEquals(unchanged, deleted) && callbacks == 0, "identical scheduled folder sync performs no write");
    bool refused = false;
    try
    {
        var localEdit = original with { Shortcuts = [item with { Id = Guid.NewGuid() }] };
        Sync.InFolder(root, localEdit, _ => File.WriteAllBytes(shared, Library.Encode(original)));
    }
    catch (IOException) { refused = true; }
    Require(refused && Library.Parse(File.ReadAllBytes(shared)).Shortcuts.Single().DeletedAt is null,
        "Synced Folder detects a changed payload before replacement");

    const string profiles = """
        {"profile":{"info_cache":{
          "Profile 3":{"user_name":" person@EXAMPLE.test "},
          "Profile 9":{"user_name":"person@example.test"},
          "../Bad":{"user_name":"other@example.test"}
        }}}
        """;
    ProfileResult Resolve(string email, Func<string, bool> exists)
    {
        using var stream = new MemoryStream(Encoding.UTF8.GetBytes(profiles));
        return ChromiumProfiles.Match(stream, email, exists);
    }

    Require(Resolve("PERSON@example.test", x => x == "Profile 3").Directory == "Profile 3",
        "profile matching ignores email casing and whitespace");
    Require(Resolve("person@example.test", _ => true).Status == ProfileStatus.Ambiguous
        && Resolve("person+tag@example.test", _ => true).Status == ProfileStatus.Missing
        && Resolve("other@example.test", _ => true).Status == ProfileStatus.Missing,
        "profile matching rejects ambiguous matches, aliases and unsafe paths");

    var environment = LaunchOptions.ParseEnvironment(["PYTHONUTF8=1", "Extra=one=two", "EMPTY="]);
    var launch = new LocalLaunch(Guid.NewGuid(), "Browser", "chrome.exe", null, null,
        ["--new-window", "two words"], environment, Locale: "zh-CN", TimeZone: "Asia/Shanghai");
    var proxy = new ProxyPreset(Guid.NewGuid(), "Development", "socks5://127.0.0.1:1080", "localhost,127.0.0.1", true);
    var effective = LaunchOptions.Resolve(launch, proxy, "/User Data");
    Require(effective.Arguments.Contains("two words") && effective.Arguments.Contains("--lang=zh-CN")
        && effective.Arguments.Contains("--proxy-server=socks5://127.0.0.1:1080")
        && effective.Arguments.Contains("--user-data-dir=/User Data") && effective.Environment["TZ"] == "Asia/Shanghai"
        && effective.Environment["Extra"] == "one=two" && effective.Environment["EMPTY"] == "",
        "launch presets reach the effective arguments and environment");
    var envOptions = LaunchOptions.Resolve(launch, proxy with { BrowserFlags = false }, null);
    Require(envOptions.Environment["HTTPS_PROXY"] == proxy.Endpoint && !envOptions.Arguments.Any(x => x.StartsWith("--proxy-")),
        "environment proxy leaves system and Chromium arguments untouched");
    bool conflict = false;
    try { LaunchOptions.Resolve(launch with { Arguments = ["--user-data-dir", "other"] }, null, "/Managed"); }
    catch (ArgumentException) { conflict = true; }
    Require(conflict, "managed browser rejects competing data folder flags");
    var library = new Library(root);
    File.WriteAllText(Path.Combine(root, "LocalLaunches.json"),
        """[{"id":"21cc2f95-40e5-4690-bc3b-65c0ff405131","name":"Old App","path":"C:/Old.exe","arguments":[],"environment":{}}]""");
    Require(library.ReadLocal().Single() is { Name: "Old App", InstalledAppId: null, Independent: false },
        "pre-v1 local shortcuts migrate without changing their launch type");
    var deviceBackup = Path.Combine(root, "Windows.quickdockdevice");
    library.ExportDevice(deviceBackup, original, [launch], new DeviceSettings { Proxies = [proxy] });
    Require(library.ImportDevice(deviceBackup).Launches.Single().TimeZone == launch.TimeZone
        && !File.ReadAllText(output).Contains("HTTP_PROXY"), "Windows device backup keeps launch settings out of portable backups");

    using var socket = new TcpListener(IPAddress.Loopback, 0);
    socket.Start();
    int port = ((IPEndPoint)socket.LocalEndpoint).Port;
    socket.Stop();
    using var server = new HttpListener();
    server.Prefixes.Add($"http://localhost:{port}/");
    server.Start();
    var serverTest = Task.Run(async () =>
    {
        for (int i = 0; i < 4; i++)
        {
            var request = await server.GetContextAsync().WaitAsync(TimeSpan.FromSeconds(10));
            using var response = request.Response;
            Require(request.Request.RawUrl == "/fixture/WebDockSync.json", "WebDAV canonical resource");
            if (i == 0)
            {
                response.StatusCode = 404;
            }
            else if (i == 1)
            {
                Require(request.Request.HttpMethod == "PUT" && request.Request.Headers["If-None-Match"] == "*",
                    "WebDAV conditions creation");
                await request.Request.InputStream.CopyToAsync(Stream.Null);
                response.StatusCode = 412;
            }
            else if (i == 2)
            {
                response.Headers["ETag"] = "\"remote\"";
                byte[] body = Library.Encode(deleted);
                response.ContentLength64 = body.Length;
                await response.OutputStream.WriteAsync(body);
            }
            else
            {
                Require(request.Request.HttpMethod == "PUT" && request.Request.Headers["If-Match"] == "\"remote\"",
                    "WebDAV retries a conflict with the newly read ETag");
                var body = Library.Parse(await Library.ReadLimitedAsync(request.Request.InputStream));
                Require(body.Shortcuts.Single(x => x.Id == item.Id).DeletedAt is not null, "WebDAV retry preserves remote tombstones");
                response.StatusCode = 204;
            }
        }
    });
    var localAddition = original with { Shortcuts = [item, item with { Id = Guid.NewGuid(), DisplayName = "Local addition" }] };
    Snapshot sync = await Sync.OverWebDav(new Uri($"http://localhost:{port}/fixture"), "", "", localAddition, _ => { });
    await serverTest;
    Require(sync.Shortcuts.Single(x => x.Id == item.Id).DeletedAt is not null, "WebDAV returns the merged snapshot");
}
finally
{
    Directory.Delete(root, recursive: true);
}
