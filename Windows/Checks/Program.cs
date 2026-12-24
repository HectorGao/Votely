using System;
using System.IO;
using System.Linq;
using Votely;

var folder = Directory.CreateTempSubdirectory("VotelyChecks");
var reference = File.ReadAllLines(Path.Combine(AppContext.BaseDirectory, "Mandarin.tsv"));
var now = new DateTime(2026, 12, 18, 9, 0, 0, DateTimeKind.Local);
string Minutes(DateTime? time) => time.HasValue ? ((int)(time.Value - now).TotalMinutes).ToString() : "-";
int differences = 0;
foreach (var row in reference)
{
    var input = row.Split('\t')[0];
    var notes = Mandarin.Split(input.Replace("\\n", "\n"), now);
    var fields = notes.Select(n => string.Join("|", n.Text.Replace("\n", "\\n"), Minutes(n.Reminder), Minutes(n.Deadline),
        n.Repeat.ToString().ToLowerInvariant(), n.AllDay ? "day" : "time",
        string.Join("/", (n.Choices ?? Array.Empty<DateTime>()).Select(x => Minutes(x)))));
    var observed = input + "\t" + (Mandarin.NeedsReview(notes) ? "review" : "save") + "\t" + string.Join("\t", fields);
    if (observed != row)
    {
        Console.WriteLine($"Mac {row}\nWin {observed}");
        differences++;
    }
}
if (differences != 0) throw new InvalidDataException($"{differences} Mac/Windows grammar differences");
Console.WriteLine($"PASS {reference.Length} Mac/Windows grammar comparisons");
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
