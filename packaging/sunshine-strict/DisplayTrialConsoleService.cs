using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Principal;
using System.ServiceProcess;
using System.Text;
using System.Threading;

internal sealed class DisplayTrialConsoleService : ServiceBase
{
    private readonly string work;

    public DisplayTrialConsoleService(string workDirectory)
    {
        ServiceName = "MatchDeskDisplayTrialConsole";
        work = workDirectory;
    }

    public static void Main(string[] args)
    {
        if (args.Length == 2 && args[0] == "--console-child")
        {
            InspectConsole(args[1]);
            return;
        }

        if (args.Length != 1)
            throw new ArgumentException("Expected a disposable CI workspace.");
        ServiceBase.Run(new DisplayTrialConsoleService(args[0]));
    }

    protected override void OnStart(string[] args)
    {
        ThreadPool.QueueUserWorkItem(delegate
        {
            try
            {
                StartConsoleChild(work);
            }
            catch (Exception error)
            {
                WriteResult(work, "launcher-error", "", "", error.Message);
            }
        });
    }

    private static void StartConsoleChild(string directory)
    {
        uint session = WTSGetActiveConsoleSessionId();
        if (session == UInt32.MaxValue)
        {
            WriteResult(directory, "unavailable", "", "", "Windows reports no active physical console session.");
            return;
        }

        IntPtr processToken = IntPtr.Zero;
        IntPtr consoleToken = IntPtr.Zero;
        ProcessInformation child = new ProcessInformation();
        try
        {
            if (!OpenProcessToken(GetCurrentProcess(), 2, out processToken) ||
                !DuplicateTokenEx(processToken, 0x02000000, IntPtr.Zero, 2, 1, out consoleToken) ||
                !SetTokenInformation(consoleToken, 12, ref session, sizeof(uint)))
            {
                WriteResult(directory, "unavailable", session.ToString(), "",
                    "Cannot create a LocalSystem token for the active console. Win32 " + Marshal.GetLastWin32Error());
                return;
            }

            string executable = Assembly.GetExecutingAssembly().Location;
            StringBuilder command = new StringBuilder(Quote(executable) + " --console-child " + Quote(directory));
            StartupInformation startup = new StartupInformation();
            startup.cb = Marshal.SizeOf(typeof(StartupInformation));
            startup.desktop = "winsta0\\default";
            if (!CreateProcessAsUser(consoleToken, executable, command, IntPtr.Zero, IntPtr.Zero, false,
                    0x08000000, IntPtr.Zero, directory, ref startup, out child))
            {
                WriteResult(directory, "unavailable", session.ToString(), "",
                    "Cannot start a LocalSystem process on the active console. Win32 " + Marshal.GetLastWin32Error());
                return;
            }

            if (WaitForSingleObject(child.process, 30000) != 0)
            {
                TerminateProcess(child.process, 1);
                WriteResult(directory, "launcher-error", session.ToString(), "", "LocalSystem console child timed out.");
            }
            else if (!File.Exists(Path.Combine(directory, "result.txt")))
            {
                WriteResult(directory, "launcher-error", session.ToString(), "", "LocalSystem console child did not report a result.");
            }
        }
        finally
        {
            if (child.thread != IntPtr.Zero) CloseHandle(child.thread);
            if (child.process != IntPtr.Zero) CloseHandle(child.process);
            if (consoleToken != IntPtr.Zero) CloseHandle(consoleToken);
            if (processToken != IntPtr.Zero) CloseHandle(processToken);
        }
    }

    private static void InspectConsole(string directory)
    {
        uint active = WTSGetActiveConsoleSessionId();
        int session = Process.GetCurrentProcess().SessionId;
        try
        {
            using (WindowsIdentity identity = WindowsIdentity.GetCurrent())
            {
                if (!identity.IsSystem || active == UInt32.MaxValue || session != active)
                {
                    WriteResult(directory, "unavailable", session.ToString(), "",
                        "Process is not LocalSystem in the active physical console.");
                    return;
                }
            }

            string fingerprint = DisplayFingerprint();
            string request = File.ReadAllText(Path.Combine(directory, "request.txt")).Trim();
            if (request == "preflight" || request == "snapshot")
            {
                WriteResult(directory, "ready", session.ToString(), fingerprint, "LocalSystem console and active CCD paths verified.");
                return;
            }
            if (request != "paired")
                throw new ArgumentException("Unknown console inspection.");

            string probe = Path.Combine(directory, "matchdesk-display-probe.exe");
            ProcessStartInfo start = new ProcessStartInfo(probe, "--check-paired-host");
            start.UseShellExecute = false;
            start.CreateNoWindow = true;
            start.RedirectStandardOutput = true;
            start.RedirectStandardError = true;
            start.WorkingDirectory = directory;
            using (Process process = Process.Start(start))
            {
                var stdout = process.StandardOutput.ReadToEndAsync();
                var stderr = process.StandardError.ReadToEndAsync();
                if (!process.WaitForExit(12000))
                {
                    process.Kill();
                    throw new System.TimeoutException("The paired admission probe did not exit.");
                }
                string result = String.Format("Probe exit {0}: {1}{2}", process.ExitCode, stdout.Result, stderr.Result);
                WriteResult(directory, process.ExitCode == 0 ? "permitted" : "not-proven",
                    session.ToString(), fingerprint, result.Trim());
            }
        }
        catch (InvalidOperationException error)
        {
            WriteResult(directory, "unavailable", session.ToString(), "", error.Message);
        }
        catch (Exception error)
        {
            WriteResult(directory, "launcher-error", session.ToString(), "", error.Message);
        }
    }

    // Store the same native active CCD paths and modes before and after the admission check.
    private static string DisplayFingerprint()
    {
        const uint onlyActivePaths = 2;
        const int pathSize = 72;
        const int modeSize = 64;
        uint pathCount, modeCount;
        int result = GetDisplayConfigBufferSizes(onlyActivePaths, out pathCount, out modeCount);
        if (result != 0 || pathCount == 0 || modeCount == 0 || pathCount > 256 || modeCount > 512)
            throw new InvalidOperationException(String.Format("Active CCD sizing failed or yielded no outputs. Win32 {0}, paths {1}, modes {2}.", result, pathCount, modeCount));

        byte[] paths = new byte[(int)pathCount * pathSize];
        byte[] modes = new byte[(int)modeCount * modeSize];
        result = QueryDisplayConfig(onlyActivePaths, ref pathCount, paths, ref modeCount, modes, IntPtr.Zero);
        if (result != 0 || pathCount == 0 || modeCount == 0)
            throw new InvalidOperationException(String.Format("The active console did not expose queryable display paths. Win32 {0}.", result));

        using (MemoryStream configuration = new MemoryStream())
        using (SHA256 sha = SHA256.Create())
        {
            byte[] counts = BitConverter.GetBytes(pathCount);
            configuration.Write(counts, 0, counts.Length);
            configuration.Write(paths, 0, (int)pathCount * pathSize);
            configuration.Write(modes, 0, (int)modeCount * modeSize);
            configuration.Position = 0;
            return BitConverter.ToString(sha.ComputeHash(configuration)).Replace("-", "");
        }
    }

    private static string Quote(string value)
    {
        if (value.IndexOf('"') >= 0)
            throw new ArgumentException("Unexpected quote in CI workspace path.");
        return "\"" + value + "\"";
    }

    private static void WriteResult(string directory, string status, string session, string fingerprint, string detail)
    {
        string target = Path.Combine(directory, "result.txt");
        string temporary = target + ".tmp";
        File.WriteAllLines(temporary, new[] { status, session, fingerprint, detail });
        File.Move(temporary, target);
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct StartupInformation
    {
        public int cb;
        public string reserved, desktop, title;
        public uint x, y, xSize, ySize, xCountChars, yCountChars, fillAttribute, flags;
        public ushort showWindow, reservedBytes;
        public IntPtr reservedPointer, input, output, error;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ProcessInformation
    {
        public IntPtr process, thread;
        public uint processId, threadId;
    }

    [DllImport("kernel32.dll")] private static extern uint WTSGetActiveConsoleSessionId();
    [DllImport("kernel32.dll")] private static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll")] private static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);
    [DllImport("kernel32.dll")] private static extern bool TerminateProcess(IntPtr process, uint exitCode);
    [DllImport("advapi32.dll", SetLastError = true)] private static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
    [DllImport("advapi32.dll", SetLastError = true)] private static extern bool DuplicateTokenEx(IntPtr token, uint access, IntPtr attributes, int level, int kind, out IntPtr duplicate);
    [DllImport("advapi32.dll", SetLastError = true)] private static extern bool SetTokenInformation(IntPtr token, int kind, ref uint session, int size);
    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CreateProcessAsUser(IntPtr token, string application, StringBuilder command, IntPtr processAttributes,
        IntPtr threadAttributes, bool inheritHandles, uint flags, IntPtr environment, string directory,
        ref StartupInformation startup, out ProcessInformation process);
    [DllImport("user32.dll")] private static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
    [DllImport("user32.dll")] private static extern int QueryDisplayConfig(uint flags, ref uint pathCount, [In, Out] byte[] paths,
        ref uint modeCount, [In, Out] byte[] modes, IntPtr topology);
}
