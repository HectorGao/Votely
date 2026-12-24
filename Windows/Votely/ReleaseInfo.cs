using System;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Org.BouncyCastle.Math.EC.Rfc8032;

namespace Votely;

// This envelope is signed by script/ReleaseFeed.swift. URLs always derive from
// the validated version and the fixed repository, never from the response body.
internal sealed class ReleaseInfo
{
    internal const string Origin = "https://github.com/HectorGao/Votely/releases";
    internal const string Feed = Origin + "/latest/download/windows-update.txt";
    internal const string Platform = "Votely/Windows/x64/v1";
    internal string VersionText { get; private set; }
    internal Version Version => Version.Parse(VersionText);
    internal long Size { get; private set; }
    internal string Digest { get; private set; }
    internal string Asset => $"Votely-{VersionText}-Windows-x64.exe";
    internal string Address => $"{Origin}/download/v{VersionText}/{Asset}";
    internal static Version Installed => Version.Parse(typeof(ReleaseInfo).Assembly.GetName().Version.ToString(3));

    internal static ReleaseInfo Read(string feed)
    {
        using var input = Assembly.GetExecutingAssembly().GetManifestResourceStream("Votely.ReleasePublicKey");
        using var reader = new StreamReader(input);
        return Verify(feed, Convert.FromBase64String(reader.ReadToEnd().Trim()));
    }

    internal static ReleaseInfo Verify(string feed, byte[] key)
    {
        if (feed == null || feed.Length > 512) throw new InvalidDataException("Invalid release");
        string[] lines = feed.Split('\n');
        if (lines.Length != 6 || lines[5] != "" || lines[0] != Platform ||
            !Regex.IsMatch(lines[1], @"^\d{1,5}\.\d{1,5}\.\d{1,5}$") ||
            !Version.TryParse(lines[1], out var version) || version.ToString(3) != lines[1] ||
            !long.TryParse(lines[2], NumberStyles.None, CultureInfo.InvariantCulture, out var size) ||
            size <= 0 || size > 350_000_000 || !Regex.IsMatch(lines[3], "^[0-9a-f]{64}$"))
            throw new InvalidDataException("Invalid Windows metadata");
        byte[] data = Encoding.UTF8.GetBytes(string.Join("\n", lines.Take(4)) + "\n");
        var signature = Convert.FromBase64String(lines[4]);
        if (signature.Length != Ed25519.SignatureSize || key.Length != Ed25519.PublicKeySize ||
            !Ed25519.Verify(signature,0,key,0,data,0,data.Length))
            throw new InvalidDataException("Untrusted release");
        return new ReleaseInfo { VersionText = lines[1], Size = size, Digest = lines[3] };
    }

    internal static string Hash(Stream stream)
    {
        using var sha = SHA256.Create();
        return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","").ToLowerInvariant();
    }

    internal bool Matches(string file)
    {
        if (!File.Exists(file)) return false;
        using var stream = File.OpenRead(file);
        return stream.Length == Size && Hash(stream) == Digest;
    }
}
