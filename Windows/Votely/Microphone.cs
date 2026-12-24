using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

namespace Votely;

// WinMM converts the default input to the decoder's mono PCM format. The
// event callback never calls managed code. Capture and decoding have separate
// workers so cold model loading cannot eat the start of the first sentence.
internal static class Microphone
{
    internal sealed class InputError : Exception
    {
        public readonly uint Code;
        internal InputError(uint code) : base("waveIn " + code) { Code = code; }
    }
    private static void Check(uint code) { if (code != 0) throw new InputError(code); }

    internal static void Capture(WaitHandle stop, Action<short[]> send, Action listening)
    {
        const int rate = SpeechDecoder.Rate;
        const int size = rate / 20 * 2;
        const int done = 1;
        var fmt = new Format { Encoding = 1, Channels = 1, Rate = rate, Bytes = rate * 2, Align = 2, Bits = 16 };
        using var ready = new AutoResetEvent(false);
        var events = new WaitHandle[] { stop, ready };
        int length = Marshal.SizeOf<Header>();
        int next = 0;
        var buffers = new List<IntPtr>();
        Check(waveInOpen(out var device, uint.MaxValue, ref fmt, ready.SafeWaitHandle.DangerousGetHandle(), IntPtr.Zero, 0x50000));
        try
        {
            for (int i = 0; i < 12; i++)
            {
                var address = Marshal.AllocHGlobal(length + size);
                buffers.Add(address);
                var header = new Header { Data = IntPtr.Add(address, length), Length = size };
                Marshal.StructureToPtr(header, address, false);
                Check(waveInPrepareHeader(device, address, length));
                Check(waveInAddBuffer(device, address, length));
            }
            if (stop.WaitOne(0)) return;
            Check(waveInStart(device));
            listening();
            void ReadAvailable(bool stopped)
            {
                for (int i = 0; i < buffers.Count; i++)
                {
                    var address = buffers[next];
                    var header = Marshal.PtrToStructure<Header>(address);
                    if ((header.Flags & done) == 0) break;
                    if (header.Recorded > 0 && header.Recorded <= size)
                    {
                        var pcm = new short[header.Recorded / 2];
                        Marshal.Copy(header.Data, pcm, 0, pcm.Length);
                        send(pcm);
                    }
                    next = (next + 1) % buffers.Count;
                    if (!stopped) Check(waveInAddBuffer(device, address, length));
                }
            }
            while (true)
            {
                int signal = WaitHandle.WaitAny(events, 4500);
                if (signal == 0) break;
                if (signal == WaitHandle.WaitTimeout) throw new InputError(6);
                ReadAvailable(false);
            }
            // A final buffer can be shorter than 50 ms when the key is released.
            Check(waveInReset(device));
            ReadAvailable(true);
        }
        finally
        {
            waveInReset(device);
            foreach (var address in buffers)
            {
                // Never free memory that a faulty driver still claims to own.
                if (waveInUnprepareHeader(device, address, length) != 33) Marshal.FreeHGlobal(address);
            }
            waveInClose(device);
            GC.KeepAlive(ready);
        }
    }

    [StructLayout(LayoutKind.Sequential, Pack = 2)]
    private struct Format
    {
        public ushort Encoding, Channels;
        public uint Rate, Bytes;
        public ushort Align, Bits, Extra;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct Header
    {
        public IntPtr Data;
        public int Length, Recorded;
        public UIntPtr User;
        public int Flags, Loops;
        public IntPtr Next;
        public UIntPtr Reserved;
    }
    [DllImport("winmm.dll")] private static extern uint waveInOpen(out IntPtr handle, uint id, ref Format format,
        IntPtr callback, IntPtr instance, int flags);
    [DllImport("winmm.dll")] private static extern uint waveInPrepareHeader(IntPtr h, IntPtr header, int size);
    [DllImport("winmm.dll")] private static extern uint waveInUnprepareHeader(IntPtr h, IntPtr header, int size);
    [DllImport("winmm.dll")] private static extern uint waveInAddBuffer(IntPtr h, IntPtr header, int size);
    [DllImport("winmm.dll")] private static extern uint waveInStart(IntPtr h);
    [DllImport("winmm.dll")] private static extern uint waveInReset(IntPtr h);
    [DllImport("winmm.dll")] private static extern uint waveInClose(IntPtr h);
}
