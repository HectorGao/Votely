using System;
using System.IO;
using System.Text;

namespace Votely;

// Only used by the isolated acceptance tests. Production audio is in memory.
internal static class WaveFile
{
    internal static short[] Read(string file)
    {
        using var r = new BinaryReader(File.OpenRead(file));
        string Tag() => Encoding.ASCII.GetString(r.ReadBytes(4));
        if (Tag() != "RIFF" || r.ReadUInt32() > 8000000 || Tag() != "WAVE") throw new InvalidDataException();
        bool pcm = false;
        while (r.BaseStream.Position + 8 <= r.BaseStream.Length)
        {
            var type = Tag();
            int size = r.ReadInt32();
            if (size < 0 || size > 8000000 || r.BaseStream.Position + size > r.BaseStream.Length) throw new InvalidDataException();
            long end = r.BaseStream.Position + size + (size & 1);
            if (type == "fmt " && size >= 16)
            {
                pcm = r.ReadUInt16() == 1 && r.ReadUInt16() == 1 && r.ReadUInt32() == SpeechDecoder.Rate &&
                    r.ReadUInt32() == SpeechDecoder.Rate * 2 && r.ReadUInt16() == 2 && r.ReadUInt16() == 16;
            }
            else if (type == "data" && pcm && size > 0 && size % 2 == 0)
            {
                var samples = new short[size / 2];
                Buffer.BlockCopy(r.ReadBytes(size), 0, samples, 0, size);
                return samples;
            }
            r.BaseStream.Position = end;
        }
        throw new InvalidDataException("Expected 16-bit PCM, mono, 16000 Hz");
    }
}
