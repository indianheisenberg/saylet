using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;
using Microsoft.Win32;
using Forms = System.Windows.Forms;

namespace Saylet;

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        // one Saylet per user session: starting it again shows the window of the one that runs
        using var show = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\Saylet.Show");
        using var one = new Mutex(true, @"Local\Saylet", out var first);
        if (!first) { show.Set(); return; }

        AppDomain.CurrentDomain.UnhandledException += (_, e) => Paths.Try(() => File.WriteAllText(Path.Combine(Paths.Local, "crash.txt"), $"{DateTime.Now}\n{e.ExceptionObject}"));
        Native.StayFast();
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.Startup += (_, _) => Start(app, show, args.Contains("--background"));
        app.Run();
    }

    static void Start(Application app, EventWaitHandle show, bool background)
    {
        var settings = Settings.Load();
        var hidden = new HwndSource(new HwndSourceParameters("Saylet clipboard") { WindowStyle = 0, ParentWindow = (IntPtr)(-3) });
        var dictation = new Dictation(settings, new Overlay(MainWindow.Sans), hidden.Handle);
        var updater = new Updater();
        var tray = new Forms.NotifyIcon { Text = "Saylet", Visible = true };
        using (var s = typeof(Program).Assembly.GetManifestResourceStream("Saylet.ico")) tray.Icon = new System.Drawing.Icon(s, Forms.SystemInformation.SmallIconSize);

        void Quit()
        {
            tray.Visible = false;
            app.Shutdown();
        }
        var window = new MainWindow(dictation, updater, Quit);

        var menu = new Forms.ContextMenuStrip { ShowImageMargin = false };
        menu.Opening += (_, e) =>
        {
            menu.Items.Clear();
            menu.Items.Add(new Forms.ToolStripMenuItem(dictation.State == Dictation.Models.Ready ? $"Hold {KeyMonitor.Label(settings.HotKey)} and speak" : "Saylet isn't ready yet") { Enabled = false });
            if (dictation.History.List("", 1).FirstOrDefault() is { } last) menu.Items.Add("Copy last dictation", null, (_, _) => dictation.Inserter.Copy(last.text));
            menu.Items.Add(new Forms.ToolStripSeparator());
            menu.Items.Add("Open Saylet", null, (_, _) => window.Open());
            menu.Items.Add("Settings", null, (_, _) => { window.Open(); window.Go("Settings"); });
            menu.Items.Add("Quit", null, (_, _) => Quit());
            e.Cancel = false; // it starts out cancelled when the menu was empty
        };
        tray.ContextMenuStrip = menu;
        tray.MouseClick += (_, e) => { if (e.Button == Forms.MouseButtons.Left) window.Open(); };
        tray.BalloonTipClicked += (_, _) => window.Open();

        ThreadPool.RegisterWaitForSingleObject(show, (_, _) => app.Dispatcher.BeginInvoke(window.Open), null, Timeout.Infinite, false);
        SystemEvents.SessionSwitch += (_, _) => app.Dispatcher.BeginInvoke(dictation.Cancel);
        SystemEvents.PowerModeChanged += (_, e) => { if (e.Mode == PowerModes.Suspend) app.Dispatcher.BeginInvoke(dictation.Cancel); };

        var daily = new DispatcherTimer { Interval = TimeSpan.FromSeconds(20) };
        daily.Tick += async (_, _) =>
        {
            daily.Interval = TimeSpan.FromHours(24);
            if (!settings.CheckForUpdates) return;
            var before = updater.Available;
            await window.CheckForUpdate();
            if (updater.Available != null && updater.Available != before) tray.ShowBalloonTip(8000, "Update available", $"Saylet {updater.Available.version} is ready to install.", Forms.ToolTipIcon.None);
        };
        daily.Start();

        if (background && settings.Opened) return;
        settings.Opened = true;
        settings.Save();
        window.Open();
    }
}
