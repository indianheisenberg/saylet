using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32;

namespace Saylet;

/// Records the microphone as mono 16 kHz floats. Each recording has its own thread, so a slow device (Bluetooth)
/// never holds up anything else.
sealed class Recorder
{
    const int Rate = 16000, Chunk = 640; // 40 ms
    const uint Mapper = 0xFFFFFFFF, Done = 1;

    readonly ManualResetEventSlim stop = new();
    int tail;

    /// Gets every piece of the recording, and its loudness (0...1). This and the callbacks of Start are called on the
    /// recording's thread.
    public Action<float[], float>? OnAudio;
    /// Set once the recording ended.
    public TimeSpan Length { get; private set; }
    public bool Silent { get; private set; } = true;

    public static List<string> Devices()
    {
        var names = new List<string>();
        for (var i = 0u; i < Native.waveInGetNumDevs(); i++)
            names.Add(Native.waveInGetDevCapsW((UIntPtr)i, out var caps, Marshal.SizeOf<Native.WaveInCaps>()) == 0 ? caps.name : "");
        return names;
    }

    /// Whether Windows' privacy settings let desktop apps use the microphone.
    public static bool IsAllowed()
    {
        const string key = @"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone";
        static bool Denied(RegistryKey root, string path)
        {
            using var k = root.OpenSubKey(path);
            return k?.GetValue("Value") as string == "Deny";
        }
        return !Denied(Registry.LocalMachine, key) && !Denied(Registry.CurrentUser, key) && !Denied(Registry.CurrentUser, key + @"\NonPackaged");
    }

    /// `device`: a name from Devices(), or empty for the one Windows uses.
    /// `ended` comes exactly once, after the last OnAudio, with what went wrong or null.
    public void Start(string device, Action started, Action<string?> ended) =>
        new Thread(() =>
        {
            string? wrong = null;
            try { Record(device, started); }
            catch (CoreException e) { wrong = e.Message; }
            ended(wrong);
        }) { IsBackground = true, Name = "microphone", Priority = ThreadPriority.Highest }.Start();

    /// `tail`: for how many ms to go on listening first, for the end of the last word.
    public void Stop(int tail)
    {
        this.tail = tail;
        stop.Set();
    }

    static uint Find(string device)
    {
        var i = device == "" ? -1 : Devices().IndexOf(device);
        return i < 0 ? Mapper : (uint)i;
    }

    void Record(string device, Action started)
    {
        if (!IsAllowed()) throw new CoreException("Windows doesn't let apps use the microphone. Open Saylet's settings to allow it.");
        if (Native.waveInGetNumDevs() == 0) throw new CoreException("No microphone found");
        var format = new Native.WaveFormat { tag = 1, channels = 1, rate = Rate, bytesPerSecond = Rate * 2, blockAlign = 2, bits = 16 };
        using var ready = new AutoResetEvent(false);
        const uint callbackEvent = 0x50000, convert = 4;
        if (Native.waveInOpen(out var h, Find(device), ref format, ready.SafeWaitHandle.DangerousGetHandle(), IntPtr.Zero, callbackEvent | (device == "" ? 0 : convert)) != 0)
            throw new CoreException("The microphone couldn't be started. Another app may be using it.");

        var size = Marshal.SizeOf<Native.WaveHeader>();
        var headers = new IntPtr[12];
        long samples = 0;
        var next = 0; // buffers come back in the order they were given
        var gone = false;

        bool Take()
        {
            var header = Marshal.PtrToStructure<Native.WaveHeader>(headers[next]);
            if ((header.flags & Done) == 0) return false;
            var chunk = new short[header.recorded / 2];
            if (chunk.Length > 0) Marshal.Copy(header.data, chunk, 0, chunk.Length);
            if (chunk.Length == 0) return true;
            var pcm = new float[chunk.Length];
            double sum = 0;
            for (var i = 0; i < pcm.Length; i++)
            {
                pcm[i] = chunk[i] / 32768f;
                sum += pcm[i] * pcm[i];
            }
            samples += pcm.Length;
            if (sum > 0) Silent = false;
            OnAudio?.Invoke(pcm, Level(sum / pcm.Length));
            return true;
        }

        try
        {
            for (var i = 0; i < headers.Length; i++)
            {
                headers[i] = Marshal.AllocHGlobal(size + Chunk * 2);
                Marshal.StructureToPtr(new Native.WaveHeader { data = headers[i] + size, length = Chunk * 2 }, headers[i], false);
                if (Native.waveInPrepareHeader(h, headers[i], size) != 0 || Native.waveInAddBuffer(h, headers[i], size) != 0)
                    throw new CoreException("The microphone couldn't be started");
            }
            if (Native.waveInStart(h) != 0) throw new CoreException("The microphone couldn't be started");
            started();
            Stopwatch? ending = null;
            while (ending == null || ending.ElapsedMilliseconds < tail)
            {
                if (gone) { stop.Wait(); break; } // unplugged: keep what was said until then
                ready.WaitOne(20);
                while (!gone && Take())
                {
                    if (Native.waveInAddBuffer(h, headers[next], size) != 0) gone = true;
                    next = (next + 1) % headers.Length;
                }
                if (ending == null && stop.IsSet) ending = Stopwatch.StartNew();
            }
            Native.waveInReset(h); // hands back every buffer, also the one being filled
            for (var i = 0; !gone && i < headers.Length && Take(); i++) next = (next + 1) % headers.Length;
        }
        finally
        {
            Native.waveInReset(h);
            foreach (var header in headers.Where(p => p != IntPtr.Zero))
            {
                Native.waveInUnprepareHeader(h, header, size);
                Marshal.FreeHGlobal(header);
            }
            Native.waveInClose(h);
            Length = TimeSpan.FromSeconds(samples / (double)Rate);
        }
    }

    /// -55...-15 dB
    static float Level(double power) => (float)Math.Max(0, Math.Min(1, (10 * Math.Log10(Math.Max(power, 1e-12)) + 55) / 40));
}
