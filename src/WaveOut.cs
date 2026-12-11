// Plays 16-bit mono PCM on a chosen output device through winmm (waveOut).
// Loaded from PowerShell with Add-Type. Keep this file ASCII only.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

public static class BtkWaveOut
{
    [StructLayout(LayoutKind.Sequential)]
    struct WAVEFORMATEX
    {
        public ushort wFormatTag, nChannels;
        public uint nSamplesPerSec, nAvgBytesPerSec;
        public ushort nBlockAlign, wBitsPerSample, cbSize;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct WAVEHDR
    {
        public IntPtr lpData;
        public uint dwBufferLength, dwBytesRecorded;
        public IntPtr dwUser;
        public uint dwFlags, dwLoops;
        public IntPtr lpNext, reserved;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct WAVEOUTCAPS
    {
        public ushort wMid, wPid;
        public uint vDriverVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string szPname;
        public uint dwFormats;
        public ushort wChannels, wReserved1;
        public uint dwSupport;
    }

    [DllImport("winmm.dll")] static extern uint waveOutGetNumDevs();
    [DllImport("winmm.dll", CharSet = CharSet.Unicode)] static extern uint waveOutGetDevCapsW(UIntPtr id, ref WAVEOUTCAPS caps, uint size);
    [DllImport("winmm.dll")] static extern uint waveOutOpen(out IntPtr h, UIntPtr id, ref WAVEFORMATEX fmt, IntPtr cb, IntPtr inst, uint flags);
    [DllImport("winmm.dll")] static extern uint waveOutPrepareHeader(IntPtr h, IntPtr hdr, uint size);
    [DllImport("winmm.dll")] static extern uint waveOutUnprepareHeader(IntPtr h, IntPtr hdr, uint size);
    [DllImport("winmm.dll")] static extern uint waveOutWrite(IntPtr h, IntPtr hdr, uint size);
    [DllImport("winmm.dll")] static extern uint waveOutReset(IntPtr h);
    [DllImport("winmm.dll")] static extern uint waveOutClose(IntPtr h);

    const uint WHDR_DONE = 1;
    public const int DefaultDevice = -1;
    public const int NotFound = -2;

    public static string[] GetDeviceNames()
    {
        var list = new List<string>();
        uint n = waveOutGetNumDevs();
        for (uint i = 0; i < n; i++)
        {
            var caps = new WAVEOUTCAPS();
            if (waveOutGetDevCapsW(new UIntPtr(i), ref caps, (uint)Marshal.SizeOf(typeof(WAVEOUTCAPS))) == 0)
                list.Add(caps.szPname ?? "");
            else
                list.Add("");
        }
        return list.ToArray();
    }

    // Empty name = default device. waveOut names are cut to 31 chars, so a prefix match is accepted.
    public static int FindDevice(string name)
    {
        if (string.IsNullOrEmpty(name)) return DefaultDevice;
        string[] names = GetDeviceNames();
        for (int i = 0; i < names.Length; i++)
            if (string.Equals(names[i], name, StringComparison.OrdinalIgnoreCase)) return i;
        for (int i = 0; i < names.Length; i++)
            if (names[i].Length > 0 && (name.StartsWith(names[i], StringComparison.OrdinalIgnoreCase)
                                        || names[i].StartsWith(name, StringComparison.OrdinalIgnoreCase))) return i;
        return NotFound;
    }

    // Sine wave as 16-bit mono PCM bytes. fadeMs > 0 adds a fade in/out (for the audible test tone).
    public static byte[] MakeSine(double freqHz, int amplitude, int rate, double seconds, int fadeMs)
    {
        int samples = (int)(rate * seconds);
        int fade = rate * fadeMs / 1000;
        var pcm = new byte[samples * 2];
        double step = 2 * Math.PI * freqHz / rate;
        for (int i = 0; i < samples; i++)
        {
            double g = 1.0;
            if (fade > 0)
            {
                if (i < fade) g = (double)i / fade;
                else if (i > samples - fade) g = (double)(samples - i) / fade;
            }
            short v = (short)Math.Round(amplitude * g * Math.Sin(step * i));
            pcm[2 * i] = (byte)(v & 0xff);
            pcm[2 * i + 1] = (byte)((v >> 8) & 0xff);
        }
        return pcm;
    }

    // Plays the buffer to the end (blocking). Returns "ok" or a short error text.
    public static string Play(int device, byte[] pcm, int rate, int timeoutMs)
    {
        var fmt = new WAVEFORMATEX
        {
            wFormatTag = 1, nChannels = 1, nSamplesPerSec = (uint)rate,
            nAvgBytesPerSec = (uint)(rate * 2), nBlockAlign = 2, wBitsPerSample = 16, cbSize = 0
        };
        UIntPtr id = device < 0 ? new UIntPtr(0xFFFFFFFFu) : new UIntPtr((uint)device);
        IntPtr h;
        uint r = waveOutOpen(out h, id, ref fmt, IntPtr.Zero, IntPtr.Zero, 0);
        if (r != 0) return "open failed (MMRESULT " + r + ")";

        int hdrSize = Marshal.SizeOf(typeof(WAVEHDR));
        IntPtr data = Marshal.AllocHGlobal(pcm.Length);
        IntPtr hdr = Marshal.AllocHGlobal(hdrSize);
        string result = "ok";
        try
        {
            Marshal.Copy(pcm, 0, data, pcm.Length);
            var wh = new WAVEHDR { lpData = data, dwBufferLength = (uint)pcm.Length };
            Marshal.StructureToPtr(wh, hdr, false);
            r = waveOutPrepareHeader(h, hdr, (uint)hdrSize);
            if (r != 0) return "prepare failed (MMRESULT " + r + ")";
            r = waveOutWrite(h, hdr, (uint)hdrSize);
            if (r != 0) return "write failed (MMRESULT " + r + ")";
            var sw = Stopwatch.StartNew();
            while (true)
            {
                var cur = (WAVEHDR)Marshal.PtrToStructure(hdr, typeof(WAVEHDR));
                if ((cur.dwFlags & WHDR_DONE) != 0) break;
                if (sw.ElapsedMilliseconds > timeoutMs) { result = "timeout"; break; }
                Thread.Sleep(100);
            }
        }
        finally
        {
            waveOutReset(h);
            waveOutUnprepareHeader(h, hdr, (uint)hdrSize);
            waveOutClose(h);
            Marshal.FreeHGlobal(hdr);
            Marshal.FreeHGlobal(data);
        }
        return result;
    }
}
