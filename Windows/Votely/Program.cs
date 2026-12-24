using System;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows;

namespace Votely;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        AppDomain.CurrentDomain.AssemblyResolve += (_, request) =>
        {
            if (new AssemblyName(request.Name).Name != "BouncyCastle.Cryptography") return null;
            using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("Votely.BC.dll");
            using var buffer = new MemoryStream();
            stream.CopyTo(buffer);
            return Assembly.Load(buffer.ToArray());
        };
        if (args.Length > 0 && args[0] == "--apply-update") return WindowsUpdate.Apply(args);
        bool test = args.Length == 2 && args[0] == "--self-test";
        string folder = test ? Path.Combine(Path.GetTempPath(), "Votely 口述 Test-" + Guid.NewGuid().ToString("N")) :
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Votely");
        using var single = new Mutex(true, test ? null : @"Local\Votely.Windows", out bool owner);
        using var show = new EventWaitHandle(false, EventResetMode.AutoReset, test ? null : @"Local\Votely.Windows.Show");
        if (!owner) { show.Set(); return 0; }
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        UI.Chinese = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh";
        Session session = null;
        RegisteredWaitHandle wake = null;
        string output = test ? Path.GetFullPath(args[1]) : null;
        void Error(Exception ex)
        {
            if (test) File.AppendAllText(Path.Combine(output, "result.txt"), "FAIL " + ex + Environment.NewLine);
            else MessageBox.Show(UI.T("无法安全地打开便签。原文件已保留，请检查此位置。\n",
                "Could not safely open notes. The original file was kept. Check this folder.\n") + folder,
                "Votely", MessageBoxButton.OK, MessageBoxImage.Warning);
            app.Shutdown(1);
        }
        if (test)
        {
            Directory.CreateDirectory(output);
            app.DispatcherUnhandledException += (_, e) => { e.Handled = true; Error(e.Exception); };
        }
        app.Startup += async (_, _) =>
        {
            try
            {
                var disk = new Library(folder);
                session = new Session(disk, test);
                if (test)
                {
                    await WindowsChecks.Run(session, folder, output);
                    session.Quit();
                }
                else
                {
                    wake = ThreadPool.RegisterWaitForSingleObject(show, (_, _) =>
                        app.Dispatcher.BeginInvoke(new Action(() => session.Hub.Open())), null, Timeout.Infinite, false);
                }
            }
            catch (Exception ex) { Error(ex); }
        };
        app.Exit += (_, _) => { wake?.Unregister(null); session?.Dispose(); };
        return app.Run();
    }
}
