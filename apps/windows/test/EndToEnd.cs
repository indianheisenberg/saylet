// Uses the installed app the way a person does: presses the shortcut, speaks into the microphone (a virtual cable that
// plays recorded and synthesized speech), and reads what arrives in other apps.
// EndToEnd.exe <Saylet.exe> <jfk.wav> <folder for screenshots>
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Linq;
using System.Media;
using System.Runtime.InteropServices;
using System.Speech.Synthesis;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Forms;
using Saylet;

static class EndToEnd
{
    [DllImport("user32")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32")] static extern bool SetProcessDPIAware();

    static string shots = "";
    static int failures;
    const bool Peek = true;

    static void Check(string what, bool ok, string detail = "")
    {
        Console.WriteLine($"{(ok ? "ok  " : "FAIL")} {what}{(detail == "" ? "" : $": {detail.Replace("\r", "").Replace("\n", "\\n")}")}");
        if (!ok) failures++;
    }

    static void Shot(string name)
    {
        var b = Screen.PrimaryScreen.Bounds;
        using var image = new Bitmap(b.Width, b.Height);
        using (var g = Graphics.FromImage(image)) g.CopyFromScreen(b.Location, Point.Empty, b.Size);
        image.Save(Path.Combine(shots, name + ".png"), ImageFormat.Png);
        if (!Peek || name is not ("dark" or "languages")) return;
        using var s = new MemoryStream();
        image.Save(s, ImageFormat.Jpeg);
        Console.WriteLine($"JPEG {name} {Convert.ToBase64String(s.ToArray())}");
    }

    static bool Wait(Func<bool> done, int ms)
    {
        for (var t = Stopwatch.StartNew(); t.ElapsedMilliseconds < ms; Thread.Sleep(1))
        {
            Application.DoEvents();
            if (done()) return true;
        }
        return done();
    }

    static void Pause(int ms) => Wait(() => false, ms);

    // Without Saylet's own mark, so that it takes them for the user's.
    [DllImport("user32")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    static void Key(int vk, bool down) => keybd_event((byte)vk, 0, (vk == Native.VK_LWIN ? 1u : 0) | (down ? 0u : 2), UIntPtr.Zero);
    static void Tap(int vk) { Key(vk, true); Pause(30); Key(vk, false); }
    static void Shortcut(bool down)
    {
        if (down) { Key(Native.VK_LCONTROL, true); Pause(20); Key(Native.VK_LWIN, true); }
        else { Key(Native.VK_LWIN, false); Pause(20); Key(Native.VK_LCONTROL, false); }
    }

    static void Play(string wav)
    {
        using var p = new SoundPlayer(wav);
        p.Load();
        var ms = (int)((new FileInfo(wav).Length - 44) * 1000 / BitConverter.ToInt32(File.ReadAllBytes(wav), 28));
        p.Play();
        Pause(ms + 250);
    }

    static string Speak(string text)
    {
        var path = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + ".wav");
        using var s = new SpeechSynthesizer { Rate = -1 };
        s.SetOutputToWaveFile(path);
        s.Speak(text);
        return path;
    }

    static void Dictate(string wav, Action? during = null)
    {
        Shortcut(true);
        Pause(700);
        during?.Invoke();
        Play(wav);
        Shortcut(false);
    }

    [DllImport("user32", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowW(string? type, string title);
    [DllImport("user32")] static extern bool IsWindowVisible(IntPtr h);

    /// How long it takes from letting go of the shortcut: until the speech is recognized (the pill goes), and until
    /// the text is there.
    static string Time(Func<bool> arrived)
    {
        var t = Stopwatch.StartNew();
        var pill = FindWindowW(null, "Saylet dictation");
        long recognized = 0;
        Wait(() => { if (recognized == 0 && !IsWindowVisible(pill)) recognized = t.ElapsedMilliseconds; return arrived(); }, 10000);
        return $"     {recognized} ms until recognized, {t.ElapsedMilliseconds} ms until typed";
    }

    /// What Saylet's pill says, for a failure.
    static string Pill() => Window("Saylet dictation") is { } w ? string.Join(" ", w.FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Text)).Cast<AutomationElement>().Select(e => e.Current.Name)) : "(no pill)";

    static string Letters(string s) => new(s.ToLowerInvariant().Where(c => char.IsLetterOrDigit(c) || c == ' ').ToArray());

    static AutomationElement? Window(string title) => AutomationElement.RootElement.FindFirst(TreeScope.Children, new PropertyCondition(AutomationElement.NameProperty, title));

    [STAThread]
    static int Main(string[] args)
    {
        SetProcessDPIAware();
        shots = args[2];
        Directory.CreateDirectory(shots);
        var jfk = args[1];
        const string said = "ask not what your country can do for you";

        for (var i = 0u; i < Native.waveInGetNumDevs(); i++) if (Native.waveInGetDevCapsW((UIntPtr)i, out var caps, Marshal.SizeOf<Native.WaveInCaps>()) == 0) Console.WriteLine($"     microphone: {caps.name}");
        AutomationElement? window = null;
        if (Process.GetProcessesByName("Saylet").Length == 0) Process.Start(args[0]);
        else Process.Start(args[0])!.WaitForExit(); // shows the window of the one that runs
        Check("the window opens", Wait(() => (window = Window("Saylet")) != null, 20000));
        if (window == null) return 1;
        bool Has(string text) => window.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.NameProperty, text)) != null;
        Check("English is ready without a download", Wait(() => Has("Ready"), 30000));
        Shot("home-empty");

        using var form = new Form { Text = "Test", Width = 700, Height = 300, StartPosition = FormStartPosition.CenterScreen, TopMost = true };
        var box = new TextBox { Multiline = true, Dock = DockStyle.Fill, Font = new Font("Segoe UI", 12) };
        form.Controls.Add(box);
        form.Show();
        void Front() { SetForegroundWindow(form.Handle); box.Focus(); Pause(300); }
        Front();
        Check("the test window is in front", Native.GetForegroundWindow() == form.Handle);

        // hold to talk
        Clipboard.SetText("keep me");
        Dictate(jfk, () => Shot("listening"));
        var time = Time(() => box.Text != "");
        var arrived = box.Text != "";
        if (!arrived) Console.WriteLine($"     Saylet says: {Pill()}");
        Check("held: the text arrives", arrived && Letters(box.Text).Contains(said), box.Text);
        Console.WriteLine(time);
        Pause(1000);
        Check("the clipboard is as it was", Clipboard.GetText() == "keep me", Clipboard.GetText());
        Check("the focus stays (no Start menu)", Native.GetForegroundWindow() == form.Handle, Native.ClassName(Native.GetForegroundWindow()));

        // going on: a space in between, commands, and taking it back
        var first = box.Text;
        Dictate(Speak("Please send the report on Friday."));
        Console.WriteLine(Time(() => box.Text != first));
        Check("a second one is set apart by a space", box.Text.StartsWith(first + " ") && Letters(box.Text).Contains("report on friday"), box.Text.Substring(Math.Min(first.Length, box.Text.Length)));
        Pause(1000);
        Dictate(Speak("Scratch that."));
        Check("\"scratch that\" takes it back", Wait(() => box.Text == first, 10000), box.Text.Substring(Math.Min(first.Length, box.Text.Length)));

        // hands-free: two taps, then one
        box.Clear();
        Pause(500);
        Shortcut(true); Pause(60); Shortcut(false); Pause(100); Shortcut(true); Pause(60); Shortcut(false);
        Pause(700);
        Shot("hands-free");
        Play(Speak("This is a longer dictation without holding the key."));
        Shortcut(true); Pause(60); Shortcut(false);
        Wait(() => box.Text != "", 10000);
        Check("hands-free", Letters(box.Text).Contains("longer dictation"), box.Text);
        Pause(1000);

        // cancelled
        box.Clear();
        Shortcut(true); Pause(500); Tap(Native.VK_ESCAPE); Shortcut(false);
        Shortcut(true); Pause(500); Tap(0x78 /* F9: as in some shortcut */); Shortcut(false);
        Shortcut(true); Pause(60); Shortcut(false);
        Pause(2500);
        Check("Esc, other shortcuts and a tap type nothing", box.Text == "", box.Text);

        // never into a password field
        box.Multiline = false;
        box.UseSystemPasswordChar = true;
        Front();
        Dictate(Speak("This must not be typed."));
        Pause(4000);
        Check("a password field stays empty", box.Text == "", box.Text);
        form.Hide();

        // other apps
        using (var notepad = Process.Start("notepad.exe"))
        {
            notepad!.WaitForInputIdle();
            Wait(() => notepad.MainWindowHandle != IntPtr.Zero, 10000);
            SetForegroundWindow(notepad.MainWindowHandle);
            Pause(800);
            Dictate(jfk);
            string Text()
            {
                var edit = AutomationElement.FromHandle(notepad.MainWindowHandle).FindFirst(TreeScope.Descendants, new OrCondition(new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Document), new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Edit)));
                return edit != null && edit.TryGetCurrentPattern(TextPattern.Pattern, out var p) ? ((TextPattern)p).DocumentRange.GetText(-1) : "";
            }
            Wait(() => Text() != "", 10000);
            Check("Notepad", Letters(Text()).Contains(said), Text());
            Shot("notepad");
            notepad.Kill();
        }

        var page = Path.Combine(Path.GetTempPath(), "saylet-test.html");
        File.WriteAllText(page, "<title>empty</title><textarea autofocus style='width:90%;height:200px;font-size:20px' oninput='document.title=\"got \"+value'></textarea>");
        var edge = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"Microsoft\Edge\Application\msedge.exe");
        Process.Start(edge, $"--no-first-run --user-data-dir=\"{Path.Combine(Path.GetTempPath(), "saylet-edge")}\" --app=\"{new Uri(page)}\"");
        Process? Browser() => Process.GetProcessesByName("msedge").FirstOrDefault(p => p.MainWindowTitle.StartsWith("empty") || p.MainWindowTitle.StartsWith("got "));
        Wait(() => Browser() != null, 30000);
        Pause(3000);
        if (Browser() is { } browser)
        {
            SetForegroundWindow(browser.MainWindowHandle);
            Pause(800);
            Dictate(jfk);
            Wait(() => Browser()?.MainWindowTitle.StartsWith("got ") == true, 10000);
            Check("a text field in Edge", Letters(Browser()?.MainWindowTitle ?? "").Contains(said), Browser()?.MainWindowTitle ?? "");
            Shot("edge");
            foreach (var p in Process.GetProcessesByName("msedge")) try { p.Kill(); } catch (Exception) { }
        }
        else Check("Edge opens", false);

        // the window, with what happened
        Process.Start(args[0])!.WaitForExit();
        Pause(1500);
        Check("the history lists it", window.FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Text)).Cast<AutomationElement>().Any(e => Letters(e.Current.Name).Contains(said)));
        Check("the password dictation isn't in it", !window.FindAll(TreeScope.Descendants, Condition.TrueCondition).Cast<AutomationElement>().Any(e => Letters(e.Current.Name).Contains("must not be typed")));
        Shot("home");
        foreach (var name in new[] { "Dictionary", "Snippets", "Languages", "Settings", "Help" })
        {
            var nav = window.FindFirst(TreeScope.Descendants, new AndCondition(new PropertyCondition(AutomationElement.NameProperty, name), new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.RadioButton)));
            ((SelectionItemPattern)nav.GetCurrentPattern(SelectionItemPattern.Pattern)).Select();
            Pause(500);
            Shot(name.ToLowerInvariant());
        }
        Check("Saylet still runs", Process.GetProcessesByName("Saylet").Length == 1);

        // dark mode, and what was kept is there after a restart
        Microsoft.Win32.Registry.SetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 0);
        foreach (var p in Process.GetProcessesByName("Saylet")) { p.Kill(); p.WaitForExit(); }
        Process.Start(args[0]);
        Check("it starts again with its history", Wait(() => (window = Window("Saylet")) != null, 20000) && Wait(() => window!.FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Text)).Cast<AutomationElement>().Any(e => Letters(e.Current.Name).Contains(said)), 5000));
        Pause(500);
        Shot("dark");
        Console.WriteLine(failures == 0 ? "All passed" : $"{failures} failed");
        return failures == 0 ? 0 : 1;
    }
}
