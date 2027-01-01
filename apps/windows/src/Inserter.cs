using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Automation;
using System.Windows.Automation.Text;

namespace Saylet;

/// Types text into whatever app is in front, by pasting it and then putting the clipboard back. Used on the UI thread.
sealed class Inserter(IntPtr owner, KeyMonitor keys, Func<bool> isRecording)
{
    public enum Result { Typed, OutOfReach, Password, Failed }

    readonly SemaphoreSlim turn = new(1);
    IntPtr lastWindow;
    string lastText = "";
    (IntPtr window, Task<(string? before, bool password)> found) look = (IntPtr.Zero, Task.FromResult<(string?, bool)>((null, false)));

    /// Asks the app in front about its cursor. That takes a moment, so it is done while the speech is still being
    /// recognized.
    public void LookAhead() => look = (Native.GetForegroundWindow(), Task.Run(LookAround));

    /// `app`: the name of the app it was meant for.
    public async Task<(Result result, string app)> Insert(string text)
    {
        await turn.WaitAsync();
        try
        {
            await KeysUp();
            var window = Native.GetForegroundWindow();
            var app = Native.AppName(window);
            if (Native.IsOutOfReach(window)) { Copy(text); return (Result.OutOfReach, app); }
            if (look.window != window) LookAhead();
            var (before, password) = await Task.WhenAny(look.found, Task.Delay(400)) == look.found ? look.found.Result : (null, false);
            look.window = IntPtr.Zero;
            if (password || Native.IsPasswordBox(window)) return (Result.Password, app);
            if (Untouched(window)) before = lastText.Substring(lastText.Length - 1);
            if (NeedsSpace(before, text)) text = " " + text;
            lastWindow = window;
            lastText = text;
            keys.UserActed = false;

            if (!Open()) return (Result.Failed, app);
            var saved = Save();
            var wrote = Write(new() { [13] = Encoding.Unicode.GetBytes(text.Replace("\n", "\r\n") + "\0") });
            Native.CloseClipboard();
            if (!wrote) return (Result.Failed, app);
            var mine = Native.GetClipboardSequenceNumber();

            var (modifier, key) = Native.ClassName(window) is "mintty" or "PuTTY" /* there, Ctrl+V means something else */ ? (Native.VK_LSHIFT, Native.VK_INSERT) : (Native.VK_LCONTROL, Native.VK_V);
            var sent = Native.Send((modifier, true), (key, true), (key, false), (modifier, false));
            await Task.Delay(600); // the app reads the clipboard when it gets to it
            if (Native.GetClipboardSequenceNumber() == mine && Open()) // else the user copied something meanwhile
            {
                Write(saved);
                Native.CloseClipboard();
            }
            return (sent ? Result.Typed : Result.Failed, app);
        }
        finally { turn.Release(); }
    }

    /// Takes the last insertion back, if the user did nothing since.
    public async Task Undo()
    {
        await turn.WaitAsync();
        try
        {
            await KeysUp();
            var window = Native.GetForegroundWindow();
            if (!Untouched(window)) return;
            lastWindow = IntPtr.Zero;
            // not Ctrl+Z: some apps take back more with it than the last insertion
            var characters = lastText.Count(c => !char.IsLowSurrogate(c));
            Native.Send(Enumerable.Repeat(new[] { (Native.VK_BACK, true), (Native.VK_BACK, false) }, characters).SelectMany(k => k).ToArray());
        }
        finally { turn.Release(); }
    }

    /// Whether the user neither typed nor clicked since the last insertion, and is still in that window.
    bool Untouched(IntPtr window)
    {
        var clicked = Native.WasPressed(Native.VK_LBUTTON); // since we last asked
        return !keys.UserActed && !clicked && window == lastWindow;
    }

    /// Waits until the shortcut is let go: its keys would turn our Ctrl+V into something else.
    async Task KeysUp()
    {
        for (var waited = 0; AnyModifier(); waited += 15)
        {
            if (waited > 2000 && !isRecording()) { ReleaseModifiers(); return; }
            await Task.Delay(15);
        }
    }

    public void Copy(string text)
    {
        if (!Open()) return;
        Write(new() { [13] = Encoding.Unicode.GetBytes(text.Replace("\n", "\r\n") + "\0") });
        Native.CloseClipboard();
    }

    static readonly int[] modifiers = { Native.VK_LSHIFT, Native.VK_RSHIFT, Native.VK_LCONTROL, Native.VK_RCONTROL, Native.VK_LMENU, Native.VK_RMENU, Native.VK_LWIN, Native.VK_RWIN };
    static bool AnyModifier() => modifiers.Any(Native.IsDown);
    static void ReleaseModifiers() => Native.Send(modifiers.Where(Native.IsDown).Select(k => (k, false)).ToArray());

    // MARK: Clipboard

    bool Open()
    {
        for (var i = 0; i < 20; i++) // another app may have it open for a moment
        {
            if (Native.OpenClipboard(owner)) return true;
            Thread.Sleep(10);
        }
        return false;
    }

    /// Everything on the clipboard that is plain memory. The rest are pictures as handles, which Windows also offers
    /// as memory (CF_DIB).
    static Dictionary<uint, byte[]> Save()
    {
        var all = new Dictionary<uint, byte[]>();
        for (var f = Native.EnumClipboardFormats(0); f != 0; f = Native.EnumClipboardFormats(f))
        {
            if (f is 2 or 3 or 9 or 14 or (>= 0x80 and <= 0x8E) or (>= 0x300 and <= 0x3FF)) continue;
            var h = Native.GetClipboardData(f);
            var size = h == IntPtr.Zero ? 0 : (long)Native.GlobalSize(h);
            var p = size is > 0 and < 200_000_000 ? Native.GlobalLock(h) : IntPtr.Zero;
            if (p == IntPtr.Zero) continue;
            var data = new byte[size];
            Marshal.Copy(p, data, 0, data.Length);
            Native.GlobalUnlock(h);
            all[f] = data;
        }
        return all;
    }

    static readonly uint[] keepOut = { Native.RegisterClipboardFormatW("ExcludeClipboardContentFromMonitorProcessing"), Native.RegisterClipboardFormatW("CanIncludeInClipboardHistory"), Native.RegisterClipboardFormatW("CanUploadToCloudClipboard") };

    /// Replaces the clipboard, and keeps the change out of Windows' clipboard history and cloud clipboard.
    static bool Write(Dictionary<uint, byte[]> formats)
    {
        Native.EmptyClipboard();
        if (formats.Count == 0) return true;
        var ok = true;
        foreach (var f in formats.Where(f => !keepOut.Contains(f.Key)).Concat(keepOut.Select(f => new KeyValuePair<uint, byte[]>(f, new byte[4]))))
        {
            var h = Native.GlobalAlloc(2, (UIntPtr)f.Value.Length);
            var p = h == IntPtr.Zero ? IntPtr.Zero : Native.GlobalLock(h);
            if (p == IntPtr.Zero) { ok = false; continue; }
            Marshal.Copy(f.Value, 0, p, f.Value.Length);
            Native.GlobalUnlock(h);
            if (Native.SetClipboardData(f.Key, h) == IntPtr.Zero) { Native.GlobalFree(h); ok = false; }
        }
        return ok;
    }

    // MARK: Where the cursor is

    /// The character before the cursor ("" at the start, null when the app doesn't say), and whether it is in a
    /// password field.
    static (string? before, bool password) LookAround()
    {
        string? before = null;
        var password = false;
        try
        {
            var e = AutomationElement.FocusedElement;
            password = e.Current.IsPassword;
            if (!password && e.TryGetCurrentPattern(TextPattern.Pattern, out var p) && ((TextPattern)p).GetSelection() is { Length: > 0 } selection)
            {
                var r = selection[0].Clone();
                r.MoveEndpointByRange(TextPatternRangeEndpoint.End, r, TextPatternRangeEndpoint.Start);
                r.MoveEndpointByUnit(TextPatternRangeEndpoint.Start, TextUnit.Character, -1);
                before = r.GetText(2);
            }
        }
        catch (Exception) { } // apps answer with all kinds of errors, and none matters here
        return (before, password);
    }

    static bool NeedsSpace(string? before, string text)
    {
        var first = text[0];
        if (!char.IsLetterOrDigit(first) && "\"'(“‘".IndexOf(first) < 0) return false;
        // scripts written without spaces: Thai, Lao, Burmese, Khmer, Chinese and Japanese
        if (first is (>= '\u0E00' and <= '\u0EFF') or (>= '\u1000' and <= '\u109F') or (>= '\u1780' and <= '\u17FF') or (>= '\u3040' and <= '\u9FFF')) return false;
        if (string.IsNullOrEmpty(before)) return false;
        var c = before![before.Length - 1];
        return char.IsLetterOrDigit(c) || char.GetUnicodeCategory(c) is UnicodeCategory.NonSpacingMark or UnicodeCategory.SpacingCombiningMark
            || ".,!?;:)\"'”’…%।".IndexOf(c) >= 0;
    }
}
