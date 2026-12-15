using System;
using System.IO;
using System.Security.Principal;
using System.Windows.Forms;

// Only the installed controller may own a logon task. No password, elevation,
// unlock trigger or periodic wake. Portable copies keep their existing lifetime.
internal static class HotkeyTask {
    const string Description="MatchDesk display hotkeys (per-user v1)";
    const int Interactive=3, CreateOnly=2, LogonTrigger=9;
    internal static readonly string InstalledPath=Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
        @"RustDesk Windows Host\Display4K\MatchDisplay.exe");
    internal static bool Installed {
        get { return String.Equals(Application.ExecutablePath,InstalledPath,StringComparison.OrdinalIgnoreCase); }
    }
    static string Sid {
        get { using(var id=WindowsIdentity.GetCurrent()) return id.User.Value; }
    }
    static string Name { get { return "MatchDesk.DisplayHotkeys."+Sid; } }
    static dynamic Connect() {
        dynamic service=Activator.CreateInstance(Type.GetTypeFromProgID("Schedule.Service",true));
        service.Connect();
        return service;
    }
    static bool SameUser(string id) {
        if(String.IsNullOrEmpty(id)) return false;
        if(id.StartsWith("S-",StringComparison.OrdinalIgnoreCase)) return id==Sid;
        return new NTAccount(id).Translate(typeof(SecurityIdentifier)).Value==Sid;
    }
    static bool Owned(dynamic d) {
        return d.RegistrationInfo.Description==Description &&
            d.Actions.Count==1 && d.Actions[1].Type==0 &&
            String.Equals((string)d.Actions[1].Path,InstalledPath,StringComparison.OrdinalIgnoreCase) &&
            d.Actions[1].Arguments=="resident" &&
            d.Principal.LogonType==Interactive && d.Principal.RunLevel==0 &&
            SameUser((string)d.Principal.UserId) &&
            d.Triggers.Count==1 && d.Triggers[1].Type==LogonTrigger &&
            SameUser((string)d.Triggers[1].UserId);
    }
    static dynamic Find(dynamic root) {
        dynamic task;
        try { task=root.GetTask(Name); }
        catch(Exception e) {
            if(e.HResult==unchecked((int)0x80070002)) return null;
            throw;
        }
        if(!Owned(task.Definition)) throw new InvalidOperationException("Conflicting hotkey task; left unchanged.");
        return task;
    }
    static dynamic Definition(dynamic service) {
        dynamic d=service.NewTask(0);
        d.RegistrationInfo.Description=Description;
        d.Principal.UserId=Sid;
        d.Principal.LogonType=Interactive;
        d.Principal.RunLevel=0;
        dynamic settings=d.Settings;
        settings.DisallowStartIfOnBatteries=false;
        settings.StopIfGoingOnBatteries=false;
        settings.WakeToRun=false;
        settings.MultipleInstances=2;
        settings.ExecutionTimeLimit="PT0S";
        settings.RestartInterval="PT1M";
        settings.RestartCount=3;
        dynamic trigger=d.Triggers.Create(LogonTrigger);
        trigger.UserId=Sid;
        dynamic action=d.Actions.Create(0);
        action.Path=InstalledPath;
        action.Arguments="resident";
        action.WorkingDirectory=Path.GetDirectoryName(InstalledPath);
        return d;
    }
    static bool HasLegacyTask(dynamic root) {
        try { return root.GetTask("MatchDisplayHotkeys").Enabled; }
        catch(Exception e) {
            if(e.HResult==unchecked((int)0x80070002)) return false;
            throw;
        }
    }
    internal static void Start() {
        dynamic service=Connect();
        dynamic root=service.GetFolder(@"\");
        dynamic task=Find(root);
        bool created=task==null;
        if(created) {
            if(File.Exists(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Startup),"MatchDisplay.lnk")) ||
                HasLegacyTask(root))
                throw new InvalidOperationException("Existing MatchDisplay startup entry; not changing it.");
            task=root.RegisterTaskDefinition(Name,Definition(service),CreateOnly,Sid,null,Interactive);
        }
        try {
            if(!task.Enabled || !Owned(task.Definition)) throw new InvalidOperationException("Invalid or disabled hotkey task.");
            task.Run(null);
        } catch {
            if(created && Find(root)!=null) root.DeleteTask(Name,0);
            throw;
        }
    }
    internal static void Remove() {
        dynamic root=Connect().GetFolder(@"\");
        if(Find(root)!=null) root.DeleteTask(Name,0);
    }
}
