using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;

namespace Saylet;

enum HotKey { CtrlWin, RightCtrl, RightAlt }

/// Watches the keyboard in every app.
/// Hold the hotkey: dictate until it is let go. Double-tap it, or press Space while holding: hands-free, until the
/// next press. Esc: cancel. Any other key while holding: it was a shortcut such as Ctrl+Win+Right, so cancel quietly.
/// It has a thread of its own: Windows waits for the answer to every key, and drops watchers that are slow.
sealed class KeyMonitor
{
    public enum Action { Start, HandsFree, Finish, Cancel }

    public static string Label(HotKey k) => k switch { HotKey.CtrlWin => "Ctrl + Win", HotKey.RightCtrl => "Right Ctrl", _ => "Right Alt" };

    readonly System.Action<Action> onAction;
    readonly Native.HookProc proc; // kept, or it would be collected while Windows still calls it
    readonly object gate = new();
    readonly Stopwatch clock = Stopwatch.StartNew();
    readonly HashSet<uint> swallowed = new();
    IntPtr hook;
    HotKey hotKey;

    enum State { Idle, Holding, HandsFree }
    State state;
    bool isDown, mask;
    int misses;
    long since, lastTap = -10000;
    UIntPtr timer;
    volatile bool userActed = true;

    /// The user typed since this was last set to false.
    public bool UserActed { get => userActed; set => userActed = value; }
    public HotKey HotKey { set { lock (gate) { hotKey = value; state = State.Idle; isDown = false; } } }

    /// `onAction` is called on the monitor's thread and must return at once.
    public KeyMonitor(HotKey hotKey, System.Action<Action> onAction)
    {
        this.hotKey = hotKey;
        this.onAction = onAction;
        proc = Hook;
        new Thread(Loop) { IsBackground = true, Name = "keys", Priority = ThreadPriority.Highest }.Start();
    }

    /// The dictation ended for another reason (an error, the time limit).
    public void Reset() { lock (gate) state = State.Idle; }

    void Loop()
    {
        hook = Native.SetWindowsHookExW(13, proc, Native.GetModuleHandleW(null), 0);
        while (Native.GetMessageW(out var m, IntPtr.Zero, 0, 0) > 0)
        {
            if (m.message == 0x113) lock (gate) CheckStillDown();
            else Native.DispatchMessageW(ref m);
        }
    }

    IntPtr Hook(int code, IntPtr wParam, IntPtr lParam)
    {
        if (code == 0)
        {
            var e = Marshal.PtrToStructure<Native.KeyboardHook>(lParam);
            if (e.extra != Native.OwnEvent)
                lock (gate)
                    if (Handle(e.vk, (e.flags & 0x80) == 0)) return (IntPtr)1;
        }
        return Native.CallNextHookEx(hook, code, wParam, lParam);
    }

    static bool IsWin(uint vk) => vk is Native.VK_LWIN or Native.VK_RWIN;
    static bool IsCtrl(uint vk) => vk is Native.VK_LCONTROL or Native.VK_RCONTROL;
    static bool IsModifier(uint vk) => IsWin(vk) || vk is >= Native.VK_LSHIFT and <= Native.VK_RMENU or >= Native.VK_SHIFT and <= Native.VK_MENU;

    bool IsPart(uint vk) => hotKey switch
    {
        HotKey.CtrlWin => IsWin(vk) || IsCtrl(vk),
        HotKey.RightCtrl => vk == Native.VK_RCONTROL,
        _ => vk == Native.VK_RMENU,
    };

    /// Whether the hotkey is down, given an event that Windows hasn't counted yet (vk 0: none). Asking Windows about
    /// the other keys, rather than remembering them, recovers from events we weren't shown (lock screen, admin apps).
    bool AllDown(uint vk, bool down)
    {
        bool Down(int k) => k == vk ? down : Native.IsDown(k);
        return hotKey switch
        {
            HotKey.CtrlWin => (Down(Native.VK_LWIN) || Down(Native.VK_RWIN)) && (Down(Native.VK_LCONTROL) || Down(Native.VK_RCONTROL)),
            HotKey.RightCtrl => Down(Native.VK_RCONTROL),
            _ => Down(Native.VK_RMENU),
        };
    }

    /// Returns whether the event is ours alone, and must not reach the app in front.
    bool Handle(uint vk, bool down)
    {
        if (IsPart(vk))
        {
            var now = AllDown(vk, down);
            if (now != isDown)
            {
                if (now) Pressed(); else Released();
            }
            // Win or Alt that goes down and up alone opens the Start menu or the app's menu: another key in between
            // keeps them shut
            if (!down && mask && !IsCtrl(vk))
            {
                mask = false;
                Native.Send((Native.VK_NOTHING, true), (Native.VK_NOTHING, false));
            }
            return false;
        }
        if (!down) return swallowed.Remove(vk);
        if (swallowed.Contains(vk)) return true; // repeats
        if (IsModifier(vk)) return false;
        if (state == State.Holding && vk == Native.VK_SPACE)
        {
            state = State.HandsFree;
            onAction(Action.HandsFree);
            swallowed.Add(vk);
            return true;
        }
        if (state != State.Idle && vk == Native.VK_ESCAPE)
        {
            state = State.Idle;
            onAction(Action.Cancel);
            swallowed.Add(vk);
            return true;
        }
        if (state == State.Holding)
        {
            state = State.Idle;
            onAction(Action.Cancel);
        }
        userActed = true;
        return false;
    }

    void Pressed()
    {
        isDown = mask = true;
        misses = 0;
        if (timer == UIntPtr.Zero) timer = Native.SetTimer(IntPtr.Zero, UIntPtr.Zero, 100, IntPtr.Zero);
        if (state == State.HandsFree)
        {
            state = State.Idle;
            onAction(Action.Finish);
        }
        else if (clock.ElapsedMilliseconds - lastTap < 400)
        {
            lastTap = -10000;
            state = State.HandsFree;
            onAction(Action.Start);
            onAction(Action.HandsFree);
        }
        else
        {
            state = State.Holding;
            since = clock.ElapsedMilliseconds;
            onAction(Action.Start);
        }
    }

    void Released()
    {
        isDown = false;
        if (state != State.Holding) return;
        state = State.Idle;
        var now = clock.ElapsedMilliseconds;
        if (now - since < 250)
        {
            lastTap = now;
            onAction(Action.Cancel);
        }
        else onAction(Action.Finish);
    }

    void CheckStillDown()
    {
        if (isDown && !AllDown(0, false) && ++misses >= 3) Released();
        if (isDown) return;
        Native.KillTimer(IntPtr.Zero, timer);
        timer = UIntPtr.Zero;
    }
}
