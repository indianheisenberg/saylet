using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

namespace Saylet;

sealed class Language { public string code { get; set; } = ""; public string name { get; set; } = ""; public string file { get; set; } = ""; }
sealed class ModelFile { public string name { get; set; } = ""; public long bytes { get; set; } public string url { get; set; } = ""; }
/// The optional larger model.
sealed class LargeModel { public bool available { get; set; } public bool installed { get; set; } public ModelFile file { get; set; } = new(); }
sealed class CoreException(string message) : Exception(message);

sealed class Heard { public string text { get; set; } = ""; public string lang { get; set; } = ""; public bool undo { get; set; } }
sealed class Dictated { public ulong id { get; set; } public long time { get; set; } public string text { get; set; } = ""; public string app { get; set; } = ""; }
sealed class Stats { public long words { get; set; } public long wpm { get; set; } public long streak { get; set; } }
sealed class NewVersion { public string? version { get; set; } public string url { get; set; } = ""; public string signature_url { get; set; } = ""; public long bytes { get; set; } }

/// The shared Rust core (core/include/saylet_core.h). Its calls take a while, so they run one by one on a thread of
/// their own.
sealed class Core
{
    const string Dll = "saylet_core";
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_engine_new([MarshalAs(UnmanagedType.LPUTF8Str)] string dir, uint threads);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern void saylet_string_free(IntPtr s);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_languages();
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_missing(IntPtr e, [MarshalAs(UnmanagedType.LPUTF8Str)] string langs);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_install(IntPtr e, [MarshalAs(UnmanagedType.LPUTF8Str)] string name, [MarshalAs(UnmanagedType.LPUTF8Str)] string path);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_prepare(IntPtr e, [MarshalAs(UnmanagedType.LPUTF8Str)] string langs);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_large_status(IntPtr e);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_large_use(IntPtr e, uint on);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_large_remove(IntPtr e);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_session_begin(IntPtr e, [MarshalAs(UnmanagedType.LPUTF8Str)] string langs, [MarshalAs(UnmanagedType.LPUTF8Str)] string dictionary, uint flags);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern void saylet_session_push(IntPtr s, float[] pcm, UIntPtr n);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_session_finish(IntPtr s);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern void saylet_session_free(IntPtr s);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_history_open([MarshalAs(UnmanagedType.LPUTF8Str)] string path);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_history_add(IntPtr h, [MarshalAs(UnmanagedType.LPUTF8Str)] string text, [MarshalAs(UnmanagedType.LPUTF8Str)] string lang, [MarshalAs(UnmanagedType.LPUTF8Str)] string app, ulong ms);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_history_list(IntPtr h, [MarshalAs(UnmanagedType.LPUTF8Str)] string query, UIntPtr skip, UIntPtr limit);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_history_delete(IntPtr h, ulong id);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_history_prune(IntPtr h, uint days);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_history_stats(IntPtr h, int offset);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_update_find([MarshalAs(UnmanagedType.LPUTF8Str)] string release, [MarshalAs(UnmanagedType.LPUTF8Str)] string asset, [MarshalAs(UnmanagedType.LPUTF8Str)] string current);
    [DllImport(Dll, CallingConvention = CallingConvention.Cdecl)] static extern IntPtr saylet_update_verify([MarshalAs(UnmanagedType.LPUTF8Str)] string path, [MarshalAs(UnmanagedType.LPUTF8Str)] string signature);

    sealed class Failure { public string? error { get; set; } }
    sealed class Lists
    {
        public List<Language>? languages { get; set; }
        public List<ModelFile>? files { get; set; }
        public List<Dictated>? entries { get; set; }
    }

    static readonly JavaScriptSerializer json = new() { MaxJsonLength = int.MaxValue };

    static T Read<T>(IntPtr p)
    {
        if (p == IntPtr.Zero) throw new CoreException("No answer from the speech engine");
        var n = 0;
        while (Marshal.ReadByte(p, n) != 0) n++;
        var bytes = new byte[n];
        Marshal.Copy(p, bytes, 0, n);
        saylet_string_free(p);
        var text = Encoding.UTF8.GetString(bytes);
        return json.Deserialize<Failure>(text).error is { } wrong ? throw new CoreException(wrong) : json.Deserialize<T>(text);
    }

    public static readonly List<Language> Languages = Read<Lists>(saylet_languages()).languages!;
    public static string NameOf(string code) => Languages.FirstOrDefault(l => l.code == code)?.name ?? code;

    readonly IntPtr engine;
    readonly BlockingCollection<Action> work = new();

    public Core()
    {
        engine = saylet_engine_new(Path.Combine(Paths.Local, "models"), (uint)Native.PerformanceCores());
        new Thread(() => { foreach (var job in work.GetConsumingEnumerable()) job(); }) { IsBackground = true, Name = "engine", Priority = ThreadPriority.AboveNormal }.Start();
    }

    Task<T> Run<T>(Func<T> body)
    {
        var done = new TaskCompletionSource<T>(TaskCreationOptions.RunContinuationsAsynchronously);
        work.Add(() => { try { done.SetResult(body()); } catch (Exception e) { done.SetException(e); } });
        return done.Task;
    }

    static string Join(IEnumerable<string> langs) => string.Join(",", langs);

    /// The files that `langs` need and that aren't installed. Quick, so it may be called from anywhere.
    public List<ModelFile> Missing(IEnumerable<string> langs) => Read<Lists>(saylet_missing(engine, Join(langs))).files!;
    public Task Install(string name, string path) => Run(() => Read<Failure>(saylet_install(engine, name, path)));
    public Task Prepare(IEnumerable<string> langs) => Run(() => Read<Failure>(saylet_prepare(engine, Join(langs))));

    public LargeModel Large() => Read<LargeModel>(saylet_large_status(engine));
    public Task UseLarge(bool on) => Run(() => Read<Failure>(saylet_large_use(engine, on ? 1u : 0)));
    public Task RemoveLarge() => Run(() => Read<Failure>(saylet_large_remove(engine)));

    /// A dictation while it is spoken. Push from the microphone's thread; Finish or Free once, after the last Push.
    public sealed class Session(Core core, IEnumerable<string> langs, string dictionary, bool removeFillers, bool latin)
    {
        readonly IntPtr s = saylet_session_begin(core.engine, Join(langs), dictionary, 2u | (removeFillers ? 1u : 0) | (latin ? 4u : 0));
        public void Push(float[] pcm) => saylet_session_push(s, pcm, (UIntPtr)pcm.Length);
        public Task<Heard> Finish() => core.Run(() => { try { return Read<Heard>(saylet_session_finish(s)); } finally { saylet_session_free(s); } });
        public void Free() => core.work.Add(() => saylet_session_free(s));
    }

    /// The past dictations, in a file on this PC.
    public sealed class History
    {
        readonly IntPtr h = saylet_history_open(Path.Combine(Paths.Local, "history"));
        public void Add(string text, string lang, string app, long ms) => Read<Failure>(saylet_history_add(h, text, lang, app, (ulong)ms));
        /// Newest first.
        public List<Dictated> List(string query, int limit) => Read<Lists>(saylet_history_list(h, query, UIntPtr.Zero, (UIntPtr)limit)).entries!;
        public void Delete(ulong id) => Read<Failure>(saylet_history_delete(h, id));
        public void DeleteAll() => Read<Failure>(saylet_history_prune(h, 0));
        public Stats Stats() => Read<Stats>(saylet_history_stats(h, (int)TimeZoneInfo.Local.GetUtcOffset(DateTime.Now).TotalMinutes));
    }

    public static NewVersion? FindUpdate(string release, string asset, string current) => Read<NewVersion>(saylet_update_find(release, asset, current)) is { version: not null } v ? v : null;
    /// Throws unless the file was signed with the project's key.
    public static Task VerifyUpdate(string path, string signature) => Task.Run(() => Read<Failure>(saylet_update_verify(path, signature)));
}

static class Paths
{
    static string Folder(Environment.SpecialFolder root)
    {
        var p = Path.Combine(Environment.GetFolderPath(root), "Saylet");
        Directory.CreateDirectory(p);
        return p;
    }

    /// Everything Saylet keeps is in here, on this PC. It isn't part of a roaming profile.
    public static readonly string Local = Folder(Environment.SpecialFolder.LocalApplicationData);

    /// A full disk or a locked file must not stop dictation.
    public static void Try(Action a)
    {
        try { a(); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }

    /// A half-written file must never replace a good one.
    public static void Write(string path, string text)
    {
        File.WriteAllText(path + ".new", text, new UTF8Encoding(false));
        if (File.Exists(path)) File.Replace(path + ".new", path, null);
        else File.Move(path + ".new", path);
    }
}
