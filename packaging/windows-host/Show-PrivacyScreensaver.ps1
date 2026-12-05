#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateRange(1, 14400)]
    [int]$DurationSeconds = 1800,
    [switch]$Check,
    [switch]$ShowErrors
)

$ErrorActionPreference = 'Stop'
$source = @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

public static class MatchDeskPrivacyScreensaver
{
    private const uint ExcludeFromCapture = 0x11;
    private const uint LayeredUseAlpha = 0x02;
    private const int WindowClose = 0x0010;
    private const int DisplayChange = 0x007E;
    private const int RawInput = 0x00FF;
    private const uint ReadRawInput = 0x10000003;
    private const uint KeyboardInput = 1;
    private const ushort KeyReleased = 1;
    private const uint ReceiveBackgroundInput = 0x00000100;

    [StructLayout(LayoutKind.Sequential)]
    private struct RawInputDevice
    {
        public ushort UsagePage;
        public ushort Usage;
        public uint Flags;
        public IntPtr Target;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct RawInputHeader
    {
        public uint Type;
        public uint Size;
        public IntPtr Device;
        public IntPtr WParam;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct RawKeyboardInput
    {
        public RawInputHeader Header;
        public ushort MakeCode;
        public ushort Flags;
        public ushort Reserved;
        public ushort VirtualKey;
        public uint Message;
        public uint ExtraInformation;
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SetLayeredWindowAttributes(IntPtr window, uint colorKey, byte alpha, uint flags);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SetWindowDisplayAffinity(IntPtr window, uint affinity);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool GetWindowDisplayAffinity(IntPtr window, out uint affinity);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RegisterRawInputDevices(RawInputDevice[] devices, uint count, uint size);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint GetRawInputData(IntPtr input, uint command, out RawKeyboardInput keyboard, ref uint size, uint headerSize);

    public static void Run(int durationSeconds)
    {
        using (var session = new Mutex(false, @"Local\MatchDeskPrivacyScreensaver"))
        {
            try
            {
                if (!session.WaitOne(0))
                    throw new InvalidOperationException("The privacy screensaver is already running in this session.");
            }
            catch (AbandonedMutexException)
            {
                // The previous process exited and Windows has already removed its windows.
            }

            try { ShowOverlays(durationSeconds); }
            finally { session.ReleaseMutex(); }
        }
    }

    private static void ShowOverlays(int durationSeconds)
    {
        if (Environment.OSVersion.Version.Build < 19041)
            throw new PlatformNotSupportedException("The privacy screensaver requires Windows 10 version 2004 or newer.");

        // Match the monitor rectangles to window coordinates on mixed-DPI desktops.
        var previousDpi = SetThreadDpiAwarenessContext(new IntPtr(-4)); // PER_MONITOR_AWARE_V2
        if (previousDpi == IntPtr.Zero)
            throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not enable per-monitor DPI awareness.");

        var overlays = new List<Overlay>();
        bool stop = false;
        Action exit = delegate { stop = true; Application.ExitThread(); };
        try
        {
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.ThrowException);
            foreach (Screen screen in Screen.AllScreens)
            {
                var overlay = new Overlay(screen.Bounds, exit);
                overlays.Add(overlay);
                overlay.ExcludeFromCaptureBeforeShowing();
            }
            if (overlays.Count == 0)
                throw new InvalidOperationException("No desktop monitors were found.");

            // Receive local keyboard Raw Input without taking focus from the remote desktop.
            var keyboard = new RawInputDevice { UsagePage = 1, Usage = 6, Flags = ReceiveBackgroundInput, Target = overlays[0].Handle };
            if (!RegisterRawInputDevices(new[] { keyboard }, 1, (uint)Marshal.SizeOf(typeof(RawInputDevice))))
                throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not register the Escape key exit.");

            using (var timeout = new System.Windows.Forms.Timer { Interval = checked(durationSeconds * 1000) })
            {
                timeout.Tick += (sender, args) => exit();
                foreach (Overlay overlay in overlays)
                {
                    if (stop) break;
                    overlay.Show();
                }
                if (!stop)
                {
                    timeout.Start();
                    Application.Run();
                }
            }
        }
        finally
        {
            foreach (Overlay overlay in overlays) overlay.Dispose();
            SetThreadDpiAwarenessContext(previousDpi);
        }
    }

    private static bool IsEscapePress(IntPtr input)
    {
        uint size = (uint)Marshal.SizeOf(typeof(RawKeyboardInput));
        uint headerSize = (uint)Marshal.SizeOf(typeof(RawInputHeader));
        RawKeyboardInput keyboard;
        uint read = GetRawInputData(input, ReadRawInput, out keyboard, ref size, headerSize);
        return read != uint.MaxValue && read >= headerSize + 16 && keyboard.Header.Type == KeyboardInput
            && keyboard.Header.Device != IntPtr.Zero && keyboard.VirtualKey == (ushort)Keys.Escape
            && (keyboard.Flags & KeyReleased) == 0;
    }

    private sealed class Overlay : Form
    {
        private const int ClickThrough = 0x00000020;
        private const int ToolWindow = 0x00000080;
        private const int LayeredWindow = 0x00080000;
        private const int NoActivate = 0x08000000;
        private readonly Action exit;

        internal Overlay(Rectangle bounds, Action exit)
        {
            this.exit = exit;
            AutoScaleMode = AutoScaleMode.None;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            BackColor = Color.Black;
            TopMost = true;
            Bounds = bounds;
        }

        internal void ExcludeFromCaptureBeforeShowing()
        {
            var window = Handle;
            if (!SetLayeredWindowAttributes(window, 0, 255, LayeredUseAlpha))
                throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not set up a click-through overlay.");
            if (!SetWindowDisplayAffinity(window, ExcludeFromCapture))
                throw new Win32Exception(Marshal.GetLastWin32Error(), "Windows could not exclude the overlay from capture.");
            uint affinity;
            if (!GetWindowDisplayAffinity(window, out affinity) || affinity != ExcludeFromCapture)
                throw new InvalidOperationException("Windows did not confirm the overlay's capture exclusion.");
        }

        protected override bool ShowWithoutActivation { get { return true; } }

        protected override CreateParams CreateParams
        {
            get
            {
                var parameters = base.CreateParams;
                parameters.ExStyle |= ClickThrough | ToolWindow | LayeredWindow | NoActivate;
                return parameters;
            }
        }

        protected override void WndProc(ref Message message)
        {
            if (message.Msg == WindowClose || message.Msg == DisplayChange ||
                (message.Msg == RawInput && IsEscapePress(message.LParam)))
                exit();
            base.WndProc(ref message);
        }
    }
}
'@

try {
    if (-not ('MatchDeskPrivacyScreensaver' -as [type])) {
        Add-Type -TypeDefinition $source -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    if (-not $Check) { [MatchDeskPrivacyScreensaver]::Run($DurationSeconds) }
} catch {
    if ($ShowErrors) {
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($_.Exception.GetBaseException().Message, 'MatchDesk Privacy Screensaver')
    }
    throw
}
