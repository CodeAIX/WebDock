using System.Drawing.Imaging;
using System.Security.Cryptography;
using QuickDock.Core;

namespace QuickDock;

internal static class WebsiteIcons
{
    internal static byte[] Normalize(byte[] bytes)
    {
        if (bytes.Length > 4 * 1024 * 1024)
            throw new InvalidDataException(Words.T("Choose an icon under 4 MiB.", "请选择不超过 4 MiB 的图标。"));
        using var stream = new MemoryStream(bytes);
        using var source = Image.FromStream(stream, useEmbeddedColorManagement: false, validateImageData: true);
        if (source.Width is < 1 or > 4096 || source.Height is < 1 or > 4096)
            throw new InvalidDataException(Words.T("The source image is too large.", "原图尺寸过大。"));
        double scale = Math.Min(1, 256.0 / Math.Max(source.Width, source.Height));
        using var converted = new Bitmap(Math.Max(1, (int)(source.Width * scale)), Math.Max(1, (int)(source.Height * scale)));
        using (var graphics = Graphics.FromImage(converted))
            graphics.DrawImage(source, 0, 0, converted.Width, converted.Height);
        using var output = new MemoryStream();
        converted.Save(output, ImageFormat.Png);
        return output.ToArray();
    }

    internal static async Task<(byte[] Data, string Source)> Fetch(string address)
    {
        var icon = new Uri(new Uri(address), "/favicon.ico");
        using var client = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false });
        using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(12));
        using var response = await client.GetAsync(icon, HttpCompletionOption.ResponseHeadersRead, deadline.Token);
        response.EnsureSuccessStatusCode();
        if (response.Content.Headers.ContentLength > 4 * 1024 * 1024)
            throw new InvalidDataException("The website icon is too large.");
        await using var stream = await response.Content.ReadAsStreamAsync(deadline.Token);
        using var buffer = new MemoryStream();
        byte[] chunk = new byte[8192];
        int count;
        while ((count = await stream.ReadAsync(chunk, deadline.Token)) != 0)
        {
            if (buffer.Length + count > 4 * 1024 * 1024)
                throw new InvalidDataException("The website icon is too large.");
            buffer.Write(chunk, 0, count);
        }
        return (Normalize(buffer.ToArray()), icon.AbsoluteUri);
    }

    internal static Snapshot Assign(Snapshot current, Website website, byte[]? image, string? source)
    {
        string? id = image is null ? null : Convert.ToHexStringLower(SHA256.HashData(image));
        var assets = new Dictionary<string, byte[]>(current.IconAssets ?? []);
        if (id is not null)
            assets[id] = image!;
        var updated = website with { IconAssetID = id, IconMode = id is null ? null : source is null ? "custom" : "automatic",
            IconSourceURL = source, UpdatedAt = Library.NextEdit(website.UpdatedAt) };
        return (current with { Shortcuts = current.Shortcuts.Select(x => x.Id == website.Id ? updated : x).ToArray(),
            IconAssets = assets, GeneratedAt = Library.Now }).WithReferencedIcons();
    }
}
