// MatchDisplay: Ctrl+Alt+F10 = MTT only, Ctrl+Alt+F11 = restore the original displays.
// .NET Framework 4.8, csc /target:winexe /platform:x64 /optimize+ /r:System.Windows.Forms.dll /r:System.Management.dll /r:Microsoft.CSharp.dll MatchDisplay.cs WallpaperLink.cs HotkeyTask.cs
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Security.Cryptography;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Microsoft.Win32;

sealed class MatchDisplay : NativeWindow {
    const string User32 = "user32.dll";
    const int AllPaths=1, ActivePaths=2;
    const int Supplied=0x20, Validate=0x40, Apply=0x80;
    // DISPLAYCONFIG_PATH_INFO and DISPLAYCONFIG_MODE_INFO, non-virtual-aware CCD ABI.
    const int PathBytes=72, ModeBytes=64, MaxCount=16384;
    const string MutexName=@"Local\MatchDisplay.v1", GateName=@"Local\MatchDisplay.MTT.Switch";
    const string OffEvent=@"Local\MatchDisplay.Off", OnEvent=@"Local\MatchDisplay.On";
    const string MttEvent=@"Local\MatchDisplay.MTT.1600p";
    // Creation, not the event's signalled state, coordinates with virtual_display_manager.rs.
    const string DisplayLease=@"Local\MatchDesk.VirtualDisplay.v1";
    static readonly string Dir=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"MatchDisplay");
    static readonly string Snapshot=Path.Combine(Dir,"layout.mtt.bin");
    static readonly StringComparer Same=StringComparer.OrdinalIgnoreCase;
    static readonly Encoding Utf8=new UTF8Encoding(false);
    static readonly Mode FourK=new Mode(3840,2160,60,false), Wide=new Mode(2560,1600,120,false),
        IPad11=new Mode(2420,1668,60,false), IPad43=new Mode(2560,1920,60,false),
        FourKHDR=new Mode(3840,2160,60,true), WideHDR=new Mode(2560,1600,120,true);

    [DllImport(User32)] static extern int GetDisplayConfigBufferSizes(int flags,out int paths,out int modes);
    [DllImport(User32)] static extern int QueryDisplayConfig(int flags,ref int np,[Out] byte[] paths,
        ref int nm,[Out] byte[] modes,IntPtr topology);
    [DllImport(User32)] static extern int SetDisplayConfig(int np,[In] byte[] paths,int nm,[In] byte[] modes,int flags);
    [DllImport(User32)] static extern int DisplayConfigGetDeviceInfo([In,Out] byte[] packet);
    [DllImport(User32)] static extern int DisplayConfigSetDeviceInfo([In] byte[] packet);
    [DllImport(User32,SetLastError=true)] static extern bool RegisterHotKey(IntPtr window,int id,int mods,int key);
    [DllImport(User32)] static extern bool UnregisterHotKey(IntPtr window,int id);

    static void Check(int code,string action) {
        if(code!=0) throw new Win32Exception(code,action+" ["+code+"]: "+new Win32Exception(code).Message);
    }
    static void Require(bool valid,string error) { if(!valid) throw new InvalidOperationException(error); }
    static int I(byte[] b,int offset) { return BitConverter.ToInt32(b,offset); }
    static void W(byte[] b,int offset,int value) { BitConverter.GetBytes(value).CopyTo(b,offset); }
    static string Str(byte[] b,int offset,int count) { return Encoding.Unicode.GetString(b,offset,count).Split('\0')[0]; }
    static void Log(string message) {
        try { File.AppendAllText(Path.Combine(Dir,"events.log"),DateTime.Now.ToString("s")+" "+message+Environment.NewLine,Utf8); }
        catch(IOException) {} catch(UnauthorizedAccessException) {}
    }
    sealed class Mode {
        public readonly int Width,Height,Hz;
        public readonly bool Hdr;
        public Mode(int w,int h,int hz,bool hdr) { Width=w;Height=h;Hz=hz;Hdr=hdr; }
        public override string ToString() { return Width+"x"+Height+"@"+Hz+(Hdr?" HDR":" SDR"); }
    }
    static bool Rate(int n,int d,int hz) {
        return n>0 && d>0 && Math.Abs((double)n/d-hz)<0.01;
    }
    static string Instance(string adapter) {
        if(!adapter.StartsWith(@"\\?\",StringComparison.Ordinal)) return "";
        int end=adapter.IndexOf("#{",StringComparison.Ordinal);
        return end>4 ? adapter.Substring(4,end-4).Replace('#','\\') : "";
    }
    static string[] DisplayIds(string adapter) {
        string instance=Instance(adapter);
        if(instance.Length==0) return new string[0];
        return HardwareIds(instance);
    }
    static string[] HardwareIds(string instance) {
        using(var key=Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Enum\"+instance)) {
            if(key==null || !Same.Equals(key.GetValue("ClassGUID") as string,"{4d36e968-e325-11ce-bfc1-08002be10318}"))
                return new string[0];
            return key.GetValue("HardwareID") as string[] ?? new string[0];
        }
    }
    static bool ManagedRegistration(string node,string stage) {
        const string nodePrefix=@"ROOT\DISPLAY\";
        string stagePrefix=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
            @"RustDesk Windows Host\Display4K\managed-");
        Guid id;
        return node!=null && node.Length==nodePrefix.Length+4 &&
            node.StartsWith(nodePrefix,StringComparison.OrdinalIgnoreCase) &&
            node.Substring(nodePrefix.Length).All(c=>c>='0' && c<='9') &&
            stage!=null && stage.Length==stagePrefix.Length+32 &&
            stage.StartsWith(stagePrefix,StringComparison.OrdinalIgnoreCase) &&
            Guid.TryParseExact(stage.Substring(stagePrefix.Length),"N",out id);
    }
    static bool InstalledDisplay() {
        // A manually configured driver must never look like an invitation to reinstall.
        try {
            using(var key=Registry.LocalMachine.OpenSubKey(@"SOFTWARE\MikeTheTech\VirtualDisplayDriver"))
                if(key!=null) return true;
            using(var devices=Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Enum\ROOT\DISPLAY"))
                return devices!=null && devices.GetSubKeyNames().Any(node=>
                    HardwareIds(@"ROOT\DISPLAY\"+node).Any(id=>Same.Equals(id,@"Root\MttVDD")||Same.Equals(id,"MttVDD")));
        } catch(UnauthorizedAccessException) { return true; }
          catch(System.Security.SecurityException) { return true; }
          catch(IOException) { return true; }
    }
    static bool ManagedDisplay() {
        try {
            using(var key=Registry.LocalMachine.OpenSubKey(@"SOFTWARE\MikeTheTech\VirtualDisplayDriver")) {
                if(key==null) return false;
                string node=key.GetValue("MatchDesk4KNode",null,RegistryValueOptions.DoNotExpandEnvironmentNames) as string;
                string stage=key.GetValue("VDDPATH",null,RegistryValueOptions.DoNotExpandEnvironmentNames) as string;
                if(!ManagedRegistration(node,stage) || !Directory.Exists(stage) ||
                    (File.GetAttributes(stage)&FileAttributes.ReparsePoint)!=0) return false;
                return HardwareIds(node).Any(id=>Same.Equals(id,@"Root\MttVDD") || Same.Equals(id,"MttVDD"));
            }
        } catch(UnauthorizedAccessException) { return false; }
          catch(System.Security.SecurityException) { return false; }
          catch(IOException) { return false; }
    }

    sealed class Endpoint {
        public readonly int X;
        public readonly string Adapter,Monitor,Label;
        public readonly string[] Ids;
        public readonly bool Mtt,Physical,Available,Active;
        public Endpoint(Layout l,int x) {
            X=x;
            byte[] a=l.Info(x,4,276), t=l.Info(x,2,420);
            Adapter=a==null?"":Str(a,20,256);
            Monitor=t==null?"":Str(t,164,256);
            Label=t==null?"":Str(t,36,128);
            Ids=DisplayIds(Adapter);
            Active=(I(l.P,x+68)&1)!=0;
            Available=I(l.P,x+60)!=0 && Monitor.Length>0;
            // Match MttVDD.inf's exact hardware IDs rather than a display number, friendly name or EDID alone.
            Mtt=Ids.Any(id=>Same.Equals(id,@"Root\MttVDD")||Same.Equals(id,"MttVDD")) &&
                Monitor.StartsWith(@"\\?\DISPLAY#MTT1337#",StringComparison.OrdinalIgnoreCase);
            int tech=I(l.P,x+36);
            Physical=Ids.Any(id=>id.StartsWith(@"PCI\",StringComparison.OrdinalIgnoreCase)) &&
                (tech==Int32.MinValue || (tech>=0 && tech<=14) || tech==18);
        }
        public bool Matches(Endpoint other) { return Same.Equals(Monitor,other.Monitor) && Same.Equals(Adapter,other.Adapter); }
    }
    sealed class Layout {
        public byte[] P,M;
        public Endpoint[] Ends;
        public int N { get {return P.Length/PathBytes;} }
        public int K { get {return M.Length/ModeBytes;} }
        public Layout(byte[] paths,byte[] modes,bool inspect) {
            P=paths; M=modes;
            if(inspect) Ends=Enumerable.Range(0,N).Select(i=>new Endpoint(this,i*PathBytes)).ToArray();
        }
        public static Layout Read(int flags) {
            IntPtr topology=IntPtr.Zero;
            for(int i=0;i<6;i++) {
                int n,k;
                Check(GetDisplayConfigBufferSizes(flags,out n,out k),"GetDisplayConfigBufferSizes");
                if(n==0 && flags==ActivePaths) return new Layout(new byte[0],new byte[0],true);
                Require(n>0 && n<=MaxCount && k>=0 && k<=MaxCount,"Invalid CCD counts.");
                byte[] p=new byte[n*PathBytes],m=new byte[k*ModeBytes];
                int e=QueryDisplayConfig(flags,ref n,p,ref k,m,topology);
                if(e==122) continue;
                Check(e,"QueryDisplayConfig");
                Require(n>0 || flags==ActivePaths,"No display path returned.");
                Array.Resize(ref p,n*PathBytes); Array.Resize(ref m,k*ModeBytes);
                return new Layout(p,m,true);
            }
            throw new InvalidOperationException("Display enumeration did not stabilize.");
        }
        public byte[] Info(int x,int type,int size) {
            byte[] data=new byte[size];
            W(data,0,type); W(data,4,size);
            Array.Copy(P,x+(type==1?0:20),data,8,type==4?8:12);
            return DisplayConfigGetDeviceInfo(data)==0 ? data : null;
        }
        public int Source(int x) {
            int i=I(P,x+12);
            Require(i>=0 && i<K && I(M,i*ModeBytes)==1,"Missing active source mode.");
            return i*ModeBytes+16;
        }
        public string Summary() {
            if(N==0) return "No active displays";
            return string.Join(" | ",Ends.Select(e=>{
                int x=e.X,s=Source(x);
                return e.Adapter.Split('#')[0]+" "+I(P,x+28)+" "+I(M,s)+"x"+I(M,s+4)+
                    " @"+I(P,x+48)+"/"+I(P,x+52)+" ("+I(M,s+12)+","+I(M,s+16)+")";
            }));
        }
        public string Dump() {
            var sb=new StringBuilder();
            foreach(Endpoint e in Ends) {
                if(!e.Active && !e.Available) continue;
                int x=e.X;
                sb.AppendFormat("path={0} active={1} available={2} type={3} source={4} target={5} tech={6} rotation={7} scale={8} refresh={9}/{10}",
                    x/PathBytes,e.Active,e.Available,e.Mtt?"MTT":e.Physical?"physical":"other",I(P,x+8),I(P,x+28),
                    I(P,x+36),I(P,x+40),I(P,x+44),I(P,x+48),I(P,x+52));
                if(e.Active && I(P,x+12)>=0) {
                    int s=Source(x);
                    sb.AppendFormat(" mode={0}x{1} pos={2},{3}",I(M,s),I(M,s+4),I(M,s+12),I(M,s+16));
                    int t=I(P,x+32);
                    if(t>=0 && t<K) sb.AppendFormat(" signal={0}x{1}@{2}/{3}",I(M,64*t+40),I(M,64*t+44),I(M,64*t+32),I(M,64*t+36));
                }
                byte[] pref=e.Available?Info(x,3,80):null;
                if(pref!=null) sb.AppendFormat(" preferred={0}x{1}@{2}/{3}",I(pref,20),I(pref,24),I(pref,48),I(pref,52));
                sb.AppendLine();
                sb.AppendLine("  adapter="+e.Adapter+" hardware="+string.Join(",",e.Ids));
                sb.AppendLine("  monitor="+e.Monitor+" label="+e.Label);
            }
            return sb.ToString();
        }
        public bool AllPhysical() { return N>0 && Ends.All(e=>e.Active && e.Available && e.Physical && !e.Mtt); }
        public bool IsOnly(Endpoint wanted,Mode mode) {
            if(N!=1 || !Ends[0].Mtt || !Ends[0].Matches(wanted)) return false;
            int s=Source(0),t=I(P,32);
            if(I(M,s)!=mode.Width || I(M,s+4)!=mode.Height || I(M,s+12)!=0 || I(M,s+16)!=0 ||
               !Rate(I(P,48),I(P,52),mode.Hz)) return false;
            if(t<0 || t>=K || I(M,t*ModeBytes)!=2) return false;
            {
                t*=ModeBytes;
                if(I(M,t+40)!=mode.Width || I(M,t+44)!=mode.Height ||
                   !Rate(I(M,t+32),I(M,t+36),mode.Hz)) return false;
            }
            return true;
        }
        public string Color() {
            if(N!=1 || !Ends[0].Mtt) return "";
            var c=Info(0,15,36);
            if(c==null) return " color=unknown";
            return " hdrSupported="+((I(c,20)&16)!=0)+" hdr="+(I(c,32)==2)+" bpc="+I(c,28)+" encoding="+I(c,24);
        }
        public void SetMttHdr(Endpoint expected,Mode mode) {
            Require(IsOnly(expected,mode),"Color change requires the verified MTT-only desktop.");
            byte[] info=Info(0,15,36);
            if(info==null) {
                Require(!mode.Hdr,"Windows HDR capability information is unavailable.");
                var legacy=Info(0,9,32);
                Require(legacy!=null && (I(legacy,20)&2)==0,"Cannot confirm SDR mode.");
                return;
            }
            int flags=I(info,20);
            if(mode.Hdr) Require((flags&16)!=0 && (flags&8)==0,"MTT HDR is unsupported or limited by policy.");
            if((I(info,32)==2)==mode.Hdr && ((flags&32)!=0)==mode.Hdr) return;
            var command=new byte[24];
            W(command,0,16); W(command,4,24); Array.Copy(P,20,command,8,12);
            W(command,20,mode.Hdr?1:0);
            Check(DisplayConfigSetDeviceInfo(command),"Set MTT HDR state");
        }
        public bool HasColor(Mode mode) {
            if(N!=1 || !Ends[0].Mtt) return false;
            var info=Info(0,15,36);
            if(info==null) {
                var legacy=Info(0,9,32);
                return !mode.Hdr && legacy!=null && (I(legacy,20)&2)==0;
            }
            return mode.Hdr ? I(info,32)==2 && I(info,28)>=10 : I(info,32)==0;
        }
        public int Submit(bool validate) {
            // Never allow automatic resolution adjustment or persist a temporary display topology.
            return SetDisplayConfig(N,P,K,M,Supplied|(validate?Validate:Apply));
        }
        public Endpoint[] MttPaths() {
            var paths=Ends.Where(e=>e.Mtt && e.Available).ToArray();
            Require(paths.Length>0,"No connected MttVDD target found.");
            Require(paths.All(e=>e.Matches(paths[0]) && I(P,e.X+28)==I(P,paths[0].X+28)),
                "Multiple MttVDD targets. Refusing to choose.");
            return paths.OrderByDescending(e=>e.Active).ThenBy(e=>I(P,e.X+8)).ToArray();
        }
        public Layout Requested(Endpoint e,Mode mode,bool preferred) {
            var p=new byte[PathBytes];
            Array.Copy(P,e.X,p,0,PathBytes);
            var m=new byte[preferred ? 128 : 64];
            W(p,12,0); W(p,16,0); W(p,32,-1);
            W(p,40,1); W(p,44,1); W(p,48,mode.Hz); W(p,52,1); W(p,56,1);
            W(p,60,1); W(p,64,0); W(p,68,1);
            W(m,0,1); W(m,4,I(p,8)); Array.Copy(p,0,m,8,8);
            W(m,16,mode.Width); W(m,20,mode.Height); W(m,24,4);
            if(preferred) {
                byte[] pref=Info(e.X,3,80);
                if(pref==null || I(pref,20)!=mode.Width || I(pref,24)!=mode.Height ||
                   I(pref,56)!=mode.Width || I(pref,60)!=mode.Height ||
                   !Rate(I(pref,48),I(pref,52),mode.Hz)) return null;
                W(p,32,1); W(m,64,2); W(m,68,I(p,28));
                Array.Copy(p,20,m,72,8); Array.Copy(pref,32,m,80,48);
            }
            return new Layout(p,m,false);
        }
        public Layout Plan(Mode mode) {
            int err=87;
            foreach(var e in MttPaths()) foreach(bool preferred in new[]{true,false}) {
                var target=Requested(e,mode,preferred);
                if(target==null) continue;
                err=target.Submit(true);
                if(err==0) return target;
            }
            throw new Win32Exception(err,"MTT does not validate at "+mode+" ["+err+"]");
        }

        public bool Equivalent(Layout current) {
            if(N!=current.N || !current.AllPhysical()) return false;
            foreach(var saved in Ends) {
                var actual=current.Ends.SingleOrDefault(e=>e.Matches(saved));
                if(actual==null) return false;
                int x=saved.X,y=actual.X,s=Source(x),t=current.Source(y);
                for(int i=0;i<20;i+=4) if(I(M,s+i)!=I(current.M,t+i)) return false;
                int a=I(P,x+32),b=I(current.P,y+32);
                if(a<0||a>=K||b<0||b>=current.K) return false;
                a*=ModeBytes; b*=ModeBytes;
                if(I(M,a)!=2 || I(current.M,b)!=2 || I(M,a+40)<=0 || I(M,a+44)<=0 ||
                    I(M,a+40)!=I(current.M,b+40) || I(M,a+44)!=I(current.M,b+44) ||
                    I(M,a+32)<=0 || I(M,a+36)<=0 || I(current.M,b+32)<=0 || I(current.M,b+36)<=0 ||
                    (long)I(M,a+32)*I(current.M,b+36)!=(long)I(current.M,b+32)*I(M,a+36)) return false;
                if(I(P,x+40)!=I(current.P,y+40) || I(P,x+44)!=I(current.P,y+44) ||
                   I(P,x+56)!=I(current.P,y+56) ||
                   (long)I(P,x+48)*I(current.P,y+52)!=(long)I(current.P,y+48)*I(P,x+52)) return false;
            }
            return true;
        }
        public byte[] Encode() {
            Require(AllPhysical(),"Refusing to save a non-physical layout.");
            using(var buffer=new MemoryStream())
            using(var writer=new BinaryWriter(buffer,Utf8)) {
                writer.Write(0x4D545401);
                writer.Write(N); writer.Write(K);
                writer.Write(P); writer.Write(M);
                foreach(var e in Ends) { writer.Write(e.Adapter); writer.Write(e.Monitor); }
                writer.Flush();
                byte[] data=buffer.ToArray();
                using(var sha=SHA256.Create()) return data.Concat(sha.ComputeHash(data)).ToArray();
            }
        }
        public static bool Internal(int tech) { return tech==Int32.MinValue || tech==6 || tech==11 || tech==13; }
        public static Layout Decode(byte[] data,Layout all,bool panelOnly=false) {
            int length=data.Length-32;
            Require(length>=12 && length<4194304,"Bad snapshot length.");
            using(var sha=SHA256.Create())
                Require(sha.ComputeHash(data,0,length).SequenceEqual(data.Skip(length)),"Snapshot checksum mismatch.");
            using(var r=new BinaryReader(new MemoryStream(data,0,length),Utf8)) {
                Require(r.ReadInt32()==0x4D545401,"Bad snapshot format.");
                int n=r.ReadInt32(),k=r.ReadInt32();
                Require(n>0 && n<=MaxCount && k>0 && k<=MaxCount,"Bad snapshot counts.");
                byte[] p=r.ReadBytes(n*PathBytes),m=r.ReadBytes(k*ModeBytes);
                Require(p.Length==n*PathBytes && m.Length==k*ModeBytes,"Snapshot incomplete.");
                string[] adapters=new string[n],monitors=new string[n];
                for(int i=0;i<n;i++) { adapters[i]=r.ReadString(); monitors[i]=r.ReadString(); }
                Require(r.BaseStream.Position==length,"Unexpected snapshot data.");
                // Rebind by the original PnP target; source IDs and LUIDs may be reassigned.
                var used=new HashSet<string>(Same);
                var sources=new Dictionary<string,int>(Same);
                var indices=Enumerable.Range(0,n).Where(i=>!panelOnly || Internal(I(p,i*PathBytes+36))).ToArray();
                if(panelOnly) Require(indices.Length==1,"No unique saved internal panel.");
                foreach(int i in indices) {
                    int x=i*PathBytes, sid=I(p,x+8);
                    string adapter=adapters[i], monitor=monitors[i],key=adapter+"#"+sid;
                    int mapped;
                    bool clone=sources.TryGetValue(key,out mapped);
                    var candidates=all.Ends.Where(a=>a.Physical && a.Available &&
                        Same.Equals(a.Adapter,adapter) && Same.Equals(a.Monitor,monitor) &&
                        (!panelOnly||Internal(I(all.P,a.X+36))));
                    var e=candidates.Where(a=>clone ? I(all.P,a.X+8)==mapped : !used.Contains(adapter+"#"+I(all.P,a.X+8)))
                        .OrderByDescending(a=>I(all.P,a.X+8)==sid).ThenByDescending(a=>a.Active).FirstOrDefault();
                    Require(e!=null,"Saved physical output is unavailable: "+monitor);
                    mapped=I(all.P,e.X+8); used.Add(adapter+"#"+mapped); sources[key]=mapped;
                    foreach(int offset in new[]{0,20}) {
                        int mi=I(p,x+offset+12);
                        Require(mi>=0 && mi<k && I(m,mi*ModeBytes)==(offset==0?1:2),"Invalid saved mode.");
                        Array.Copy(all.P,e.X+offset,p,x+offset,12);
                        Array.Copy(p,x+offset,m,mi*ModeBytes+8,8);
                        W(m,mi*ModeBytes+4,I(p,x+offset+8));
                    }
                    if(panelOnly) {
                        byte[] single=new byte[PathBytes], pair=new byte[2*ModeBytes];
                        Array.Copy(p,x,single,0,PathBytes);
                        Array.Copy(m,I(single,12)*ModeBytes,pair,0,ModeBytes);
                        Array.Copy(m,I(single,32)*ModeBytes,pair,ModeBytes,ModeBytes);
                        W(single,12,0); W(single,32,1); W(pair,28,0); W(pair,32,0);
                        p=single; m=pair;
                    }
                }
                var layout=new Layout(p,m,true);
                Require(layout.AllPhysical(),"Restore path no longer describes physical outputs.");
                return layout;
            }
        }
        public void Save(byte[] data) {
            string temp=Snapshot+"."+Guid.NewGuid().ToString("N")+".tmp";
            try {
                using(var f=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None)) {
                    f.Write(data,0,data.Length);
                    f.Flush(true);
                }
                File.Move(temp,Snapshot);
            } finally { if(File.Exists(temp)) File.Delete(temp); }
        }
    }

    static void NoForeign(Layout current) {
        Require(current.Ends.All(e=>e.Physical||e.Mtt),"An unrelated display is active. Leaving the desktop unchanged.");
        Require(current.Ends.Count(e=>e.Mtt)<=1,"Multiple active MTT monitors.");
    }
    static Layout ReadBack(Func<Layout,bool> ready) {
        Exception last=null;
        for(int i=0;i<18;i++) {
            Thread.Sleep(200);
            try {
                var active=Layout.Read(ActivePaths);
                if(ready(active)) return active;
                last=new InvalidOperationException("Unexpected mode: "+active.Summary());
            } catch(Exception e) { last=e; }
        }
        throw new InvalidOperationException("Display verification failed.",last);
    }
    static Layout ReadActiveForRestore() {
        try { return Layout.Read(ActivePaths); }
        catch {
            var all=Layout.Read(AllPaths);
            if(all.Ends.Any(e=>e.Active)) throw;
            return new Layout(new byte[0],new byte[0],true);
        }
    }
    static Layout ApplyPhysical(Layout wanted) {
        var current=ReadActiveForRestore();
        NoForeign(current);
        Require(current.Ends.All(e=>e.Mtt || wanted.Ends.Any(o=>o.Matches(e))),
            "A new physical display is active. Refusing to disable it.");
        if(!wanted.Equivalent(current)) {
            Check(wanted.Submit(true),"Validate physical layout");
            Check(wanted.Submit(false),"Restore physical layout");
        }
        ReadBack(wanted.Equivalent);
        Thread.Sleep(650);
        current=Layout.Read(ActivePaths);
        Require(wanted.Equivalent(current),"Physical timing or layout changed before confirmation.");
        return current;
    }
    static void Restore() {
        if(!File.Exists(Snapshot)) {
            var current=ReadActiveForRestore();
            Require(current.AllPhysical(),"No owned snapshot. Refusing to guess a display.");
            WallpaperLink.Resume(Dir,Log);
            return;
        }
        var data=File.ReadAllBytes(Snapshot);
        for(int i=0;i<3;i++) {
            Layout restored;
            try {
                var original=Layout.Decode(data,Layout.Read(AllPaths));
                restored=ApplyPhysical(original);
            } catch(Exception ex) { Log("restore retry "+ex.Message); Thread.Sleep(300); continue; }
            WallpaperLink.Resume(Dir,Log);
            Log("plug False"); Log("restored "+restored.Summary());
            File.Delete(Snapshot);
            return;
        }
        // Never select the database topology: it may itself contain virtual or new targets.
        var live=ReadActiveForRestore();
        NoForeign(live);
        if(!live.AllPhysical()) {
            Layout panel=Layout.Decode(data,Layout.Read(AllPaths),true);
            live=ApplyPhysical(panel);
        }
        WallpaperLink.Resume(Dir,Log);
        Log("plug False"); Log("physical emergency (snapshot retained) "+live.Summary());
        throw new InvalidOperationException("Original layout pending; reconnect the original monitors and press F11.");
    }
    static void Switch(Mode mode) {
        Require(!File.Exists(Path.Combine(Dir,"layout.bin")) && !File.Exists(Path.Combine(Dir,"active")),
            "An earlier controller still owns the display layout.");
        var before=Layout.Read(ActivePaths);
        NoForeign(before);
        bool saved=File.Exists(Snapshot);
        if(saved && before.AllPhysical()) {
            Restore();
            before=Layout.Read(ActivePaths);
            saved=false;
        }
        var paths=Layout.Read(AllPaths);
        var mtt=paths.MttPaths()[0];
        if(saved) {
            Require(before.N==1 && before.Ends[0].Matches(mtt),"Current layout is not the managed MTT monitor.");
            if(before.IsOnly(mtt,mode) && before.HasColor(mode)) { Log("settled "+before.Summary()+before.Color()); return; }
        } else Require(before.AllPhysical(),"Restore physical screens before switching.");
        var target=paths.Plan(mode);
        if(!saved) {
            var data=before.Encode();
            var recovery=Layout.Decode(data,paths);
            Check(recovery.Submit(true),"Preflight restore");
            Require(before.Equivalent(Layout.Read(ActivePaths)),"Physical layout changed during preflight.");
            Log("original "+before.Summary());
            before.Save(data);
        }
        try {
            // Exactly one apply for activation: no intermediate extended desktop or lower resolution.
            if(!before.IsOnly(mtt,mode)) Check(target.Submit(false),"Activate MTT "+mode);
            var active=ReadBack(l=>l.IsOnly(mtt,mode));
            active.SetMttHdr(mtt,mode);
            ReadBack(l=>l.IsOnly(mtt,mode) && l.HasColor(mode));
            Thread.Sleep(350);
            active=Layout.Read(ActivePaths);
            Require(active.IsOnly(mtt,mode) && active.HasColor(mode),"MTT mode changed during activation.");
            WallpaperLink.Pause(Dir,Log);
            Log("plug True");
            Log("virtual "+active.Summary());
            Log("settled "+active.Summary()+active.Color());
        } catch(Exception error) {
            Log("activation failed "+error.Message);
            Restore();
            throw;
        }
    }
    static void Serialized(Mode mode) {
        using(var gate=new Mutex(false,GateName)) {
            try { Require(gate.WaitOne(20000),"Display operation is busy."); }
            catch(AbandonedMutexException) {}
            try {
                Log(mode==null?"F11":"F10 "+mode);
                if(mode==null) Restore(); else Switch(mode);
            } finally { gate.ReleaseMutex(); }
        }
    }
    static bool Act(Mode mode) {
        try { Serialized(mode); return true; }
        catch(Exception ex) { Log(ex.ToString()); System.Media.SystemSounds.Hand.Play(); return false; }
    }

    const string Prefix=@"Local\MatchDisplay.MTT.v4.";
    static readonly Dictionary<string,Mode> Activations=new Dictionary<string,Mode>{
        {"trial",FourK},{"trial120",Wide},{"trialhdr",FourKHDR},{"trial120hdr",WideHDR},
        {"trialipad",IPad11},{"trialipad43",IPad43},
        {"off",FourK},{"off120",Wide},{"offhdr",FourKHDR},{"off120hdr",WideHDR}
    };
    static readonly string[] Commands=new[]{"quit","on","confirm"}.Concat(Activations.Keys).ToArray();
    static readonly Dictionary<string,EventWaitHandle> Events=new Dictionary<string,EventWaitHandle>();
    static EventWaitHandle ready,trial;
    static Process guard;
    static EventWaitHandle cancel,displayLease;
    static Mode trialMode;
    static string EventName(string command) {
        return command=="off"?OffEvent:command=="on"?OnEvent:command=="off120"?MttEvent:Prefix+"cmd."+command;
    }
    static bool Flag(string name) {
        try { using(var ev=EventWaitHandle.OpenExisting(Prefix+name)) return ev.WaitOne(0); }
        catch(WaitHandleCannotBeOpenedException) { return false; }
    }
    static Process Launch(string args) {
        return Process.Start(new ProcessStartInfo(Application.ExecutablePath,args) {
            UseShellExecute=true, WindowStyle=ProcessWindowStyle.Hidden
        });
    }
    static EventWaitHandle AcquireDisplayLease(string name) {
        bool first;
        var handle=new EventWaitHandle(false,EventResetMode.ManualReset,name,out first);
        if(first) return handle;
        handle.Dispose();
        throw new InvalidOperationException("Another MatchDesk virtual display operation is active.");
    }
    static void ArmGuard(bool timed) {
        if(guard!=null && !guard.HasExited) return;
        DisarmGuard();
        string token=Guid.NewGuid().ToString("N");
        string key=Prefix+token;
        using(var up=new EventWaitHandle(false,EventResetMode.ManualReset,key+".ready"))
        using(var current=Process.GetCurrentProcess()) {
            cancel=new EventWaitHandle(false,EventResetMode.ManualReset,key+".stop");
            if(timed) trial.Set(); else trial.Reset();
            try {
                displayLease=AcquireDisplayLease(DisplayLease);
                guard=Launch("__guard "+current.Id+" "+current.StartTime.ToUniversalTime().Ticks+" "+token);
                Require(up.WaitOne(5000),"Watchdog did not start; display unchanged.");
            } catch { DisarmGuard(); throw; }
        }
    }
    static void DisarmGuard() {
        if(cancel!=null) { cancel.Set(); cancel.Dispose(); cancel=null; }
        if(guard!=null) { guard.Dispose(); guard=null; }
        if(displayLease!=null) { displayLease.Dispose(); displayLease=null; }
        trialMode=null;
        trial.Reset();
    }
    static int Guard(string[] args) {
        Guid token;
        if(args.Length!=4 || !Guid.TryParseExact(args[3],"N",out token)) return 2;
        string key=Prefix+args[3];
        using(var owner=Process.GetProcessById(int.Parse(args[1])))
        using(var lease=EventWaitHandle.OpenExisting(DisplayLease))
        using(var stop=EventWaitHandle.OpenExisting(key+".stop"))
        using(var pending=EventWaitHandle.OpenExisting(Prefix+"trial")) {
            Require(owner.StartTime.ToUniversalTime().Ticks==long.Parse(args[2]) &&
                Same.Equals(owner.MainModule.FileName,Application.ExecutablePath),"Invalid watchdog owner.");
            using(var up=EventWaitHandle.OpenExisting(key+".ready")) up.Set();
            bool timed=pending.WaitOne(0);
            var clock=Stopwatch.StartNew();
            while(!stop.WaitOne(180)) {
                bool expired=timed && clock.Elapsed.TotalSeconds>=30 && pending.WaitOne(0);
                if(!owner.HasExited && !expired) continue;
                if(stop.WaitOne(0)) return 0;
                Log(expired?"trial expired":"controller exited; recovering");
                if(File.Exists(Snapshot)) Act(null);
                pending.Reset();
                return 0;
            }
            return 0;
        }
    }
    static void HandleCommand(string command) {
        if(command=="quit" || command=="on") {
            foreach(var ev in Events.Values) ev.Reset();
            if((File.Exists(Snapshot) || command=="on") && !Act(null)) {
                Log("restore incomplete; retaining recovery hotkey");
                return;
            }
            DisarmGuard();
            if(command=="quit") {
                if(HotkeyTask.Installed) {
                    try { HotkeyTask.Remove(); }
                    catch(Exception e) { Log("hotkey task removal failed: "+e.Message); return; }
                }
                ready.Reset(); Application.ExitThread();
            }
            return;
        }
        if(command=="confirm") {
            if(trialMode==null || !trial.WaitOne(0) || !File.Exists(Snapshot)) return;
            try {
                var active=Layout.Read(ActivePaths);
                Require(guard!=null && !guard.HasExited && active.N==1 &&
                    active.IsOnly(active.Ends[0],trialMode) && active.HasColor(trialMode),
                    "Trial mode changed; leaving automatic recovery armed.");
                trial.Reset(); trialMode=null;
                Log("trial confirmed");
            } catch(Exception e) { Log("confirmation refused "+e.Message); }
            return;
        }
        if(trial.WaitOne(0)) { Log("trial pending; confirm or restore first"); return; }
        bool timed=command.StartsWith("trial",StringComparison.Ordinal);
        if(timed && File.Exists(Snapshot)) { Log("trial refused: restore first"); return; }
        Mode mode;
        if(!Activations.TryGetValue(command,out mode)) return;
        try {
            if(!File.Exists(Snapshot)) DisarmGuard();
            ArmGuard(timed);
            if(timed) Log("trial 30s "+command);
            bool switched=Act(mode);
            if(timed && switched) trialMode=mode;
            if(!File.Exists(Snapshot)) DisarmGuard();
        } catch(Exception e) { Log("command failed "+e); }
    }
    protected override void WndProc(ref Message m) {
        if(m.Msg==0x312) {
            if(m.WParam.ToInt32()==11) HandleCommand("on");
            else if(m.WParam.ToInt32()==10) HandleCommand("off");
            return;
        }
        base.WndProc(ref m);
    }
    void Run() {
        CreateHandle(new CreateParams{Caption="MatchDisplay",Parent=new IntPtr(-3)});
        try {
            foreach(int i in new[]{11,10})
                if(!RegisterHotKey(Handle,i,0x4003,111+i)) Check(Marshal.GetLastWin32Error(),"Register hotkey");
            foreach(string command in Commands)
                Events[command]=new EventWaitHandle(false,EventResetMode.AutoReset,EventName(command));
            using(var profiles=new EventWaitHandle(true,EventResetMode.ManualReset,Prefix+"ipadProfiles"))
            using(var timer=new System.Windows.Forms.Timer()) {
                timer.Interval=180;
                timer.Tick+=delegate {
                    foreach(var pair in Events) if(pair.Value.WaitOne(0)) { HandleCommand(pair.Key); return; }
                    // No idle, input or remote-disconnect timeout after explicit activation/confirmation.
                    if(guard!=null && guard.HasExited) {
                        if(File.Exists(Snapshot) && guard.ExitCode!=0) Act(null);
                        DisarmGuard();
                    } else if(guard!=null && !File.Exists(Snapshot)) {
                        // Confirm a separate rescue actually restored physical outputs.
                        // A missing or unreadable snapshot alone must not disarm recovery.
                        try {
                            if(Layout.Read(ActivePaths).AllPhysical()) DisarmGuard();
                        } catch(Exception e) { Debug.WriteLine(e.Message); }
                    }
                };
                Log("ready v4 MTT Ctrl+Alt+F10/F11");
                timer.Start(); ready.Set();
                Application.Run();
            }
        } finally {
            ready.Reset();
            UnregisterHotKey(Handle,10); UnregisterHotKey(Handle,11);
            DestroyHandle();
            if(guard!=null && File.Exists(Snapshot)) Act(null);
            DisarmGuard();
            foreach(var ev in Events.Values) ev.Dispose();
        }
    }
    static int Send(string command) {
        if(!Flag("ready")) {
            Mutex existing;
            if(Mutex.TryOpenExisting(MutexName,out existing)) { existing.Dispose(); return 3; }
            if(command=="quit" || command=="confirm") return 4;
            if(command=="on") return Act(null)?0:1;
            using(var host=Launch("session")) {
                for(int i=0;i<100 && !Flag("ready") && !host.HasExited;i++) Thread.Sleep(50);
                if(!Flag("ready")) return 3;
            }
        }
        if(command=="confirm" && !Flag("trial")) return 4;
        if((command=="trialipad" || command=="trialipad43") && !Flag("ipadProfiles")) return 3;
        if(command.StartsWith("trial",StringComparison.Ordinal) && File.Exists(Snapshot)) return 4;
        if((command.StartsWith("off",StringComparison.Ordinal)||command.StartsWith("trial",StringComparison.Ordinal)) && Flag("trial")) return 4;
        using(var ev=EventWaitHandle.OpenExisting(EventName(command))) ev.Set();
        return 0;
    }
    static bool IsCheck(string command) {
        return command=="check" || command=="check120" || command=="checkipad" || command=="checkipad43";
    }
    static void CheckMode(StringBuilder report,Layout all,Mode mode,string label,bool required) {
        try { report.AppendLine(label+" validated modes="+all.Plan(mode).K); }
        catch(Exception e) {
            if(required) throw;
            report.AppendLine(label+" unavailable: "+e.Message);
        }
    }
    static int Inspect(string[] args) {
        try {
            var current=Layout.Read(ActivePaths);
            var sb=new StringBuilder();
            sb.AppendLine("mttController="+Flag("ready")+" trial="+Flag("trial")+" active="+(current.N==1 && current.Ends[0].Mtt)+" managed="+ManagedDisplay());
            sb.AppendLine(current.Summary()+current.Color());
            sb.AppendLine("snapshot="+File.Exists(Snapshot));
            bool ipadProfiles=!Flag("ready") || Flag("ipadProfiles");
            bool hasMtt=current.Ends.Any(e=>e.Mtt);
            bool foreign=current.Ends.Any(e=>!e.Physical && !e.Mtt) || (hasMtt && current.N!=1);
            sb.AppendLine("ipadProfiles="+ipadProfiles+" installed="+(hasMtt||InstalledDisplay())+" foreign="+foreign);
            if(IsCheck(args[0])) {
                var all=Layout.Read(AllPaths);
                NoForeign(current);
                byte[] data;
                if(current.AllPhysical()) data=current.Encode();
                else {
                    Require(File.Exists(Snapshot),"No original physical layout to validate.");
                    data=File.ReadAllBytes(Snapshot);
                }
                var restored=Layout.Decode(data,all);
                if(current.AllPhysical()) Require(restored.Equivalent(current),"Restore round trip failed.");
                Check(restored.Submit(true),"Validate physical restore");
                sb.AppendLine("physical restore: validated");
                if(restored.Ends.Any(e=>Layout.Internal(I(restored.P,e.X+36)))) {
                    var emergency=Layout.Decode(data,all,true);
                    Check(emergency.Submit(true),"Validate internal panel emergency restore");
                    sb.AppendLine("internal only: validated "+emergency.Summary());
                }
                var requested=all.Plan(FourK);
                sb.AppendLine("4K60 validated modes="+requested.K);
                bool ipad=args[0]=="checkipad" || args[0]=="checkipad43";
                Require(!ipad || ipadProfiles,"Restore and quit the older controller before testing iPad profiles.");
                CheckMode(sb,all,Wide,"1600p120",args[0]=="check120");
                CheckMode(sb,all,IPad11,"iPad11",args[0]=="checkipad");
                CheckMode(sb,all,IPad43,"iPad43",args[0]=="checkipad43");
            }
            if(args[0]=="dump") {
                var paths=Layout.Read(AllPaths);
                sb.Append(paths.Dump());
                try { sb.AppendLine("MTT candidate paths="+paths.MttPaths().Length); }
                catch(Exception e) { sb.AppendLine("MTT: "+e.Message); }
            }
            if(args.Length==2) {
                using(var stream=new FileStream(args[1],FileMode.CreateNew,FileAccess.Write))
                using(var writer=new StreamWriter(stream,Utf8)) writer.Write(sb.ToString());
            } else Console.Write(sb.ToString());
            return 0;
        } catch(Exception ex) { Console.Error.WriteLine(ex.Message); return 1; }
    }
    [STAThread] static int Main(string[] args) {
        string cmd=args.Length==0?"start":args[0].ToLowerInvariant();
        if(cmd=="status" || cmd=="dump" || cmd=="watch" || IsCheck(cmd)) {
            Console.SetOut(new StreamWriter(Console.OpenStandardOutput(),Utf8){ AutoFlush=true });
        }
        if(cmd=="watch") {
            int seconds=30;
            if(args.Length>2 || (args.Length==2 && !int.TryParse(args[1],out seconds)) || seconds<1 || seconds>3600) return 2;
            for(int i=0;i<seconds;i++) {
                Console.WriteLine(DateTime.Now.ToString("s"));
                Inspect(new[]{"status"});
                if(i+1<seconds) Thread.Sleep(1000);
            }
            return 0;
        }
        if(cmd=="status" || cmd=="dump" || IsCheck(cmd)) {
            if(args.Length>2) return 2;
            args[0]=cmd;
            return Inspect(args);
        }
        try {
            if(cmd=="__guard") return Guard(args);
            if(args.Length>1 || (cmd!="start" && cmd!="rescue" && cmd!="session" &&
                cmd!="resident" && cmd!="unpin" && !Commands.Contains(cmd))) return 2;
            Directory.CreateDirectory(Dir);
            if(cmd=="rescue") {
                Require(!File.Exists(Path.Combine(Dir,"active")),"A legacy controller owns the desktop.");
                return Act(null)?0:1;
            }
            if(cmd=="unpin") {
                if(!HotkeyTask.Installed || Flag("ready") || File.Exists(Snapshot)) return 4;
                HotkeyTask.Remove();
                return 0;
            }
            if(cmd=="start" && HotkeyTask.Installed) {
                if(Flag("ready")) return 0;
                HotkeyTask.Start();
                Log("requested hotkeys through the interactive logon task");
                return 0;
            }
            if(cmd!="start" && cmd!="session" && cmd!="resident") return Send(cmd);
            bool first;
            using(var single=new Mutex(false,MutexName,out first)) {
                if(!first) return Flag("ready")?0:3;
                using(ready=new EventWaitHandle(false,EventResetMode.ManualReset,Prefix+"ready"))
                using(trial=new EventWaitHandle(false,EventResetMode.ManualReset,Prefix+"trial")) {
                    ready.Reset(); trial.Reset();
                    if(File.Exists(Snapshot)) Act(null);
                    else WallpaperLink.Resume(Dir,Log);
                    new MatchDisplay().Run();
                }
            }
            return 0;
        } catch(Exception e) { Log(e.ToString()); Console.Error.WriteLine(e.Message); return 1; }
    }
}
