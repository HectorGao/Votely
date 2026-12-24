using System;
using System.Collections.Concurrent;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Threading;
using static Votely.UI;

namespace Votely;

// UI work stays on the dispatcher. Each press gets an independent stop signal
// and PCM queue. Late results from an escaped or hidden editor cannot pin a note.
internal sealed class Dictation : IDisposable
{
    private sealed class Take
    {
        public readonly ManualResetEvent Stop = new(false);
        public readonly BlockingCollection<short[]> Audio = new(2400);
        public volatile bool Cancelled;
        public Exception CaptureError;
    }

    private readonly Dispatcher dispatcher;
    private readonly bool allowAudio;
    private readonly string folder;
    private readonly object worker = new();
    private SpeechDecoder decoder;
    private Take active;
    public bool Busy => active != null;
    internal short[] Fixture { get; set; }
    internal bool HoldFixture { get; set; }
    internal int PartialCount { get; private set; }
    internal string LastTranscript { get; private set; }
    internal string LastFailure { get; private set; }
    internal string ResourceFolder { get; private set; }

    public Dictation(Dispatcher dispatcher, bool allowAudio, string folder)
    {
        this.dispatcher = dispatcher;
        this.allowAudio = allowAudio;
        this.folder = folder;
    }

    internal static string Fallback => T(
        "无法打开麦克风。检查默认输入设备及「隐私和安全性 → 麦克风」中的桌面应用权限。",
        "Check your default input device and desktop app access in Privacy & security → Microphone.");

    internal static string NoSpeech => T("没有听清。请靠近麦克风重试，也可以打字。", "No speech heard. Try again closer to the mic or type a note.");

    internal void Start(Action<string, bool> result, Action<string> ended, Action listening = null)
    {
        if (Busy) return;
        var sample = allowAudio ? null : Fixture;
        Fixture = null;
        bool hold = HoldFixture;
        HoldFixture = false;
        LastFailure = LastTranscript = null;
        PartialCount = 0;
        if (!allowAudio && sample == null) { ended(Fallback); return; }
        var take = active = new Take();
        void Post(Action callback) => dispatcher.BeginInvoke(new Action(() => { if (active == take) callback(); }));
        void Ready() => Post(() => { if (!take.Stop.WaitOne(0)) listening?.Invoke(); });

        var capture = Task.Factory.StartNew(() =>
        {
            try
            {
                int count = 0;
                void Queue(short[] block)
                {
                    if (take.Cancelled) return;
                    if (!take.Audio.TryAdd(block)) throw new IOException("Capture queue full");
                    count += block.Length;
                    if (count >= 120 * SpeechDecoder.Rate) take.Stop.Set();
                }
                if (sample == null) Microphone.Capture(take.Stop, Queue, Ready);
                else
                {
                    Ready();
                    for (int i = 0; i < sample.Length && !take.Cancelled; i += 800)
                    {
                        short[] block = new short[Math.Min(800, sample.Length - i)];
                        Array.Copy(sample, i, block, 0, block.Length);
                        Queue(block);
                    }
                    if (hold) take.Stop.WaitOne(10000);
                }
            }
            catch (Exception ex) { take.CaptureError = ex; }
            finally { take.Audio.CompleteAdding(); }
        }, CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);

        Task.Run(() =>
        {
            string transcript = "", error = null, failure = null;
            try
            {
                lock (worker)
                {
                    if (!take.Cancelled)
                    {
                        bool begun = false;
                        string last = "";
                        foreach (var block in take.Audio.GetConsumingEnumerable())
                        {
                            if (take.Cancelled) break;
                            if (decoder == null)
                            {
                                ResourceFolder = SpeechAssets.Prepare(folder, true);
                                decoder = new SpeechDecoder(ResourceFolder);
                            }
                            if (!begun) { decoder.Begin(); begun = true; }
                            var text = decoder.Accept(block, block.Length);
                            if (text.Length == 0 || text == last) continue;
                            last = text;
                            Post(() => { PartialCount++; result(text, false); });
                        }
                        if (begun)
                        {
                            if (take.Cancelled) decoder.Reset();
                            else transcript = decoder.Finish();
                        }
                    }
                }
            }
            catch (Exception ex)
            {
                failure = ex.ToString();
                error = T("离线识别初始化失败。请检查磁盘空间或重新下载完整的 Votely。", "Couldn’t start offline recognition. Check disk space or download Votely again.");
            }
            finally
            {
                take.Stop.Set();
                capture.Wait();
                take.Audio.Dispose();
            }
            if (take.CaptureError != null)
            {
                failure = take.CaptureError.ToString();
                error = take.CaptureError is Microphone.InputError input && input.Code == 4
                    ? T("麦克风正在被其他应用独占。请关闭占用后重试。", "Another app is using the microphone exclusively. Close it and retry.")
                    : Fallback;
            }
            if (error == null && string.IsNullOrWhiteSpace(transcript)) error = NoSpeech;
            dispatcher.BeginInvoke(new Action(() =>
            {
                take.Stop.Dispose();
                if (active != take) return;
                LastTranscript = transcript;
                LastFailure = failure;
                if (!string.IsNullOrWhiteSpace(transcript)) result(transcript, true);
                active = null;
                ended(error);
            }));
        });
    }

    public void Finish() => active?.Stop.Set();

    public void Cancel()
    {
        if (active == null) return;
        active.Cancelled = true;
        active.Stop.Set();
        active = null;
    }

    public void Dispose()
    {
        Cancel();
        lock (worker) { decoder?.Dispose(); decoder = null; }
    }
}
