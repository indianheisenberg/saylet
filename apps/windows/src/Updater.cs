using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

namespace Saylet;

/// Downloads with progress (0...1) and checks. Together with Updater, this is all that Saylet does online.
static class Web
{
    static readonly HttpClient client = Client();

    static HttpClient Client()
    {
        var c = new HttpClient { Timeout = TimeSpan.FromSeconds(30) }; // until the answer begins
        c.DefaultRequestHeaders.UserAgent.ParseAdd("Saylet");
        return c;
    }

    /// null: there is no such thing (404).
    public static async Task<string?> Text(string url)
    {
        using var r = await client.GetAsync(url);
        if (r.StatusCode == HttpStatusCode.NotFound) return null;
        r.EnsureSuccessStatusCode();
        return await r.Content.ReadAsStringAsync();
    }

    public static async Task Download(string url, string path, long bytes, Action<double> progress, CancellationToken cancel = default)
    {
        using var r = await client.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, cancel);
        r.EnsureSuccessStatusCode();
        using var from = await r.Content.ReadAsStreamAsync();
        using var to = File.Create(path);
        var buffer = new byte[1 << 16];
        for (long done = 0; ;)
        {
            cancel.ThrowIfCancellationRequested();
            var read = from.ReadAsync(buffer, 0, buffer.Length);
            if (await Task.WhenAny(read, Task.Delay(30000)) != read) throw new HttpRequestException("The connection stalled");
            var n = await read;
            if (n == 0) return;
            await to.WriteAsync(buffer, 0, n);
            progress(Math.Min(1, (done += n) / (double)Math.Max(1, bytes)));
        }
    }
}

/// New versions come from the releases of Saylet's repository. Nothing about the user or their dictations is sent.
sealed class Updater
{
    const string Latest = "https://api.github.com/repos/indianheisenberg/saylet/releases/latest", Setup = "Saylet-windows-setup.exe";
    public static readonly string Current = typeof(Updater).Assembly.GetName().Version.ToString(3);

    /// The newer version there is, or null.
    public NewVersion? Available { get; private set; }

    public async Task Check() => Available = await Web.Text(Latest) is { } release ? Core.FindUpdate(release, Setup, Current) : null;

    /// Downloads the new version and, if it is genuine, starts its installer, which starts Saylet again. The app must
    /// quit after this.
    public async Task Install(Action<double> progress)
    {
        var folder = Path.Combine(Path.GetTempPath(), "Saylet-" + Path.GetRandomFileName());
        Directory.CreateDirectory(folder);
        var path = Path.Combine(folder, Setup);
        await Web.Download(Available!.url, path, Available.bytes, progress);
        await Core.VerifyUpdate(path, await Web.Text(Available.signature_url) ?? "");
        Process.Start(new ProcessStartInfo(path, "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART") { UseShellExecute = false });
    }
}
