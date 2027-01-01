using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Documents;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;

namespace Saylet;

sealed class EntryRow { public Dictated Entry { get; set; } = new(); public string Time { get; set; } = ""; public string Text => Entry.text; public string App => Entry.app; public Thickness Border { get; set; } public CornerRadius Corners { get; set; } }
sealed class LanguageRow
{
    public string Code { get; set; } = ""; public string Name { get; set; } = ""; public bool On { get; set; } public string AddLabel { get; set; } = ""; public bool CanAdd { get; set; }
    public Visibility HasVisibility { get; set; } public Visibility AddVisibility { get; set; }
}

/// The app's window (Main.xaml): home with the history, dictionary, snippets, languages, settings, help.
sealed class MainWindow
{
    public static readonly FontFamily Sans = new(new Uri(AppDomain.CurrentDomain.BaseDirectory + "fonts/"), "./#Figtree, Segoe UI, Nirmala UI");
    static readonly FontFamily Serif = new(new Uri(AppDomain.CurrentDomain.BaseDirectory + "fonts/"), "./#EB Garamond, Georgia");
    const string Site = "https://github.com/indianheisenberg/saylet";

    /// Main.xaml's colors, and what they become when Windows is set to dark apps.
    static readonly Dictionary<string, string> dark = new()
    {
        ["#F5F4F1"] = "#1C1B1A", ["#FCFCFB"] = "#242322", ["#FFFFFF"] = "#2C2A28", ["#EEEBE4"] = "#3A3835", ["#F0EDE6"] = "#2C2A28", ["#1A1A1A"] = "#F1EFEA", ["#696966"] = "#ABA79F",
        ["#8A857B"] = "#8F8A80", ["#C9C4B9"] = "#5A5650", ["#F1E2FD"] = "#3D2A52", ["#6A36A0"] = "#C9A2F0", ["#E3DED3"] = "#3A3835", ["#BDB7AB"] = "#5A5650",
    };
    static readonly bool Dark = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) is 0;

    readonly Dictation d;
    readonly Updater updater;
    readonly Action quit;
    readonly Window w;
    readonly Dictionary<RadioButton, FrameworkElement> pages;
    readonly DispatcherTimer watch = new() { Interval = TimeSpan.FromSeconds(1.5) }, save = new() { Interval = TimeSpan.FromMilliseconds(600) };
    int shown = 100;
    bool micAllowed = true, micFound = true;
    string? problem;

    T Get<T>(string name) where T : class => (T)w.FindName(name);
    TextBlock Text(string name) => Get<TextBlock>(name);

    public MainWindow(Dictation d, Updater updater, Action quit)
    {
        (this.d, this.updater, this.quit) = (d, updater, quit);
        using (var s = new StreamReader(typeof(MainWindow).Assembly.GetManifestResourceStream("Main.xaml")))
        {
            var xaml = s.ReadToEnd();
            if (Dark) xaml = Regex.Replace(xaml, "#[0-9A-F]{6}", m => dark.TryGetValue(m.Value, out var c) ? c : m.Value);
            w = (Window)XamlReader.Parse(xaml);
        }
        using (var k = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Accessibility"))
            if (k?.GetValue("TextScaleFactor") is int percent && percent > 100) ((FrameworkElement)w.Content).LayoutTransform = new ScaleTransform(Math.Min(percent, 175) / 100.0, Math.Min(percent, 175) / 100.0);
        using (var s = typeof(MainWindow).Assembly.GetManifestResourceStream("Saylet.ico")) w.Icon = BitmapFrame.Create(s, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
        w.FontFamily = Sans;
        Text("Banner").FontFamily = Serif;
        foreach (var n in new[] { "Words", "Speed", "Streak" }) Get<Run>(n).FontFamily = Serif;
        w.MaxHeight = double.PositiveInfinity;
        w.Height = Math.Min(w.Height, SystemParameters.WorkArea.Height);
        w.Width = Math.Min(w.Width, SystemParameters.WorkArea.Width);
        w.SourceInitialized += (_, _) =>
        {
            var h = new WindowInteropHelper(w).Handle;
            int isDark = Dark ? 1 : 0, color = Dark ? 0x1A1B1C : 0xF1F4F5; // the title bar in the window's own color (Windows 11)
            Native.DwmSetWindowAttribute(h, 20, ref isDark, 4);
            Native.DwmSetWindowAttribute(h, 35, ref color, 4);
        };
        // closing only hides it: Saylet goes on in the tray
        w.Closing += (_, e) => { e.Cancel = true; SaveNow(); w.Hide(); };
        w.IsVisibleChanged += (_, _) => { watch.IsEnabled = w.IsVisible; if (w.IsVisible) Refresh(); };
        watch.Tick += (_, _) => CheckMicrophone();
        save.Tick += (_, _) => SaveNow();

        pages = new()
        {
            [Get<RadioButton>("NavHome")] = Get<FrameworkElement>("PageHome"), [Get<RadioButton>("NavDictionary")] = Get<FrameworkElement>("PageDictionary"),
            [Get<RadioButton>("NavSnippets")] = Get<FrameworkElement>("PageSnippets"), [Get<RadioButton>("NavLanguages")] = Get<FrameworkElement>("PageLanguages"),
            [Get<RadioButton>("NavSettings")] = Get<FrameworkElement>("PageSettings"), [Get<RadioButton>("NavHelp")] = Get<FrameworkElement>("PageHelp"),
        };
        foreach (var nav in pages.Keys) nav.Checked += (_, _) => { foreach (var p in pages) p.Value.Visibility = p.Key == nav ? Visibility.Visible : Visibility.Collapsed; };

        Home();
        Words();
        LanguagesPage();
        SettingsPage();
        HelpPage();
        d.Changed += () => { if (w.IsVisible) { ShowStatus(); ShowLanguages(); } };
        d.HistoryChanged += () => { if (w.IsVisible) ShowHistory(); };
    }

    public void Open()
    {
        w.Show();
        if (w.WindowState == WindowState.Minimized) w.WindowState = WindowState.Normal;
        w.Activate();
    }

    public void Go(string page) => Get<RadioButton>("Nav" + page).IsChecked = true;

    void Refresh()
    {
        CheckMicrophone();
        ShowStatus();
        ShowHistory();
        ShowLanguages();
        ShowUpdate();
    }

    void SaveNow() { save.Stop(); d.Settings.Save(); }
    void SaveSoon() { save.Stop(); save.Start(); }

    /// Buttons inside list rows: their Tag says what they do.
    static void OnRow(string list, Func<string, ItemsControl> get, Action<string, object> act) =>
        get(list).AddHandler(ButtonBase.ClickEvent, new RoutedEventHandler((_, e) =>
        {
            if (e.OriginalSource is FrameworkElement { Tag: string what } b) act(what, b.DataContext);
        }));

    // MARK: Home

    sealed class Rows(Window w) : DataTemplateSelector
    {
        public override DataTemplate SelectTemplate(object item, DependencyObject container) => (DataTemplate)w.FindResource(item switch { string => "DayTitle", LanguageRow => "LanguageRow", _ => "Entry" });
    }

    void Home()
    {
        Get<ItemsControl>("History").ItemTemplateSelector = new Rows(w);
        OnRow("History", Get<ItemsControl>, (what, row) =>
        {
            var entry = ((EntryRow)row).Entry;
            if (what == "copy") { d.Inserter.Copy(entry.text); return; }
            d.History.Delete(entry.id);
            ShowHistory();
        });
        Get<TextBox>("Search").TextChanged += (_, _) => { shown = 100; ShowHistory(); };
        Get<Button>("Older").Click += (_, _) => { shown += 200; ShowHistory(); };
        Get<Button>("Try").Click += (_, _) =>
        {
            Get<TextBox>("Trial").Visibility = Visibility.Visible;
            Get<TextBox>("Trial").Focus();
        };
        Get<Button>("Update").Click += async (_, _) => await InstallUpdate();
        Get<Button>("StatusButton").Click += (_, _) =>
        {
            if (!micAllowed) Launch("ms-settings:privacy-microphone");
            else if (!micFound) Launch("ms-settings:sound");
            else d.Load();
        };
    }

    static DateTime Local(Dictated e) => DateTimeOffset.FromUnixTimeMilliseconds(e.time).LocalDateTime;

    void ShowHistory()
    {
        var s = d.History.Stats();
        Get<Run>("Words").Text = s.words < 1000 ? s.words.ToString() : (s.words / 1000.0).ToString("0.#", CultureInfo.InvariantCulture) + "K";
        Get<Run>("Speed").Text = s.wpm.ToString();
        Get<Run>("Streak").Text = s.streak.ToString();

        var find = Get<TextBox>("Search").Text.Trim();
        var found = d.History.List(find, shown + 1);
        Get<Button>("Older").Visibility = found.Count > shown ? Visibility.Visible : Visibility.Collapsed;
        var rows = new List<object>();
        foreach (var day in found.Take(shown).GroupBy(e => Local(e).Date))
        {
            rows.Add((day.Key == DateTime.Today ? "Today" : day.Key == DateTime.Today.AddDays(-1) ? "Yesterday" : day.Key.ToString("D")).ToUpper());
            var list = day.ToList();
            for (var i = 0; i < list.Count; i++)
            {
                double top = i == 0 ? 14 : 0, bottom = i == list.Count - 1 ? 14 : 0;
                rows.Add(new EntryRow { Entry = list[i], Time = Local(list[i]).ToString("t"), Border = new(1, i == 0 ? 1 : 0, 1, 1), Corners = new(top, top, bottom, bottom) });
            }
        }
        Get<ItemsControl>("History").ItemsSource = rows;
        Get<TextBox>("Search").Visibility = found.Count > 0 || find != "" ? Visibility.Visible : Visibility.Collapsed;
        Text("HistoryNote").Visibility = rows.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        Text("HistoryNote").Text = find != "" ? "No dictation has these words." : d.Settings.KeepHistory
            ? "What you dictate is listed here. It is kept on this PC only, until you delete it." : "History is off. You can turn it on in Settings.";
    }

    void CheckMicrophone()
    {
        var (allowed, found) = (Recorder.IsAllowed(), Native.waveInGetNumDevs() > 0);
        if ((allowed, found) == (micAllowed, micFound)) return;
        (micAllowed, micFound) = (allowed, found);
        ShowStatus();
    }

    void ShowStatus()
    {
        var key = KeyMonitor.Label(d.Settings.HotKey);
        Text("BannerText").Text = $"Hold {key}, speak, and let go. Double-tap it to keep listening.";
        var (title, text, button) =
            !micAllowed ? ("Allow the microphone", "In Windows' settings, turn on microphone access for desktop apps.", "Open settings") :
            !micFound ? ("No microphone found", "Connect one, or check it in Windows' sound settings.", "Open settings") :
            d.Adding is { } a ? ($"Adding {Core.NameOf(a.code)}", $"{a.done:P0}", "") :
            d.State == Dictation.Models.Failed ? ("The language isn't ready", d.Problem, "Try again") :
            d.State == Dictation.Models.Loading ? ("Getting ready…", "This takes a moment.", "") :
            d.IsRecording ? ("Listening…", "Let go of the key to finish.", "") :
            ("Ready", $"Hold {key} and speak. Your voice stays on this PC.", "");
        (Text("StatusTitle").Text, Text("StatusText").Text) = (title, text);
        Get<Button>("StatusButton").Content = button;
        Get<Button>("StatusButton").Visibility = button == "" ? Visibility.Collapsed : Visibility.Visible;
        Get<ProgressBar>("StatusBar").Visibility = d.Adding == null ? Visibility.Collapsed : Visibility.Visible;
        Get<ProgressBar>("StatusBar").Value = d.Adding?.done ?? 0;
    }

    // MARK: Dictionary and snippets

    void Words()
    {
        var box = Get<TextBox>("Dictionary");
        box.Text = d.Settings.Dictionary;
        box.TextChanged += (_, _) => { d.Settings.Dictionary = box.Text; SaveSoon(); };

        void Show() => Get<ItemsControl>("Snippets").ItemsSource = d.Settings.Snippets.ToList();
        Show();
        var (say, write) = (Get<TextBox>("Say"), Get<TextBox>("Write"));
        Get<Button>("AddSnippet").Click += (_, _) =>
        {
            var (a, b) = (say.Text.Replace("=>", " ").Trim().TrimStart('#'), write.Text.Trim());
            if (a == "") { say.Focus(); return; }
            if (b == "") { write.Focus(); return; }
            d.Settings.Snippets.RemoveAll(s => string.Equals(s.Say, a, StringComparison.CurrentCultureIgnoreCase));
            d.Settings.Snippets.Insert(0, new Snippet { Say = a, Write = b });
            SaveNow();
            say.Text = write.Text = "";
            say.Focus();
            Show();
        };
        OnRow("Snippets", Get<ItemsControl>, (_, row) => { d.Settings.Snippets.Remove((Snippet)row); SaveNow(); Show(); });
    }

    // MARK: Languages

    void LanguagesPage()
    {
        Get<Button>("LargeButton").Click += (_, _) => LargeClicked();
        Get<CheckBox>("LargeOn").Click += (_, _) => d.SetLarge(d.LargeState != Dictation.Large.On);
        Get<TextBox>("FindLanguage").TextChanged += (_, _) => ShowLanguages();
        Get<ItemsControl>("Languages").ItemTemplateSelector = new Rows(w);
        OnRow("Languages", Get<ItemsControl>, async (what, item) =>
        {
            var row = (LanguageRow)item;
            if (what == "speak") { d.Speak(row.Code, !row.On); return; }
            if (await d.Add(row.Code) is { } wrong) MessageBox.Show(w, wrong, "Saylet", MessageBoxButton.OK, MessageBoxImage.Warning);
        });
    }

    void ShowLarge()
    {
        var state = d.LargeState;
        Get<Border>("Large").Visibility = state == Dictation.Large.Unavailable ? Visibility.Collapsed : Visibility.Visible;
        Text("LargeNote").Text = state == Dictation.Large.Failed ? d.LargeProblem : "It can make Saylet slow: text may take several seconds to appear, and it uses about 1 GB of memory while it's on.";
        var (b, on, bar) = (Get<Button>("LargeButton"), Get<CheckBox>("LargeOn"), Get<ProgressBar>("LargeBar"));
        b.Content = state switch
        {
            Dictation.Large.NotAdded => $"Add ({d.LargeBytes / 1e6:0} MB)", Dictation.Large.Downloading => $"Cancel ({d.LargeDone:P0})", Dictation.Large.Loading => "Getting ready…",
            Dictation.Large.Failed => "Try again", _ => "Remove",
        };
        b.IsEnabled = state != Dictation.Large.Loading;
        on.Visibility = state is Dictation.Large.On or Dictation.Large.Off ? Visibility.Visible : Visibility.Collapsed;
        on.IsChecked = state == Dictation.Large.On;
        bar.Visibility = state == Dictation.Large.Downloading ? Visibility.Visible : Visibility.Collapsed;
        bar.Value = d.LargeDone;
    }

    void LargeClicked()
    {
        switch (d.LargeState)
        {
            case Dictation.Large.NotAdded:
                if (MessageBox.Show(w, $"Download the larger model ({d.LargeBytes / 1e6:0} MB)?\n\nEvery dictation in Hindi or English will use it, and will be slower. You can turn it off at any time.", "Saylet", MessageBoxButton.OKCancel) == MessageBoxResult.OK) d.SetLarge(true);
                break;
            case Dictation.Large.Failed: d.SetLarge(true); break;
            case Dictation.Large.Downloading: d.SetLarge(false); break;
            default: d.RemoveLarge(); break;
        }
    }

    void ShowLanguages()
    {
        ShowLarge();
        var find = Get<TextBox>("FindLanguage").Text.Trim();
        LanguageRow Row(Language l, bool mine)
        {
            var size = d.DownloadSize(l.code); // 0: its file is here, because another language shares it
            return new()
            {
                Code = l.code, Name = l.name, On = d.Settings.Languages.Contains(l.code), CanAdd = d.Adding == null,
                AddLabel = d.Adding is { } a && a.code == l.code ? $"{a.done:P0}" : size == 0 ? "Add" : $"Add ({size / 1e6:0} MB)",
                HasVisibility = mine ? Visibility.Visible : Visibility.Collapsed, AddVisibility = mine ? Visibility.Collapsed : Visibility.Visible,
            };
        }
        bool Mine(Language l) => (l.built_in || d.Settings.Added.Contains(l.code)) && d.Has(l.code);
        var found = Core.Languages.Where(l => l.name.IndexOf(find, StringComparison.CurrentCultureIgnoreCase) >= 0).ToLookup(Mine);
        var rows = found[true].Select(l => (object)Row(l, true)).ToList();
        if (found[false].Any()) rows.Add("ADD A LANGUAGE");
        rows.AddRange(found[false].Select(l => Row(l, false)));
        Get<ItemsControl>("Languages").ItemsSource = rows;
    }

    // MARK: Settings

    void Row(string title, string note, FrameworkElement control)
    {
        var rows = Get<StackPanel>("SettingRows");
        AutomationProperties.SetName(control, title);
        DockPanel.SetDock(control, Dock.Right);
        control.VerticalAlignment = VerticalAlignment.Center;
        var words = new StackPanel { Margin = new(0, 0, 24, 0), VerticalAlignment = VerticalAlignment.Center, Children = { new TextBlock { Text = title, FontWeight = FontWeights.SemiBold } } };
        if (note != "") words.Children.Add(new TextBlock { Text = note, Style = (Style)w.FindResource("Note"), FontSize = 13.5, Margin = new(0, 2, 0, 0) });
        rows.Children.Add(new Border
        {
            BorderBrush = (Brush)w.FindResource("Line"), BorderThickness = new(0, rows.Children.Count == 0 ? 0 : 1, 0, 0), Padding = new(20, 14, 20, 14),
            Child = new DockPanel { Children = { control, words } },
        });
    }

    void Toggle(string title, string note, bool on, Action<bool> set)
    {
        var c = new CheckBox { IsChecked = on };
        c.Click += (_, _) => { set(c.IsChecked == true); SaveNow(); };
        Row(title, note, c);
    }

    void SettingsPage()
    {
        var s = d.Settings;
        var keys = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (HotKey k in Enum.GetValues(typeof(HotKey)))
        {
            var b = new RadioButton { Content = KeyMonitor.Label(k), IsChecked = s.HotKey == k };
            b.Checked += (_, _) => { d.Keys.HotKey = s.HotKey = k; SaveNow(); ShowStatus(); };
            keys.Children.Add(b);
        }
        Row("Shortcut", "Hold it to talk. Double-tap it, or press Space while holding, to keep listening. Esc cancels.", keys);

        const string standard = "The one Windows uses";
        var mic = new ComboBox { Width = 250 };
        void Fill()
        {
            mic.ItemsSource = Recorder.Devices().Where(n => n != "").Prepend(standard).ToList();
            mic.SelectedItem = s.Microphone == "" || !mic.Items.Contains(s.Microphone) ? standard : s.Microphone;
        }
        Fill();
        mic.DropDownOpened += (_, _) => Fill();
        mic.DropDownClosed += (_, _) => { s.Microphone = mic.SelectedItem is string n && n != standard ? n : ""; SaveNow(); };
        Row("Microphone", "", mic);

        Toggle("Remove filler words", "Leaves out “um” and “uh”.", s.RemoveFillers, on => s.RemoveFillers = on);
        Toggle("Hindi in English letters", "Writes “main theek hoon”. Turn it off for Hindi in its own script.", !s.OwnScript, on => s.OwnScript = !on);
        Toggle("Sounds", "A soft sound when Saylet starts listening and when it has written.", s.Sounds, on => s.Sounds = on);
        Toggle("Start with Windows", "Saylet waits in the tray, ready for the shortcut.", Settings.StartsWithWindows, on => Settings.StartsWithWindows = on);
        Toggle("Keep history", "Text only, never a recording, and never what goes into a password field. It stays on this PC.", s.KeepHistory, on => { s.KeepHistory = on; ShowHistory(); });

        var delete = new Button { Content = "Delete all" };
        delete.Click += (_, _) =>
        {
            if (MessageBox.Show(w, "Delete all dictations from the history? This can't be undone.", "Saylet", MessageBoxButton.OKCancel, MessageBoxImage.Question, MessageBoxResult.Cancel) != MessageBoxResult.OK) return;
            d.History.DeleteAll();
            ShowHistory();
        };
        Row("Delete history", "", delete);

        Toggle("Check for updates", "Asks GitHub once a day whether there is a new version. Nothing is installed until you say so.", s.CheckForUpdates, on => s.CheckForUpdates = on);
        var check = new Button { Content = "Check now" };
        check.Click += async (_, _) =>
        {
            check.IsEnabled = false;
            if (updater.Available != null) await InstallUpdate();
            else
            {
                await CheckForUpdate();
                check.Content = updater.Available != null ? $"Update to {updater.Available.version}" : problem ?? "Up to date";
            }
            check.IsEnabled = true;
        };
        Row("New version", "", check);
        Text("Version").Text = $"Saylet {Updater.Current}. Free and open source, under the Apache License 2.0.";
    }

    // MARK: Updates

    public async Task CheckForUpdate()
    {
        problem = null;
        try { await updater.Check(); }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException or CoreException) { problem = "Couldn't check"; }
        ShowUpdate();
    }

    void ShowUpdate()
    {
        var b = Get<Button>("Update");
        b.Visibility = updater.Available == null ? Visibility.Collapsed : Visibility.Visible;
        if (b.IsEnabled) b.Content = $"Update to {updater.Available?.version}";
    }

    async Task InstallUpdate()
    {
        var b = Get<Button>("Update");
        if (!b.IsEnabled) return;
        b.IsEnabled = false;
        try
        {
            await updater.Install(p => b.Content = $"Downloading… {p:P0}");
            SaveNow();
            quit();
        }
        catch (Exception e) when (e is CoreException or HttpRequestException or TaskCanceledException or IOException or System.ComponentModel.Win32Exception)
        {
            MessageBox.Show(w, e is CoreException ? e.Message : "The update couldn't be downloaded. Please try again later.", "Saylet", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
        b.IsEnabled = true;
        ShowUpdate();
    }

    // MARK: Help

    void HelpPage()
    {
        var rows = Get<StackPanel>("HelpRows");
        void Add(string title, string text)
        {
            rows.Children.Add(new TextBlock { Text = title, FontWeight = FontWeights.SemiBold, Margin = new(0, 14, 0, 4) });
            rows.Children.Add(new TextBlock { Text = text, Style = (Style)w.FindResource("Note") });
        }
        Add("Dictate", "Click where you want the text, hold the shortcut, speak, and let go. To talk for longer, double-tap the shortcut and press it once when you're done.");
        Add("Spoken commands", "Say “new line” or “new paragraph” with a short pause around it. Say “scratch that” to take back what you just said (English).");
        Add("Nothing happens in some app", "Apps that run as administrator don't let other apps see the shortcut or type into them.");
        Add("A name is always misheard", "Add it to the dictionary.");
        Add("Privacy", "Your speech is turned into text on this PC and is never sent anywhere. Saylet goes online only to check for a new version, and to fetch a new version or a language when you ask for it.");
        var link = new Button { Content = "Report a problem", HorizontalAlignment = HorizontalAlignment.Left, Margin = new(0, 22, 0, 0) };
        link.Click += (_, _) => Launch(Site + "/issues");
        rows.Children.Add(link);
    }

    static void Launch(string address)
    {
        try { Process.Start(new ProcessStartInfo(address) { UseShellExecute = true })?.Dispose(); }
        catch (System.ComponentModel.Win32Exception) { }
    }
}
