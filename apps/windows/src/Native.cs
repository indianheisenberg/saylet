using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace Saylet;

/// The Windows functions the app uses.
static class Native
{
    public const int VK_SHIFT = 0x10, VK_CONTROL = 0x11, VK_MENU = 0x12, VK_ESCAPE = 0x1B, VK_SPACE = 0x20, VK_INSERT = 0x2D, VK_V = 0x56, VK_BACK = 8,
        VK_LWIN = 0x5B, VK_RWIN = 0x5C, VK_LSHIFT = 0xA0, VK_RSHIFT = 0xA1, VK_LCONTROL = 0xA2, VK_RCONTROL = 0xA3, VK_LMENU = 0xA4, VK_RMENU = 0xA5,
        VK_LBUTTON = 1, VK_NOTHING = 0xE8; // a key code that no keyboard and no app uses

    /// Marks the key events that Saylet itself sends.
    public static readonly UIntPtr OwnEvent = (UIntPtr)0x5341594Cu;

    [StructLayout(LayoutKind.Sequential)]
    public struct KeyboardHook { public uint vk, scan, flags, time; public UIntPtr extra; }

    public delegate IntPtr HookProc(int code, IntPtr wParam, IntPtr lParam);
    [DllImport("user32", SetLastError = true)] public static extern IntPtr SetWindowsHookExW(int id, HookProc proc, IntPtr module, uint thread);
    [DllImport("user32")] public static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr wParam, IntPtr lParam);
    [DllImport("kernel32", CharSet = CharSet.Unicode)] public static extern IntPtr GetModuleHandleW(string? name);

    [StructLayout(LayoutKind.Sequential)]
    public struct Msg { public IntPtr hwnd; public uint message; public IntPtr wParam, lParam; public uint time; public int x, y; }
    [DllImport("user32")] public static extern int GetMessageW(out Msg m, IntPtr hwnd, uint min, uint max);
    [DllImport("user32")] public static extern IntPtr DispatchMessageW(ref Msg m);
    [DllImport("user32")] public static extern UIntPtr SetTimer(IntPtr hwnd, UIntPtr id, uint ms, IntPtr proc);
    [DllImport("user32")] public static extern bool KillTimer(IntPtr hwnd, UIntPtr id);

    [DllImport("user32")] static extern short GetAsyncKeyState(int vk);
    public static bool IsDown(int vk) => (GetAsyncKeyState(vk) & 0x8000) != 0;
    public static bool WasPressed(int vk) => GetAsyncKeyState(vk) != 0;

    /// INPUT with a KEYBDINPUT. Its size is that of the larger MOUSEINPUT.
    [StructLayout(LayoutKind.Explicit, Size = 40)]
    struct KeyInput
    {
        [FieldOffset(0)] public uint type;
        [FieldOffset(8)] public ushort vk;
        [FieldOffset(10)] public ushort scan;
        [FieldOffset(12)] public uint flags;
        [FieldOffset(24)] public UIntPtr extra;
    }
    [DllImport("user32", SetLastError = true)] static extern uint SendInput(uint n, KeyInput[] inputs, int size);
    [DllImport("user32")] static extern uint MapVirtualKeyW(uint code, uint type);

    /// Presses or lets go of keys, in order.
    public static bool Send(params (int vk, bool down)[] keys)
    {
        var inputs = new KeyInput[keys.Length];
        for (var i = 0; i < keys.Length; i++)
        {
            var (vk, down) = keys[i];
            var extended = vk is VK_INSERT or VK_LWIN or VK_RWIN or VK_RCONTROL or VK_RMENU;
            inputs[i] = new KeyInput { type = 1, vk = (ushort)vk, scan = (ushort)MapVirtualKeyW((uint)vk, 0), flags = (extended ? 1u : 0) | (down ? 0u : 2), extra = OwnEvent };
        }
        return SendInput((uint)inputs.Length, inputs, Marshal.SizeOf<KeyInput>()) == inputs.Length;
    }

    [DllImport("user32")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint process);
    [DllImport("user32", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr hwnd, [Out] char[] name, int max);
    public static string ClassName(IntPtr hwnd)
    {
        var name = new char[256];
        return new string(name, 0, GetClassNameW(hwnd, name, name.Length));
    }

    [StructLayout(LayoutKind.Sequential)] struct ThreadInfo { public int size; public uint flags; public IntPtr active, focus, capture, menu, moveSize, caret; public Rect caretRect; }
    [DllImport("user32")] static extern bool GetGUIThreadInfo(uint thread, ref ThreadInfo info);

    /// Whether the cursor in `hwnd` is in one of Windows' own password boxes.
    public static bool IsPasswordBox(IntPtr hwnd)
    {
        var info = new ThreadInfo { size = Marshal.SizeOf<ThreadInfo>() };
        return GetGUIThreadInfo(GetWindowThreadProcessId(hwnd, out _), ref info) && info.focus != IntPtr.Zero
            && ClassName(info.focus).IndexOf("edit", StringComparison.OrdinalIgnoreCase) >= 0 && (GetWindowLongPtr(info.focus, -16).ToInt64() & 0x20) != 0;
    }

    [DllImport("user32", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr hwnd, int index);
    [DllImport("user32", EntryPoint = "SetWindowLongPtrW")] public static extern IntPtr SetWindowLongPtr(IntPtr hwnd, int index, IntPtr value);
    [DllImport("user32")] public static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int w, int h, uint flags);
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int left, top, right, bottom; }
    [StructLayout(LayoutKind.Sequential)] struct MonitorInfo { public int size; public Rect monitor, work; public uint flags; }
    [DllImport("user32")] static extern IntPtr MonitorFromWindow(IntPtr hwnd, uint flags);
    [DllImport("user32")] static extern bool GetMonitorInfoW(IntPtr monitor, ref MonitorInfo info);
    [DllImport("shcore")] static extern int GetDpiForMonitor(IntPtr monitor, int type, out uint x, out uint y);

    /// The usable area, in pixels, and the scale of the screen that `hwnd` is on.
    public static (Rect area, double scale) Screen(IntPtr hwnd)
    {
        var monitor = MonitorFromWindow(hwnd, 1);
        var info = new MonitorInfo { size = Marshal.SizeOf<MonitorInfo>() };
        GetMonitorInfoW(monitor, ref info);
        return (info.work, GetDpiForMonitor(monitor, 0, out var dpi, out _) == 0 ? dpi / 96.0 : 1);
    }

    [DllImport("kernel32")] static extern bool IsProcessorFeaturePresent(uint feature);
    public static bool HasAvx2 => IsProcessorFeaturePresent(40);

    [DllImport("dwmapi")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

    // Clipboard
    [DllImport("user32", SetLastError = true)] public static extern bool OpenClipboard(IntPtr owner);
    [DllImport("user32")] public static extern bool CloseClipboard();
    [DllImport("user32")] public static extern bool EmptyClipboard();
    [DllImport("user32")] public static extern uint EnumClipboardFormats(uint after);
    [DllImport("user32")] public static extern IntPtr GetClipboardData(uint format);
    [DllImport("user32")] public static extern IntPtr SetClipboardData(uint format, IntPtr data);
    [DllImport("user32")] public static extern uint GetClipboardSequenceNumber();
    [DllImport("user32", CharSet = CharSet.Unicode)] public static extern uint RegisterClipboardFormatW(string name);
    [DllImport("kernel32")] public static extern IntPtr GlobalAlloc(uint flags, UIntPtr bytes);
    [DllImport("kernel32")] public static extern IntPtr GlobalFree(IntPtr h);
    [DllImport("kernel32")] public static extern IntPtr GlobalLock(IntPtr h);
    [DllImport("kernel32")] public static extern bool GlobalUnlock(IntPtr h);
    [DllImport("kernel32")] public static extern UIntPtr GlobalSize(IntPtr h);

    // Processes
    [DllImport("kernel32")] static extern IntPtr OpenProcess(uint access, bool inherit, uint id);
    [DllImport("kernel32")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32")] static extern IntPtr GetCurrentProcess();
    [DllImport("advapi32")] static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
    [DllImport("advapi32")] static extern bool GetTokenInformation(IntPtr token, int what, out int value, int size, out int needed);

    static bool? TokenIsElevated(IntPtr process)
    {
        if (!OpenProcessToken(process, 8, out var token)) return null;
        var ok = GetTokenInformation(token, 20, out var elevated, 4, out _);
        CloseHandle(token);
        return ok ? elevated != 0 : null;
    }

    [DllImport("kernel32", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageNameW(IntPtr process, uint flags, StringBuilder name, ref int size);

    /// The name of the app that `hwnd` belongs to, or "".
    public static string AppName(IntPtr hwnd)
    {
        GetWindowThreadProcessId(hwnd, out var id);
        var process = OpenProcess(0x1000, false, id);
        if (process == IntPtr.Zero) return "";
        var path = new StringBuilder(1024);
        var size = path.Capacity;
        var ok = QueryFullProcessImageNameW(process, 0, path, ref size);
        CloseHandle(process);
        if (!ok) return "";
        try
        {
            var name = FileVersionInfo.GetVersionInfo(path.ToString()).FileDescription?.Trim();
            return string.IsNullOrEmpty(name) ? Path.GetFileNameWithoutExtension(path.ToString()) : name!;
        }
        catch (IOException) { return ""; }
    }

    /// Whether Windows keeps us from typing into `hwnd`, because it runs as administrator and we don't.
    public static bool IsOutOfReach(IntPtr hwnd)
    {
        if (TokenIsElevated(GetCurrentProcess()) != false) return false;
        GetWindowThreadProcessId(hwnd, out var id);
        var process = OpenProcess(0x1000, false, id);
        if (process == IntPtr.Zero) return false;
        var elevated = TokenIsElevated(process) ?? true; // refused to tell: it is above us
        CloseHandle(process);
        return elevated;
    }

    [StructLayout(LayoutKind.Sequential)] struct Throttling { public uint version, control, state; }
    [DllImport("kernel32")] static extern bool SetProcessInformation(IntPtr process, int what, ref Throttling value, int size);

    /// Windows slows down apps without a visible window to save power, and that would make dictation slow.
    public static void StayFast()
    {
        var t = new Throttling { version = 1, control = 1, state = 0 };
        try { SetProcessInformation(GetCurrentProcess(), 4, ref t, Marshal.SizeOf<Throttling>()); } catch (EntryPointNotFoundException) { }
    }

    [DllImport("kernel32", SetLastError = true)] static extern bool GetLogicalProcessorInformationEx(int relation, IntPtr buffer, ref int length);

    /// How many cores of the fastest kind there are.
    public static int PerformanceCores()
    {
        var length = 0;
        GetLogicalProcessorInformationEx(0, IntPtr.Zero, ref length);
        if (length <= 0) return Math.Max(1, Environment.ProcessorCount / 2);
        var buffer = Marshal.AllocHGlobal(length);
        try
        {
            if (!GetLogicalProcessorInformationEx(0, buffer, ref length)) return Math.Max(1, Environment.ProcessorCount / 2);
            var classes = new List<byte>();
            for (var at = 0; at < length; at += Marshal.ReadInt32(buffer, at + 4)) classes.Add(Marshal.ReadByte(buffer, at + 9));
            byte best = 0;
            foreach (var c in classes) best = Math.Max(best, c);
            return classes.FindAll(c => c == best).Count;
        }
        finally { Marshal.FreeHGlobal(buffer); }
    }

    // Microphone (winmm)
    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    public struct WaveFormat { public ushort tag, channels; public uint rate, bytesPerSecond; public ushort blockAlign, bits, extra; }
    [StructLayout(LayoutKind.Sequential)]
    public struct WaveHeader { public IntPtr data; public uint length, recorded; public IntPtr user; public uint flags, loops; public IntPtr next, reserved; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode, Pack = 1)]
    public struct WaveInCaps
    {
        public ushort manufacturer, product; public uint version;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string name;
        public uint formats; public ushort channels, reserved;
    }
    [DllImport("winmm")] public static extern uint waveInGetNumDevs();
    [DllImport("winmm")] public static extern uint waveInGetDevCapsW(UIntPtr device, out WaveInCaps caps, int size);
    [DllImport("winmm")] public static extern uint waveInOpen(out IntPtr h, uint device, ref WaveFormat format, IntPtr callback, IntPtr user, uint flags);
    [DllImport("winmm")] public static extern uint waveInPrepareHeader(IntPtr h, IntPtr header, int size);
    [DllImport("winmm")] public static extern uint waveInUnprepareHeader(IntPtr h, IntPtr header, int size);
    [DllImport("winmm")] public static extern uint waveInAddBuffer(IntPtr h, IntPtr header, int size);
    [DllImport("winmm")] public static extern uint waveInStart(IntPtr h);
    [DllImport("winmm")] public static extern uint waveInReset(IntPtr h);
    [DllImport("winmm")] public static extern uint waveInClose(IntPtr h);
}
