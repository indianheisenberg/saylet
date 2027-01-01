using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Media;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Threading;

namespace Saylet;

/// Ties the parts together: key, microphone, models, text. Everything here runs on the UI thread.
sealed class Dictation
{
    public enum Models { Loading, Ready, Failed }

    public readonly Settings Settings;
    public readonly Core Core = new();
    public readonly Core.History History = new();
    public readonly KeyMonitor Keys;
    public readonly Inserter Inserter;
    readonly Overlay overlay;
    readonly Dispatcher ui = Dispatcher.CurrentDispatcher;
    readonly DispatcherTimer begin = new() { Interval = TimeSpan.FromMilliseconds(120) }, limit = new() { Interval = TimeSpan.FromMinutes(10) };
    readonly SoundPlayer startSound = Tone(660, 880), endSound = Tone(880, 660);

    public Models State { get; private set; } = Models.Loading;
    public string Problem { get; private set; } = "";
    /// The optional larger model. Off: it is on this PC, but not used.
    public enum Large { Unavailable, NotAdded, Downloading, Loading, On, Off, Failed }
    public Large LargeState { get; private set; } = Large.Unavailable;
    public string LargeProblem { get; private set; } = "";
    public double LargeDone { get; private set; }
    public long LargeBytes { get; private set; }
    CancellationTokenSource largeWork = new();

    /// The language being added, and how far it is.
    public (string code, double done)? Adding { get; private set; }
    public bool IsRecording => now != null;
    Take? now;
    int loads;

    /// One dictation.
    sealed class Take(Core.Session session)
    {
        public readonly Recorder Recorder = new();
        public readonly Core.Session Session = session;
        public bool MicStarted, Waited, HandsFree, Cancelled;
    }

    /// Something that a window may show has changed.
    public event Action? Changed;
    public event Action? HistoryChanged;

    public Dictation(Settings settings, Overlay overlay, IntPtr window)
    {
        Settings = settings;
        this.overlay = overlay;
        Keys = new KeyMonitor(settings.HotKey, a => ui.BeginInvoke(DispatcherPriority.Send, () => Act(a)));
        Inserter = new Inserter(window, Keys, () => IsRecording);
        begin.Tick += (_, _) => { begin.Stop(); if (now != null) now.Waited = true; ShowListening(); };
        limit.Tick += (_, _) => { Keys.Reset(); Finish(); };
        Inserter.LookAhead(); // the first time is slow
        Load();
        SetLarge(settings.LargeModel);
    }

    // MARK: Models

    static readonly string bundled = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "models");

    /// Whether `code` can be used without a download.
    public bool Has(string code) => Core.Missing(new[] { code }).All(f => File.Exists(Path.Combine(bundled, f.name)));
    public long DownloadSize(string code) => Core.Missing(new[] { code }).Where(f => !File.Exists(Path.Combine(bundled, f.name))).Sum(f => f.bytes);

    /// Gets the chosen languages ready.
    public async void Load()
    {
        var mine = ++loads;
        (State, Problem) = (Models.Loading, "");
        Changed?.Invoke();
        try
        {
            var langs = Usable();
            await InstallBundled(langs);
            if (mine != loads) return;
            await Core.Prepare(langs);
            if (mine == loads) State = Models.Ready;
        }
        catch (Exception e) when (e is CoreException or IOException)
        {
            if (mine == loads) (State, Problem) = (Models.Failed, e.Message);
        }
        if (mine == loads) Changed?.Invoke();
    }

    async Task InstallBundled(List<string> langs)
    {
        foreach (var f in Core.Missing(langs).Where(f => File.Exists(Path.Combine(bundled, f.name)))) await Core.Install(f.name, Path.Combine(bundled, f.name));
    }

    /// Downloads a language because the user asked for it, and turns it on. Returns what went wrong, if anything.
    public async Task<string?> Add(string code)
    {
        if (Adding != null) return null;
        Adding = (code, 0);
        Changed?.Invoke();
        try
        {
            await InstallBundled(new() { code });
            foreach (var f in Core.Missing(new[] { code }))
            {
                var path = Path.GetTempFileName();
                try
                {
                    await Web.Download(f.url, path, f.bytes, p => { Adding = (code, p); Changed?.Invoke(); });
                    await Core.Install(f.name, path);
                }
                finally { Paths.Try(() => File.Delete(path)); }
            }
        }
        catch (Exception e) when (e is CoreException or IOException or HttpRequestException or TaskCanceledException)
        {
            Adding = null;
            Changed?.Invoke();
            return e is CoreException ? e.Message : $"{Core.NameOf(code)} couldn't be downloaded. Check the internet connection and try again.";
        }
        Adding = null;
        Speak(code, true);
        return null;
    }

    public void Speak(string code, bool on)
    {
        var now = Settings.Languages.Where(l => l != code).ToList();
        if (on) now.Add(code);
        if (on && !Settings.Added.Contains(code)) Settings.Added.Add(code);
        if (now.Count > 0) Settings.Languages = now; // at least one stays on
        Settings.Save();
        Load();
    }

    /// Turns the larger model on, downloading it first if it isn't here, or off.
    public async void SetLarge(bool on)
    {
        largeWork.Cancel();
        var cancel = (largeWork = new()).Token;
        void Now(Large state, string problem = "")
        {
            if (cancel.IsCancellationRequested) return;
            (LargeState, LargeProblem) = (state, problem);
            Changed?.Invoke();
        }
        if (Settings.LargeModel != on)
        {
            Settings.LargeModel = on;
            Settings.Save();
        }
        try
        {
            var large = Core.Large();
            LargeBytes = large.file.bytes;
            // its engine is built for processors with AVX2 (since about 2013)
            if (!large.available || LargeBytes == 0 || !Native.HasAvx2) return;
            if (!on)
            {
                Now(large.installed ? Large.Off : Large.NotAdded);
                await Core.UseLarge(false);
                return;
            }
            if (!large.installed)
            {
                LargeDone = 0;
                Now(Large.Downloading);
                var path = Path.Combine(Paths.Local, "large.download"); // not in the temporary folder: it is big
                try
                {
                    await Web.Download(large.file.url, path, LargeBytes, p =>
                    {
                        if ((int)(p * 100) == (int)(LargeDone * 100)) return;
                        LargeDone = p;
                        Now(Large.Downloading);
                    }, cancel);
                    Now(Large.Loading);
                    await Core.Install(large.file.name, path);
                }
                finally { Paths.Try(() => File.Delete(path)); }
            }
            cancel.ThrowIfCancellationRequested();
            Now(Large.Loading);
            await Core.UseLarge(true);
            Now(Large.On);
        }
        catch (Exception e) when (e is CoreException or IOException or UnauthorizedAccessException or HttpRequestException or OperationCanceledException)
        {
            Now(Large.Failed, e is CoreException ? e.Message : "The larger model couldn't be downloaded. Check the internet connection and the free disk space, and try again.");
        }
    }

    public async void RemoveLarge()
    {
        SetLarge(false);
        try { await Core.RemoveLarge(); LargeState = Large.NotAdded; }
        catch (CoreException e) { (LargeState, LargeProblem) = (Large.Failed, e.Message); }
        Changed?.Invoke();
    }

    // MARK: Dictating

    void Act(KeyMonitor.Action a)
    {
        switch (a)
        {
            case KeyMonitor.Action.Start: Start(); break;
            case KeyMonitor.Action.HandsFree when now != null: now.HandsFree = true; ShowListening(); break;
            case KeyMonitor.Action.Finish: Finish(); break;
            case KeyMonitor.Action.Cancel: Cancel(); break;
        }
    }

    void Start()
    {
        if (IsRecording) return;
        if (State != Models.Ready)
        {
            Keys.Reset();
            overlay.Show(Overlay.Phase.Message, State == Models.Failed ? Problem : "Still getting the language ready, one moment");
            return;
        }
        var take = now = new Take(new Core.Session(Core, Usable(), Settings.ForCore(), Settings.RemoveFillers, !Settings.OwnScript));
        take.Recorder.OnAudio = (pcm, level) =>
        {
            take.Session.Push(pcm);
            ui.BeginInvoke(() => { if (now == take) overlay.Push(level); });
        };
        take.Recorder.Start(Settings.Microphone, () => ui.BeginInvoke(() => { take.MicStarted = true; ShowListening(); }), wrong => ui.BeginInvoke(() => Recorded(take, wrong)));
        begin.Start();
        limit.Start();
        Changed?.Invoke();
    }

    List<string> Usable() => Settings.Languages.Where(Has).DefaultIfEmpty("en").ToList();

    /// Only once the microphone listens, and not for a key that was only tapped or used in a shortcut.
    void ShowListening()
    {
        if (now is not { MicStarted: true, Waited: true }) return;
        if (overlay.Now is not (Overlay.Phase.Listening or Overlay.Phase.HandsFree)) Play(startSound);
        overlay.Show(now.HandsFree ? Overlay.Phase.HandsFree : Overlay.Phase.Listening);
    }

    Take Ended()
    {
        var take = now!;
        now = null;
        begin.Stop();
        limit.Stop();
        Changed?.Invoke();
        return take;
    }

    /// For a cause outside the app too: the PC is locked or goes to sleep.
    public void Cancel()
    {
        if (!IsRecording) return;
        Keys.Reset();
        var take = Ended();
        take.Cancelled = true;
        take.Recorder.Stop(0);
        overlay.Show(Overlay.Phase.Hidden);
    }

    void Finish()
    {
        if (!IsRecording) return;
        Inserter.LookAhead();
        overlay.Show(Overlay.Phase.Working);
        Ended().Recorder.Stop(120);
    }

    /// The next dictation may have begun already: then its pill stays.
    void Say(string? message)
    {
        if (IsRecording) return;
        if (message == null) overlay.Show(Overlay.Phase.Hidden); else overlay.Show(Overlay.Phase.Message, message);
    }

    async void Recorded(Take take, string? wrong)
    {
        if (now == take) { Keys.Reset(); Ended(); }
        if (take.Cancelled || wrong != null || take.Recorder.Silent)
        {
            take.Session.Free();
            if (!take.Cancelled) Say(wrong ?? "The microphone is silent. Check that it isn't muted.");
            return;
        }
        try
        {
            var heard = await take.Session.Finish();
            if (heard.undo) { Say(null); await Inserter.Undo(); return; }
            if (heard.text == "") { Say("Didn't catch that"); return; }
            Say(null);
            var (result, app) = await Inserter.Insert(heard.text);
            if (result == Inserter.Result.Password) { Say("Saylet doesn't type into password fields"); return; }
            if (Settings.KeepHistory) History.Add(heard.text, heard.lang, app, (long)take.Recorder.Length.TotalMilliseconds);
            HistoryChanged?.Invoke();
            if (result == Inserter.Result.OutOfReach) Say("That app runs as administrator, so Saylet can't type into it. Your text is copied: press Ctrl + V.");
            else if (result == Inserter.Result.Failed) Say(Settings.KeepHistory ? "The text couldn't be typed here. You can copy it from Saylet's history." : "The text couldn't be typed here");
            else Play(endSound);
        }
        catch (CoreException e) { Say(e.Message); }
    }

    void Play(SoundPlayer sound) { if (Settings.Sounds) sound.Play(); }

    /// Two soft notes.
    static SoundPlayer Tone(params double[] notes)
    {
        const int rate = 44100, each = rate * 55 / 1000;
        var wav = new MemoryStream();
        var w = new BinaryWriter(wav);
        var bytes = each * notes.Length * 2;
        w.Write("RIFF".ToCharArray()); w.Write(36 + bytes); w.Write("WAVEfmt ".ToCharArray()); w.Write(16);
        w.Write((short)1); w.Write((short)1); w.Write(rate); w.Write(rate * 2); w.Write((short)2); w.Write((short)16);
        w.Write("data".ToCharArray()); w.Write(bytes);
        foreach (var hz in notes)
            for (var i = 0; i < each; i++) w.Write((short)(2600 * Math.Sin(Math.PI * i / each) * Math.Sin(2 * Math.PI * hz * i / rate)));
        wav.Position = 0;
        var p = new SoundPlayer(wav);
        p.Load();
        return p;
    }
}
