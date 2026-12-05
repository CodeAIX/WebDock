using System.Net;
using System.Net.Http.Headers;
using System.Text;

namespace QuickDock.Core;

public static class Sync
{
    private const string FileName = "WebDockSync.json";

    public static Snapshot InFolder(string directory, Snapshot local, Action<Snapshot> beforeUpdate)
    {
        if (!Directory.Exists(directory))
            throw new DirectoryNotFoundException(directory);
        string file = Path.Combine(directory, FileName);
        byte[]? before = File.Exists(file) ? Library.ReadBytes(file) : null;
        var remote = before is null ? null : Library.Parse(before);
        var merged = remote is null ? local : local.Merge(remote);
        bool localChange = !local.SameLibrary(merged);
        if (localChange)
            beforeUpdate(merged);
        if (remote is not null && remote.SameLibrary(merged))
            return localChange ? merged : local;
        byte[] payload = Library.Encode(merged);
        byte[]? latest = File.Exists(file) ? Library.ReadBytes(file) : null;
        if ((before is null) != (latest is null) || (before is not null && !before.AsSpan().SequenceEqual(latest)))
            throw new IOException("The shared library changed during sync. Try again.");
        Library.AtomicWrite(file, payload);
        return merged;
    }

    public static async Task<Snapshot> OverWebDav(Uri folder, string username, string password,
        Snapshot local, Action<Snapshot> beforeUpdate)
    {
        if ((!folder.IsLoopback || folder.Scheme != Uri.UriSchemeHttp) && folder.Scheme != Uri.UriSchemeHttps)
            throw new ArgumentException("Enter an HTTPS WebDAV folder URL.");
        if (folder.UserInfo.Length != 0 || folder.Query.Length != 0 || folder.Fragment.Length != 0
            || username.Contains(':'))
            throw new ArgumentException("Enter the folder URL and username separately.");

        var file = new Uri(folder.GetLeftPart(UriPartial.Path).TrimEnd('/') + "/" + FileName);
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(45));
        using var client = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false });
        if (username.Length != 0 || password.Length != 0)
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Basic",
                Convert.ToBase64String(Encoding.UTF8.GetBytes(username + ":" + password)));

        for (int attempt = 0; attempt < 3; attempt++)
        {
            using var response = await client.GetAsync(file, HttpCompletionOption.ResponseHeadersRead, timeout.Token);
            var merged = local;
            var isNew = response.StatusCode == HttpStatusCode.NotFound;
            EntityTagHeaderValue? tag = null;
            if (!isNew)
            {
                response.EnsureSuccessStatusCode();
                await using var source = await response.Content.ReadAsStreamAsync(timeout.Token);
                var remote = Library.Parse(await Library.ReadLimitedAsync(source, timeout.Token));
                merged = local.Merge(remote);
                if (remote.SameLibrary(merged))
                {
                    if (local.SameLibrary(merged))
                        return local;
                    beforeUpdate(merged);
                    return merged;
                }
                tag = response.Headers.ETag;
                if (tag is null || tag.IsWeak || tag == EntityTagHeaderValue.Any)
                    throw new IOException("WebDAV must supply a strong ETag to update the shared library safely.");
            }

            using var request = new HttpRequestMessage(HttpMethod.Put, file);
            request.Content = new ByteArrayContent(Library.Encode(merged));
            request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/json");
            if (isNew)
                request.Headers.IfNoneMatch.Add(EntityTagHeaderValue.Any);
            else
                request.Headers.IfMatch.Add(tag!);
            if (!local.SameLibrary(merged))
                beforeUpdate(merged);
            using var result = await client.SendAsync(request, timeout.Token);
            if (result.StatusCode == HttpStatusCode.PreconditionFailed)
                continue;
            result.EnsureSuccessStatusCode();
            return merged;
        }

        throw new IOException("The WebDAV library kept changing. Try again.");
    }
}
