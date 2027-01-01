using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;
using Microsoft.Win32;

namespace Saylet;

sealed class Snippet { public string Say { get; set; } = ""; public string Write { get; set; } = ""; }

/// What the user chose, in settings.json.
sealed class Settings
{
    public HotKey HotKey { get; set; } = HotKey.CtrlWin;
    public List<string> Languages { get; set; } = new() { "en" };
    /// Those the user added, on or off. Not the same as those whose files are there: languages share files.
    public List<string> Added { get; set; } = new();
    public string Microphone { get; set; } = "";
    public string Dictionary { get; set; } = "";
    public List<Snippet> Snippets { get; set; } = new();
    public bool RemoveFillers { get; set; } = true;
    /// Use the larger model for mixed Hindi and English.
    public bool LargeModel { get; set; }
    /// Write Hindi in its own script rather than in English letters.
    public bool OwnScript { get; set; }
    public bool Sounds { get; set; } = true;
    public bool KeepHistory { get; set; } = true;
    public bool CheckForUpdates { get; set; } = true;
    public bool Opened { get; set; }

    static readonly JavaScriptSerializer json = new() { MaxJsonLength = int.MaxValue };
    static readonly string path = Path.Combine(Paths.Local, "settings.json");

    public static Settings Load()
    {
        Settings s;
        try { s = json.Deserialize<Settings>(File.ReadAllText(path)) ?? new(); }
        catch (Exception e) when (e is IOException or ArgumentException or InvalidOperationException or UnauthorizedAccessException) { s = new(); }
        var known = Core.Languages.Select(l => l.code).ToList();
        s.Languages = (s.Languages ?? new()).Where(known.Contains).Distinct().ToList();
        s.Added = (s.Added ?? new()).Concat(s.Languages).Where(known.Contains).Distinct().ToList();
        if (s.Languages.Count == 0) s.Languages.Add("en");
        s.Snippets ??= new();
        s.Dictionary ??= "";
        s.Microphone ??= "";
        return s;
    }

    public void Save() => Paths.Try(() => Paths.Write(path, json.Serialize(this)));

    /// The dictionary as the core takes it. Snippets are replacements too.
    public string ForCore() => string.Join("\n", Snippets.Select(s => $"{s.Say} => {s.Write.Replace("\r", "").Replace("\n", "\\n")}").Prepend(Dictionary.Replace("\r", "")));

    // Start with Windows. The installer writes the same value.
    const string run = @"Software\Microsoft\Windows\CurrentVersion\Run";
    public static bool StartsWithWindows
    {
        get { using var k = Registry.CurrentUser.OpenSubKey(run); return k?.GetValue("Saylet") != null; }
        set
        {
            using var k = Registry.CurrentUser.CreateSubKey(run);
            if (value) k.SetValue("Saylet", $"\"{typeof(Settings).Assembly.Location}\" --background");
            else k.DeleteValue("Saylet", false);
        }
    }
}
