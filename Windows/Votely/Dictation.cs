using System;
using System.Linq;
using System.Speech.Recognition;
using System.Windows.Threading;
using static Votely.UI;

namespace Votely;

// Only the in-process recognizer is started here. Windows voice typing is
// offered as a separate user-initiated option, never activated by this app.
internal sealed class Dictation : IDisposable
{
    private readonly Dispatcher dispatcher;
    private readonly bool allowAudio;
    private SpeechRecognitionEngine engine;
    private bool stopping;
    public bool Busy => engine != null;
    public Dictation(Dispatcher dispatcher, bool allowAudio) { this.dispatcher = dispatcher; this.allowAudio = allowAudio; }

    internal static string Fallback => T(
        "本机普通话识别不可用。请检查语音包和麦克风权限，也可在输入框按 Win + H 使用系统联网语音键入。",
        "Local Mandarin recognition unavailable. Check speech packs and microphone access, or press Win + H in the text box for online voice typing.");

    public void Start(Action<string, bool> result, Action<string> ended)
    {
        if (Busy) return;
        try
        {
            var language = SpeechRecognitionEngine.InstalledRecognizers()
                .FirstOrDefault(r => r.Culture.Name.Equals("zh-CN", StringComparison.OrdinalIgnoreCase));
            if (language == null || !allowAudio) { ended(Fallback); return; }
            var current = engine = new SpeechRecognitionEngine(language);
            current.LoadGrammar(new DictationGrammar());
            current.SetInputToDefaultAudioDevice();
            stopping = false;
            bool received = false;
            void Post(Action action) => dispatcher.BeginInvoke(new Action(() => { if (current == engine) action(); }));
            current.SpeechHypothesized += (_, e) => Post(() => result(e.Result.Text, false));
            current.SpeechRecognized += (_, e) => Post(() =>
            {
                if (string.IsNullOrWhiteSpace(e.Result?.Text)) return;
                received = true;
                result(e.Result.Text, true);
            });
            current.RecognizeCompleted += (_, e) => Post(() =>
            {
                engine = null;
                current.Dispose();
                ended(e.Error != null ? Fallback : received ? null : T("没有听清，再试一次或键入便签。","No speech heard. Try again or type a note."));
            });
            current.RecognizeAsync(RecognizeMode.Multiple);
        }
        catch (Exception)
        {
            Dispose();
            ended(Fallback);
        }
    }

    public void Finish()
    {
        if (!Busy || stopping) return;
        stopping = true;
        try { engine.RecognizeAsyncStop(); }
        catch (InvalidOperationException) { /* completion is already queued */ }
    }

    public void Dispose()
    {
        var current = engine;
        engine = null;
        if (current == null) return;
        try { current.RecognizeAsyncCancel(); } catch (InvalidOperationException) { }
        current.Dispose();
    }
}
