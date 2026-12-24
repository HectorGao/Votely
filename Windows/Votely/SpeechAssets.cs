using System;
using System.ComponentModel;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

namespace Votely;

internal static class SpeechAssets
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr LoadLibraryEx(string file, IntPtr reserved, uint flags);

    private static string Hash(Stream input)
    {
        using var sha = SHA256.Create();
        return BitConverter.ToString(sha.ComputeHash(input)).Replace("-", "").ToLowerInvariant();
    }

    private static bool Valid(string path, string hash, long length)
    {
        if (!File.Exists(path)) return false;
        using var file = File.OpenRead(path);
        return file.Length == length && Hash(file) == hash;
    }

    // Extract only the embedded, checksummed payload. Verify cached content on each
    // cold start. A new model version gets a separate content-addressed folder.
    internal static string Prepare(string location, bool load)
    {
        using var source = Assembly.GetExecutingAssembly().GetManifestResourceStream("Votely.Mandarin.zip");
        using var zip = new ZipArchive(source, ZipArchiveMode.Read);
        using var index = new StreamReader(zip.GetEntry("SHA256SUMS").Open(), Encoding.UTF8);
        var manifest = index.ReadToEnd();
        string key = Hash(new MemoryStream(Encoding.UTF8.GetBytes(manifest))).Substring(0, 20);
        string target = Path.Combine(location, "Speech", key);
        Directory.CreateDirectory(target);
        foreach (var row in manifest.Split(new[] { '\n' }, StringSplitOptions.RemoveEmptyEntries))
        {
            var name = row.Substring(65);
            if (name != Path.GetFileName(name)) throw new InvalidDataException();
            var hash = row.Substring(0, 64);
            var entry = zip.GetEntry(name);
            string path = Path.Combine(target, name);
            if (Valid(path, hash, entry.Length)) continue;
            string staging = path + "." + Guid.NewGuid().ToString("N") + ".new";
            using (var dest = new FileStream(staging, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            using (var content = entry.Open()) content.CopyTo(dest);
            if (!Valid(staging, hash, entry.Length)) throw new InvalidDataException("Damaged offline resource");
            if (File.Exists(path)) File.Replace(staging, path, null);
            else File.Move(staging, path);
        }
        if (load)
        {
            // Resolve native dependencies only in the verified folder and System32.
            const uint restricted = 0x100 | 0x800;
            foreach (var name in new[] { "onnxruntime.dll", "sherpa-onnx-c-api.dll" })
                if (LoadLibraryEx(Path.Combine(target, name), IntPtr.Zero, restricted) == IntPtr.Zero)
                    throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        return target;
    }
}
