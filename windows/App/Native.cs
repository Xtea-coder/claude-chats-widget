using System.Runtime.InteropServices;

namespace ClaudeChats;

/// <summary>The functions of Windows that .NET has no wrapper for.</summary>
internal static class Native
{
    [StructLayout(LayoutKind.Sequential)] public record struct Point(int X, int Y);

    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    public struct MonitorInfo
    {
        public int Size;
        /// <summary>The whole screen, and the part of it that the taskbar leaves free.</summary>
        public Rect Screen, Work;
        public int Flags;
    }

    public const int HotKeyMessage = 0x0312, NoRepeat = 0x4000;
    public static readonly nint MessageOnly = -3, Topmost = -1;
    public const int ExtendedStyle = -20, ToolWindow = 0x80;
    public const uint NoActivate = 0x0010;
    public const int NearestMonitor = 2, DarkTitleBar = 20;

    [DllImport("user32", SetLastError = true)] public static extern bool RegisterHotKey(nint window, int id, uint modifiers, uint key);
    [DllImport("user32")] public static extern bool UnregisterHotKey(nint window, int id);
    [DllImport("user32", EntryPoint = "MapVirtualKeyW")] public static extern uint MapVirtualKey(uint code, uint kind);
    [DllImport("user32")] public static extern bool GetCursorPos(out Point point);
    [DllImport("user32")] public static extern nint MonitorFromPoint(Point point, int flags);
    [DllImport("user32", EntryPoint = "GetMonitorInfoW")] public static extern bool GetMonitorInfo(nint monitor, ref MonitorInfo info);
    [DllImport("shcore")] public static extern int GetDpiForMonitor(nint monitor, int kind, out uint x, out uint y);
    [DllImport("user32")] public static extern bool SetWindowPos(nint window, nint after, int x, int y, int width, int height, uint flags);
    [DllImport("user32", EntryPoint = "GetWindowLongPtrW")] public static extern nint GetWindowLongPtr(nint window, int index);
    [DllImport("user32", EntryPoint = "SetWindowLongPtrW")] public static extern nint SetWindowLongPtr(nint window, int index, nint value);
    [DllImport("user32")] public static extern nint GetForegroundWindow();
    [DllImport("user32")] public static extern bool SetForegroundWindow(nint window);
    [DllImport("user32")] public static extern bool AllowSetForegroundWindow(int process);
    [DllImport("user32")] public static extern bool DestroyIcon(nint icon);
    [DllImport("dwmapi")] public static extern int DwmSetWindowAttribute(nint window, int attribute, ref int value, int size);
}
