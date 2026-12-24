using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace Votely;

// The recognizer is shared by consecutive sessions on one worker. Each utterance
// gets its own stream. No microphone, Windows language pack or network in this layer.
internal sealed class SpeechDecoder : IDisposable
{
    internal const int Rate = 16000;
    private IntPtr recognizer;
    private IntPtr stream;
    private string partial = "";

    public SpeechDecoder(string directory)
    {
        var config = new Config
        {
            Rate = Rate, Features = 80, Threads = Math.Max(1, Math.Min(Environment.ProcessorCount - 1, 3)),
            Encoder = Path.Combine(directory, "encoder.onnx"),
            Decoder = Path.Combine(directory, "decoder.onnx"),
            Joiner = Path.Combine(directory, "joiner.onnx"),
            Tokens = Path.Combine(directory, "tokens.txt")
        };
        recognizer = SherpaOnnxCreateOnlineRecognizer(ref config);
        if (recognizer == IntPtr.Zero) throw new InvalidDataException("Could not initialize Mandarin model");
    }

    internal void Begin()
    {
        Reset();
        stream = SherpaOnnxCreateOnlineStream(recognizer);
        if (stream == IntPtr.Zero) throw new InvalidOperationException("Could not start recognition");
    }

    internal void Reset()
    {
        if (stream != IntPtr.Zero) SherpaOnnxDestroyOnlineStream(stream);
        stream = IntPtr.Zero;
        partial = "";
    }

    internal string Accept(short[] pcm, int count)
    {
        if (stream == IntPtr.Zero || count < 0 || count > pcm.Length) throw new InvalidOperationException();
        if (count == 0) return partial;
        var samples = new float[count];
        for (int i = 0; i < count; i++) samples[i] = pcm[i] / 32768f;
        SherpaOnnxOnlineStreamAcceptWaveform(stream, Rate, samples, count);
        if (Drain()) partial = Text(false);
        return partial;
    }

    internal string Finish()
    {
        if (stream == IntPtr.Zero) throw new InvalidOperationException();
        // Flush the streaming model's right context even on an immediate key-up.
        var pad = new float[Rate * 8 / 10];
        SherpaOnnxOnlineStreamAcceptWaveform(stream, Rate, pad, pad.Length);
        SherpaOnnxOnlineStreamInputFinished(stream);
        Drain();
        var text = Text(true);
        Reset();
        return text;
    }

    private bool Drain()
    {
        bool updated = false;
        while (SherpaOnnxIsOnlineStreamReady(recognizer, stream) != 0)
        {
            SherpaOnnxDecodeOnlineStream(recognizer, stream);
            updated = true;
        }
        return updated;
    }

    private static string Utf8(IntPtr ptr)
    {
        if (ptr == IntPtr.Zero) return "";
        int size = 0;
        while (Marshal.ReadByte(ptr, size) != 0) size++;
        byte[] bytes = new byte[size];
        Marshal.Copy(ptr, bytes, 0, size);
        return Encoding.UTF8.GetString(bytes);
    }

    private string Text(bool withPauses)
    {
        IntPtr ptr = SherpaOnnxGetOnlineStreamResult(recognizer, stream);
        if (ptr == IntPtr.Zero) return "";
        try
        {
            var result = Marshal.PtrToStructure<Result>(ptr);
            var raw = Utf8(result.Text).Trim();
            if (!withPauses || result.Count < 2 || result.Timestamps == IntPtr.Zero ||
                result.TokenArray == IntPtr.Zero) return raw;
            // Token timestamps let a natural pause act as a comma in a list.
            // Leave byte/BPE fragments untouched if they do not map exactly.
            var times = new float[result.Count];
            Marshal.Copy(result.Timestamps, times, 0, result.Count);
            var tokens = new string[result.Count];
            for (int i = 0; i < tokens.Length; i++)
                tokens[i] = Utf8(Marshal.ReadIntPtr(result.TokenArray, i * IntPtr.Size)).Replace('▁', ' ');
            if (string.Concat(tokens).Trim() != raw) return raw;
            var spaced = new StringBuilder(tokens[0]);
            for (int i = 1; i < tokens.Length; i++)
            {
                if (times[i] - times[i - 1] >= .68f) spaced.Append('，');
                spaced.Append(tokens[i]);
            }
            return Mandarin.PunctuateSpeech(spaced.ToString().Trim());
        }
        finally { SherpaOnnxDestroyOnlineRecognizerResult(ptr); }
    }

    public void Dispose()
    {
        Reset();
        if (recognizer != IntPtr.Zero) SherpaOnnxDestroyOnlineRecognizer(recognizer);
        recognizer = IntPtr.Zero;
    }

    // Layout of SherpaOnnxOnlineRecognizerConfig in the pinned v2.0.4 C API.
    // The nested C structs here are consecutive pointer-sized fields, except
    // for the trailing alignment after CTC max_active.
    [StructLayout(LayoutKind.Sequential)]
    private struct Config
    {
        public int Rate, Features;
        [MarshalAs(UnmanagedType.LPUTF8Str)] public string Encoder;
        [MarshalAs(UnmanagedType.LPUTF8Str)] public string Decoder;
        [MarshalAs(UnmanagedType.LPUTF8Str)] public string Joiner;
        public IntPtr ParaformerEncoder, ParaformerDecoder, Ctc;
        [MarshalAs(UnmanagedType.LPUTF8Str)] public string Tokens;
        public int Threads;
        public IntPtr Provider;
        public int Debug;
        public IntPtr Model, Unit, Bpe, TokensBuffer;
        public int TokensLength;
        public IntPtr Nemo, Tone, Kaldi;
        public IntPtr Method;
        public int Paths, Endpoint;
        public float Rule1, Rule2, Rule3;
        public IntPtr Hotwords;
        public float Score;
        public IntPtr Graph;
        public int MaxActive;
        public IntPtr Rules, Archives;
        public float Penalty;
        public IntPtr HotwordsBuffer;
        public int HotwordsLength;
        public IntPtr Dictionary, Lexicon, Homophones;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Result
    {
        public IntPtr Text, Tokens, TokenArray, Timestamps;
        public int Count;
        public IntPtr Json;
    }

    private const string Lib = "sherpa-onnx-c-api";
    [DllImport(Lib)] private static extern IntPtr SherpaOnnxCreateOnlineRecognizer(ref Config config);
    [DllImport(Lib)] private static extern void SherpaOnnxDestroyOnlineRecognizer(IntPtr model);
    [DllImport(Lib)] private static extern IntPtr SherpaOnnxCreateOnlineStream(IntPtr model);
    [DllImport(Lib)] private static extern void SherpaOnnxDestroyOnlineStream(IntPtr stream);
    [DllImport(Lib)] private static extern void SherpaOnnxOnlineStreamAcceptWaveform(IntPtr stream, int rate, [In] float[] samples, int count);
    [DllImport(Lib)] private static extern void SherpaOnnxOnlineStreamInputFinished(IntPtr stream);
    [DllImport(Lib)] private static extern int SherpaOnnxIsOnlineStreamReady(IntPtr model, IntPtr stream);
    [DllImport(Lib)] private static extern void SherpaOnnxDecodeOnlineStream(IntPtr model, IntPtr stream);
    [DllImport(Lib)] private static extern IntPtr SherpaOnnxGetOnlineStreamResult(IntPtr model, IntPtr stream);
    [DllImport(Lib)] private static extern void SherpaOnnxDestroyOnlineRecognizerResult(IntPtr result);
}
