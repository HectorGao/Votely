using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Threading;
using static Votely.UI;

namespace Votely;

internal enum UpdateState { Idle, Checking, Current, Available, Downloading, Ready, Error }

internal sealed class WindowsUpdate : IDisposable
{
    private static readonly HttpClient client = new() { Timeout = TimeSpan.FromMinutes(5) };
    private readonly Session app;
    private readonly string cache;
    private DateTime nextCheck = DateTime.UtcNow.AddSeconds(12);
    private DateTime installAfter;
    private bool installing, disposed;
    private CancellationTokenSource transfer;
    internal ReleaseInfo Offer { get; private set; }
    internal UpdateState State { get; private set; }
    internal event Action Changed;
    internal bool Busy => State == UpdateState.Checking || State == UpdateState.Downloading || installing;
    private string CachedFile => Path.Combine(cache, Offer.Asset);

    internal WindowsUpdate(Session session)
    {
        app = session;
        cache = Path.Combine(app.File.Folder, "Updates");
    }

    internal string Status => State switch
    {
        UpdateState.Checking => T("正在检查 GitHub 正式版…", "Checking GitHub releases…"),
        UpdateState.Current => T("已是最新版本。", "You’re up to date."),
        UpdateState.Available => T("发现新版本 ", "Version available · ") + Offer.VersionText,
        UpdateState.Downloading => T("正在下载并验证签名…", "Downloading and verifying…"),
        UpdateState.Ready => Offer.VersionText + T(" 已验证，等待安装。", " verified and ready to install."),
        UpdateState.Error => T("未能完成更新。请检查网络和文件夹写入权限，或手动下载。", "Update unavailable. Check the network and folder permissions, or download manually."),
        _ => T("从 GitHub 获取正式版。", "Stable releases from GitHub.")
    };

    private void Set(UpdateState state)
    {
        State = state;
        if (!disposed) Changed?.Invoke();
    }

    internal void Tick()
    {
        if (disposed || app.Testing || Busy || app.Closing || app.Data.SkipUpdateChecks) return;
        if (State == UpdateState.Ready && !app.Data.ManualInstall && DateTime.UtcNow > installAfter && app.CanRestart)
            _ = Install(false);
        else if (DateTime.UtcNow > nextCheck && State != UpdateState.Ready) _ = Check(false);
    }

    internal void ResetPreferences()
    {
        if (app.Data.SkipUpdateChecks || app.Data.ManualInstall) transfer?.Cancel();
        nextCheck = DateTime.UtcNow.AddSeconds(5);
    }

    internal async Task Check(bool manual)
    {
        if (Busy || disposed || app.Testing) return;
        nextCheck = DateTime.UtcNow.AddHours(1);
        transfer = new CancellationTokenSource(TimeSpan.FromMinutes(5));
        var token = transfer.Token;
        try
        {
            if (State != UpdateState.Available || !manual)
            {
                Set(UpdateState.Checking);
                using var response = await Request(ReleaseInfo.Feed, token);
                if (response.StatusCode == HttpStatusCode.NotFound) { Set(UpdateState.Idle); return; }
                response.EnsureSuccessStatusCode();
                await response.Content.LoadIntoBufferAsync(1024);
                var text = await response.Content.ReadAsStringAsync();
                token.ThrowIfCancellationRequested();
                Offer = ReleaseInfo.Read(text);
                if (Offer.Version <= ReleaseInfo.Installed) { Set(UpdateState.Current); return; }
                if (manual || app.Data.ManualInstall) { Set(UpdateState.Available); return; }
            }
            Set(UpdateState.Downloading);
            Directory.CreateDirectory(cache);
            if (!await Task.Run(() => Offer.Matches(CachedFile)))
            {
                using var response = await Request(Offer.Address, token);
                response.EnsureSuccessStatusCode();
                if (response.Content.Headers.ContentLength is long length && length != Offer.Size)
                    throw new InvalidDataException();
                using var stream = await response.Content.ReadAsStreamAsync();
                var staging = CachedFile + ".partial";
                await Task.Run(async () =>
                {
                    using (var file = new FileStream(staging, FileMode.Create, FileAccess.Write, FileShare.None, 81920, true))
                    {
                        var buffer = new byte[81920];
                        int size;
                        while ((size = await stream.ReadAsync(buffer, 0, buffer.Length, token)) > 0)
                        {
                            if (file.Position + size > Offer.Size) throw new InvalidDataException();
                            await file.WriteAsync(buffer, 0, size, token);
                        }
                    }
                    if (!Offer.Matches(staging)) throw new InvalidDataException("Unexpected package");
                    if (File.Exists(CachedFile)) File.Replace(staging, CachedFile, null);
                    else File.Move(staging, CachedFile);
                },token);
            }
            token.ThrowIfCancellationRequested();
            installAfter = DateTime.UtcNow.AddSeconds(15);
            Set(UpdateState.Ready);
        }
        catch (OperationCanceledException) { Set(UpdateState.Idle); }
        catch (Exception) { Set(UpdateState.Error); }
        finally { transfer.Dispose(); transfer = null; }
    }

    private static async Task<HttpResponseMessage> Request(string url, CancellationToken token)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get,url);
        request.Headers.UserAgent.ParseAdd("Votely-Windows/" + ReleaseInfo.Installed);
        var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, token);
        if (response.RequestMessage.RequestUri.Scheme != Uri.UriSchemeHttps)
        { response.Dispose(); throw new InvalidDataException(); }
        return response;
    }

    // The signed, newer EXE runs from the app's own cache. It learns the
    // destination from the still-running parent, never a caller-supplied path.
    internal async Task Install(bool manual)
    {
        if (app.Testing || State != UpdateState.Ready || installing || !app.RestartSafe) return;
        installing = true;
        try
        {
            var path = CachedFile;
            using var file = File.OpenRead(path);
            if (file.Length != Offer.Size || await Task.Run(() => ReleaseInfo.Hash(file)) != Offer.Digest)
                throw new InvalidDataException();
            if (disposed || !app.RestartSafe || (!manual && (!app.CanRestart || app.Data.ManualInstall || app.Data.SkipUpdateChecks))) return;
            var nonce = Guid.NewGuid().ToString("N");
            using var ready = new EventWaitHandle(false,EventResetMode.AutoReset,@"Local\Votely.Upgrade." + nonce);
            using var commit = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\Votely.Install." + nonce);
            using var parent = Process.GetCurrentProcess();
            using var helper = Process.Start(new ProcessStartInfo(path,$"--apply-update {parent.Id} {nonce}") { UseShellExecute = false });
            if (!await Task.Run(() => ready.WaitOne(10000))) throw new IOException();
            if (!app.RestartSafe || (!manual && (!app.CanRestart || app.Data.ManualInstall || app.Data.SkipUpdateChecks))) { installAfter = DateTime.UtcNow.AddMinutes(1); return; }
            app.Quit();
            if (app.Closing) commit.Set();
        }
        catch (Exception) { Set(UpdateState.Error); }
        finally { installing = false; }
    }

    internal static int Apply(string[] args)
    {
        if (args.Length != 3 || !int.TryParse(args[1], out int pid) || !Guid.TryParseExact(args[2],"N",out _)) return 1;
        try
        {
            using var parent = Process.GetProcessById(pid);
            using var current = Process.GetCurrentProcess();
            string name = $"Votely-{ReleaseInfo.Installed}-Windows-x64.exe";
            string expected = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Votely","Updates",name);
            string package = current.MainModule.FileName;
            if (!string.Equals(expected,package,StringComparison.OrdinalIgnoreCase) || parent.SessionId != current.SessionId) return 1;
            var target = parent.MainModule.FileName;
            var info = FileVersionInfo.GetVersionInfo(target);
            if (info.ProductName != "Votely" || !string.Equals(info.OriginalFilename,"Votely.exe",StringComparison.OrdinalIgnoreCase) ||
                new Version(info.FileMajorPart,info.FileMinorPart,info.FileBuildPart) >= ReleaseInfo.Installed) return 1;
            using var ready = EventWaitHandle.OpenExisting(@"Local\Votely.Upgrade." + args[2]);
            using var commit = EventWaitHandle.OpenExisting(@"Local\Votely.Install." + args[2]);
            var staging = target + "." + args[2] + ".new";
            File.Copy(package, staging, false);
            int result = 0;
            try
            {
                // Keep both files read-only through the handshake. ReplaceFile
                // needs exclusive access once the old process has exited.
                using (var from = File.OpenRead(package))
                using (var staged = File.OpenRead(staging))
                using (File.OpenRead(target))
                {
                    if (ReleaseInfo.Hash(staged) != ReleaseInfo.Hash(from)) return 1;
                    ready.Set();
                    if (!commit.WaitOne(12000) || !parent.WaitForExit(20000)) return 1;
                }
                try { Replace(staging,target); }
                catch (IOException) { result = 1; }
                catch (UnauthorizedAccessException) { result = 1; }
            }
            finally
            {
                try { if (File.Exists(staging)) File.Delete(staging); }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
            if (File.Exists(target))
                Process.Start(new ProcessStartInfo(target) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(target) });
            return result;
        }
        catch (Exception) { return 1; }
    }

    internal static void Replace(string staging, string target) =>
        File.Replace(staging, target, target + ".previous", true);

    public void Dispose()
    {
        disposed = true;
        transfer?.Cancel();
    }
}
