using System;
using System.Diagnostics;
using System.IO;
using System.Management;
using System.Runtime.InteropServices;
using System.Security.Cryptography.X509Certificates;
using System.Security.Principal;

internal static class WallpaperLink {
    const string Owner="wallpaper.mtt.owner";
    [DllImport("advapi32.dll",SetLastError=true)] static extern bool OpenProcessToken(IntPtr process,uint access,out IntPtr token);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("wintrust.dll",ExactSpelling=true)] static extern int WinVerifyTrust(IntPtr hwnd,ref Guid policy,ref TrustData trust);
    [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]
    struct TrustFile { public uint size; public string path; public IntPtr handle,subject; }
    [StructLayout(LayoutKind.Sequential)]
    struct TrustData {
        public uint size;
        public IntPtr callback,client;
        public uint ui,revocation,choice;
        public IntPtr file;
        public uint action;
        public IntPtr state,url;
        public uint flags,context;
        public IntPtr signature;
    }
    static bool Verified(string path) {
        var file=new TrustFile{size=(uint)Marshal.SizeOf(typeof(TrustFile)),path=path};
        var data=new TrustData{size=(uint)Marshal.SizeOf(typeof(TrustData)),ui=2,choice=1,flags=0x1000};
        Guid policy=new Guid("00AAC56B-CD44-11D0-8CC2-00C04FC295EE");
        data.file=Marshal.AllocHGlobal((int)file.size);
        try {
            Marshal.StructureToPtr(file,data.file,false);
            if(WinVerifyTrust(new IntPtr(-1),ref policy,ref data)!=0) return false;
            using(var cert=new X509Certificate2(X509Certificate.CreateFromSignedFile(path)))
                return cert.GetNameInfo(X509NameType.SimpleName,false)=="Skutta Software GmbH";
        } finally {
            Marshal.DestroyStructure(data.file,typeof(TrustFile));
            Marshal.FreeHGlobal(data.file);
        }
    }
    static bool SameUser(Process p) {
        IntPtr token;
        if(!OpenProcessToken(p.Handle,8,out token)) return false;
        try {
            using(var mine=WindowsIdentity.GetCurrent())
            using(var theirs=new WindowsIdentity(token)) return mine.User.Equals(theirs.User);
        } finally { CloseHandle(token); }
    }
    static bool LegacyRunning(int session) {
        string query="SELECT CommandLine FROM Win32_Process WHERE SessionId="+session+
            " AND (Name='powershell.exe' OR Name='pwsh.exe')";
        using(var search=new ManagementObjectSearcher(query))
        using(var rows=search.Get()) foreach(ManagementObject row in rows) {
            string command=row["CommandLine"] as string;
            if(command!=null && command.IndexOf("Watch-MatchDisplayWallpaper.ps1",StringComparison.OrdinalIgnoreCase)>=0)
                return true;
        }
        return false;
    }
    public static void Pause(string dir,Action<string> log) { Control(dir,true,log); }
    public static void Resume(string dir,Action<string> log) { Control(dir,false,log); }

    static void Control(string dir,bool pause,Action<string> log) {
        try {
            string owner=Path.Combine(dir,Owner);
            if(pause && (!File.Exists(Path.Combine(dir,"pause-wallpaper.flag")) || File.Exists(owner))) return;
            if(!pause && !File.Exists(owner)) return;
            int session=Process.GetCurrentProcess().SessionId;
            if(pause && (File.Exists(Path.Combine(dir,"wallpaper-stopped-by-matchdisplay.flag")) || LegacyRunning(session))) {
                log("external wallpaper watcher owns control");
                return;
            }
            string identity=pause?null:File.ReadAllText(owner);
            foreach(var process in Process.GetProcessesByName("wallpaper64")) using(process) {
                if(process.SessionId!=session || process.HasExited || !SameUser(process)) continue;
                string id=process.Id+" "+process.StartTime.ToUniversalTime().Ticks;
                if(!pause && identity!=id) continue;
                string path=process.MainModule.FileName;
                if(!String.Equals(Path.GetFileName(path),"wallpaper64.exe",StringComparison.OrdinalIgnoreCase)) continue;
                using(var locked=File.Open(path,FileMode.Open,FileAccess.Read,FileShare.Read)) {
                    if(!Verified(path) || process.HasExited) { log("wallpaper executable unavailable or unverified"); return; }
                    var info=new ProcessStartInfo(path,pause?"-control stop":"-control play"){
                        WorkingDirectory=Path.GetDirectoryName(path),UseShellExecute=false,
                        CreateNoWindow=true,WindowStyle=ProcessWindowStyle.Hidden
                    };
                    using(var child=Process.Start(info)) {
                        if(!child.WaitForExit(2500) || child.ExitCode!=0) { log("wallpaper command failed or timed out"); return; }
                    }
                }
                if(pause) File.WriteAllText(owner,id); else File.Delete(owner);
                log(pause?"wallpaper stopped":"wallpaper resumed");
                return;
            }
            if(!pause) File.Delete(owner);
        } catch(Exception e) { log("wallpaper unchanged: "+e.Message); }
    }
}
