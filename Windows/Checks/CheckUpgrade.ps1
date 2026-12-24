# Integration test for the production --apply-update helper. The old-version
# host and its separate profile exist only in a disposable GitHub-hosted VM.
param([Parameter(Mandatory = $true)][string]$Executable)
$ErrorActionPreference = 'Stop'
if ($env:VOTELY_RUNNER -ne 'github-hosted') { throw 'Run only on an isolated GitHub-hosted runner.' }
$work = New-Item -ItemType Directory -Path (Join-Path $env:RUNNER_TEMP 'Votely portable test')
$cache = New-Item -ItemType Directory -Path (Join-Path $env:LOCALAPPDATA 'Votely\Updates') -Force
$package = Join-Path $cache.FullName (Split-Path $Executable -Leaf)
Copy-Item -LiteralPath $Executable -Destination $package -ErrorAction Stop
$source = Join-Path $work.FullName 'PreviousVersion.cs'
$old = Join-Path $work.FullName 'Votely.exe'
@'
using System;
using System.Diagnostics;
using System.Reflection;
using System.Threading;
[assembly: AssemblyProduct("Votely")]
[assembly: AssemblyFileVersion("0.8.99.0")]
internal static class PreviousVersion {
    static int Main(string[] args) {
        var nonce = Guid.NewGuid().ToString("N");
        using (var ready = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\Votely.Upgrade." + nonce))
        using (var commit = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\Votely.Install." + nonce)) {
            var helper = Process.Start(new ProcessStartInfo(args[0],
                "--apply-update " + Process.GetCurrentProcess().Id + " " + nonce) { UseShellExecute = false });
            if (!ready.WaitOne(15000)) {
                Console.Error.WriteLine("Staging failed. Helper already exited: " + helper.HasExited);
                return 1;
            }
            if (args.Length > 1) return 0; // An unapproved shutdown must leave the old EXE alone.
            commit.Set();
            return 0;
        }
    }
}
'@ | Set-Content -LiteralPath $source -Encoding utf8
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $compiler /nologo /platform:x64 "/out:$old" $source
if ($LASTEXITCODE -ne 0) { throw 'Could not build the isolated previous-version host.' }
$previous = (Get-FileHash $old).Hash
$current = (Get-FileHash $package).Hash
# The normal single-instance handoff confirms relaunch without opening a
# user board, requesting device access, or contacting the live update feed.
$mutex = [Threading.Mutex]::new($true, 'Local\Votely.Windows')
$shown = [Threading.EventWaitHandle]::new($false, [Threading.EventResetMode]::AutoReset, 'Local\Votely.Windows.Show')
try {
    & $old $package 'cancel'
    if ($LASTEXITCODE -ne 0 -or $shown.WaitOne(13000) -or (Get-FileHash $old).Hash -ne $previous) {
        throw 'Interrupted upgrade did not leave the old executable intact.'
    }
    & $old $package
    if ($LASTEXITCODE -ne 0 -or !$shown.WaitOne(30000)) { throw 'New version did not restart.' }
    if ((Get-FileHash $old).Hash -ne $current -or (Get-FileHash "$old.previous").Hash -ne $previous) {
        throw 'Upgrade or rollback copy differs from the expected executable.'
    }
    Write-Host 'PASS interrupted upgrade, previous binary retained, verified replacement and restart'
}
finally {
    $shown.Dispose()
    $mutex.Dispose()
}
