using System;
using System.IO;
using Votely;

var folder = Directory.CreateTempSubdirectory("VotelyChecks");
CoreChecks.Run(folder.FullName, Console.WriteLine);

if (args.Length >= 2)
{
    using var decoder = new SpeechDecoder(Path.GetFullPath(args[0]));
    foreach (string file in args[1..])
    {
        var samples = WaveFile.Read(file);
        decoder.Begin();
        bool heard = false;
        foreach (var part in System.Linq.Enumerable.Chunk(samples, 1280))
            heard |= decoder.Accept(part, part.Length).Length > 0;
        string text = decoder.Finish();
        var items = Mandarin.Split(text, DateTime.Now);
        Console.WriteLine($"{Path.GetFileNameWithoutExtension(file)} {heard} {text} → " +
            string.Join(" | ", items.ConvertAll(n => $"{n.Text} {n.Reminder:MM/dd HH:mm} {n.Deadline:MM/dd HH:mm}")));
        if (!heard || text.Length == 0) throw new InvalidDataException(file);
    }
    decoder.Begin();
    decoder.Accept(new short[32000], 32000);
    if (decoder.Finish().Length != 0) throw new InvalidDataException("Silence was transcribed");
}
