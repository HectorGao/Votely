using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Security;
using Windows.Data.Xml.Dom;
using Windows.UI.Notifications;
using static Votely.UI;

namespace Votely;

// A portable WPF executable has no package identity. Register a per-user
// Start shortcut only if the user opts into Windows notifications.
internal sealed class SystemAlerts
{
    private readonly string identity;
    private readonly bool testing;
    private bool unavailable;
    private bool registered;
    internal string LastFailure { get; private set; }
    internal string Status => unavailable ?
        T("系统通知不可用。请保持 Votely 运行，将使用提醒卡。","Notifications unavailable. Keep Votely open for reminder cards.") :
        registered ? T("系统通知已就绪。","Windows notifications are enabled.") :
        T("默认只在应用运行时提醒。","Reminders run while Votely is open.");

    internal SystemAlerts(bool test)
    {
        testing = test;
        identity = test ? "HectorGao.Votely.SelfTest" : "HectorGao.Votely";
    }

    private bool Supported => !testing || Environment.GetEnvironmentVariable("VOTELY_TEST_NOTIFICATIONS") == "1";
    private ToastNotifier Channel => ToastNotificationManager.CreateToastNotifier(identity);

    internal bool Enable()
    {
        if (!Supported) return false;
        string step = "shortcut";
        try
        {
            if (!registered)
            {
                Shortcut.Register(identity,testing);
                registered = true;
            }
            step = "channel";
            var sender = Channel;
            step = "permission";
            NotificationSetting setting;
            try { setting = sender.Setting; }
            catch (Exception ex) when (ex.HResult == unchecked((int)0x80070490))
            {
                // A new unpackaged app may not have a channel until its first
                // notification. Only initialize a missing identity on opt-in.
                step = "initialize";
                var xml = new XmlDocument();
                xml.LoadXml("<toast><visual><binding template=\"ToastGeneric\"><text>Votely</text></binding></visual><audio silent=\"true\"/></toast>");
                var setup = new ToastNotification(xml) {
                    SuppressPopup = true, ExpirationTime = DateTimeOffset.Now.AddSeconds(15),
                    Tag = "setup", Group = "registration"
                };
                sender.Show(setup);
                ToastNotificationManager.History.Remove(setup.Tag, setup.Group, identity);
                step = "permission after initialization";
                setting = sender.Setting;
            }
            unavailable = setting != NotificationSetting.Enabled;
            LastFailure = unavailable ? setting.ToString() : null;
        }
        catch (Exception ex) { Failed(ex); LastFailure = step + " · " + LastFailure; }
        return !unavailable;
    }

    private void Failed(Exception ex)
    {
        unavailable = true;
        LastFailure = ex.GetType().Name + " " + ex.HResult.ToString("X") + " " + ex.Message;
    }

    private static string Tag(Note item)
    {
        // Unique per occurrence, including snoozes. No note contents in tags.
        // Board JSON retains milliseconds, not the sub-millisecond ticks
        // produced by relative alarms. Identify the same occurrence on reload.
        long milliseconds = item.Reminder.Value.ToUniversalTime().Ticks / TimeSpan.TicksPerMillisecond;
        var token = item.Id.ToString("N") + milliseconds.ToString(System.Globalization.CultureInfo.InvariantCulture);
        using var hash = System.Security.Cryptography.SHA256.Create();
        return BitConverter.ToString(hash.ComputeHash(System.Text.Encoding.UTF8.GetBytes(token)),0,7).Replace("-","");
    }

    private static XmlDocument Message(Note n)
    {
        var title = T("Votely · 到点提醒","Votely · Reminder");
        string body = n.Title;
        if (body.Length > 180) body = body.Substring(0, char.IsHighSurrogate(body[179]) ? 179 : 180) + "…";
        var xml = new XmlDocument();
        xml.LoadXml("<toast><visual><binding template=\"ToastGeneric\"><text>" + title +
            "</text><text>" + SecurityElement.Escape(body) + "</text></binding></visual></toast>");
        return xml;
    }

    internal bool TryShow(Note n)
    {
        if (!registered || testing) return false;
        try
        {
            var sender = Channel;
            if (sender.Setting != NotificationSetting.Enabled) { unavailable = true; return false; }
            sender.Show(new ToastNotification(Message(n)) { Tag = Tag(n), Group = "reminders" });
            unavailable = false;
            return true;
        }
        catch (Exception ex) { Failed(ex); return false; }
    }

    internal HashSet<string> Resume()
    {
        var delivered = new HashSet<string>();
        if (!Supported || !registered) return delivered;
        try
        {
            var sender = Channel;
            foreach (var n in sender.GetScheduledToastNotifications().Where(t => t.Group == "reminders").ToArray())
                sender.RemoveFromSchedule(n);
            if (testing && sender.GetScheduledToastNotifications().Any(t => t.Group == "reminders"))
                throw new InvalidOperationException("Scheduled notifications were not cleared");
            foreach (var toast in ToastNotificationManager.History.GetHistory(identity))
                if (toast.Group == "reminders") delivered.Add(toast.Tag);
        }
        catch (Exception ex) { Failed(ex); }
        return delivered;
    }

    internal void Resume(Board data)
    {
        if (!data.SystemReminders || !Supported) return;
        Enable();
        var delivered = Resume();
        foreach (var item in data.Active.Where(n => n.NeedsAlert(DateTime.Now)))
            if (delivered.Contains(Tag(item))) item.Acknowledged = true;
    }

    internal int Schedule(Board data)
    {
        if (!data.SystemReminders || !registered || !Supported) return 0;
        int count = 0;
        try
        {
            var sender = Channel;
            if (sender.Setting != NotificationSetting.Enabled) return 0;
            foreach (var item in data.Upcoming(DateTime.Now.AddSeconds(1),64))
            {
                var fire = item.Reminder.Value;
                if (TimeZoneInfo.Local.IsInvalidTime(fire)) continue;
                // The scheduler returns the object for cancellation. A separate
                // developer ID is unnecessary and is rejected on some builds.
                var notification = new ScheduledToastNotification(Message(item),new DateTimeOffset(fire))
                { Tag = Tag(item), Group = "reminders" };
                sender.AddToSchedule(notification);
                count++;
            }
            if (testing && sender.GetScheduledToastNotifications().Count(t => t.Group == "reminders") != count)
                throw new InvalidOperationException("Windows did not retain the requested schedule");
        }
        catch (Exception ex) { Failed(ex); return -1; }
        return count;
    }

    private static class Shortcut
    {
        [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
        private static extern void SetCurrentProcessExplicitAppUserModelID(string id);

        [DllImport("shell32.dll",CharSet = CharSet.Unicode,ExactSpelling = true)]
        private static extern void SHChangeNotify(int change,uint flags,string path,IntPtr unused);

        [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IShellLinkW
        {
            void GetPath(); void GetIDList(); void SetIDList(); void GetDescription();
            void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string text);
            void GetWorkingDirectory(); void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string path);
            void GetArguments(); void SetArguments(); void GetHotkey(); void SetHotkey();
            void GetShowCmd(); void SetShowCmd(); void GetIconLocation(); void SetIconLocation();
            void SetRelativePath(); void Resolve();
            void SetPath([MarshalAs(UnmanagedType.LPWStr)] string path);
        }

        [StructLayout(LayoutKind.Sequential, Pack = 4)]
        private struct PropertyKey { public Guid Format; public uint Id; }
        [StructLayout(LayoutKind.Explicit,Size = 24)]
        private struct Variant
        {
            [FieldOffset(0)] public ushort Type;
            [FieldOffset(8)] public IntPtr Pointer;
        }
        [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IPropertyStore
        {
            void GetCount(); void GetAt(); void GetValue();
            void SetValue(ref PropertyKey key,ref Variant value);
            void Commit();
        }

        internal static void Register(string identity,bool test)
        {
            var program = System.Windows.Forms.Application.ExecutablePath;
            var directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs),
                test ? "Votely self-test" : "Votely");
            Directory.CreateDirectory(directory);
            var name = Path.Combine(directory,test ? "Votely self-test.lnk" : "Votely.lnk");
            SetCurrentProcessExplicitAppUserModelID(identity);
            var link = (IShellLinkW)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("00021401-0000-0000-C000-000000000046")));
            try
            {
                link.SetPath(program);
                link.SetWorkingDirectory(Path.GetDirectoryName(program));
                link.SetDescription("Votely");
                var store = (IPropertyStore)link;
                var key = new PropertyKey { Format = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), Id = 5 };
                var value = new Variant { Type = 31, Pointer = Marshal.StringToCoTaskMemUni(identity) };
                try { store.SetValue(ref key,ref value); }
                finally { Marshal.FreeCoTaskMem(value.Pointer); }
                store.Commit();
                ((IPersistFile)link).Save(name,true);
                // Let the shell notice the shortcut before the first toast,
                // including on a fresh profile with an empty Start menu.
                SHChangeNotify(0x00000002,0x00001005,name,IntPtr.Zero);
            }
            finally { Marshal.ReleaseComObject(link); }
        }
    }
}
