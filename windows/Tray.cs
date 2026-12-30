using System.Runtime.InteropServices;

namespace SpacePro;

/// The icon in the taskbar's notification area. WinUI has none of its own, so this is the Win32 one,
/// with its clicks delivered to the panel's window.
sealed class Tray : IDisposable
{
    const uint Clicked = 0x8001; // WM_APP + 1
    const int LeftButtonUp = 0x0202, RightButtonUp = 0x0205;
    const int Add = 0, Delete = 2;
    const int SmallIconWidth = 49, SmallIconHeight = 50;

    readonly Action clicked;
    readonly SubclassProc proc; // kept so the callback isn't collected
    readonly uint taskbarCreated = RegisterWindowMessage("TaskbarCreated");
    NotifyIconData data;

    public Tray(IntPtr window, string tip, Action clicked)
    {
        this.clicked = clicked;
        data = new()
        {
            Size = Marshal.SizeOf<NotifyIconData>(),
            Window = window,
            Id = 1,
            Flags = 1 | 2 | 4, // message, icon, tip
            CallbackMessage = Clicked,
            // The app's own icon, from inside SpacePro.exe. The build always gives it this number.
            Icon = LoadImage(GetModuleHandle(null), 32512, 1, GetSystemMetrics(SmallIconWidth), GetSystemMetrics(SmallIconHeight), 0),
            Tip = tip,
        };
        proc = Message;
        SetWindowSubclass(window, proc, 1, 0);
        Shell_NotifyIcon(Add, ref data);
    }

    public void Dispose()
    {
        Shell_NotifyIcon(Delete, ref data);
        DestroyIcon(data.Icon);
    }

    IntPtr Message(IntPtr window, uint message, IntPtr wParam, IntPtr lParam, IntPtr id, IntPtr reference)
    {
        if (message == Clicked && (int)lParam is LeftButtonUp or RightButtonUp) clicked();
        else if (message == taskbarCreated) Shell_NotifyIcon(Add, ref data); // Explorer restarted and forgot the icon
        return DefSubclassProc(window, message, wParam, lParam);
    }

    delegate IntPtr SubclassProc(IntPtr window, uint message, IntPtr wParam, IntPtr lParam, IntPtr id, IntPtr reference);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct NotifyIconData
    {
        public int Size;
        public IntPtr Window;
        public int Id;
        public int Flags;
        public uint CallbackMessage;
        public IntPtr Icon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Tip;
        public int State, StateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Info;
        public int Version;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string InfoTitle;
        public int InfoFlags;
        public Guid Item;
        public IntPtr BalloonIcon;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern bool Shell_NotifyIcon(int message, ref NotifyIconData data);
    [DllImport("comctl32.dll")] static extern bool SetWindowSubclass(IntPtr window, SubclassProc proc, nint id, nint reference);
    [DllImport("comctl32.dll")] static extern IntPtr DefSubclassProc(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string name);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);
    [DllImport("user32.dll", EntryPoint = "LoadImageW")] static extern IntPtr LoadImage(IntPtr module, nint name, int type, int width, int height, int flags);
    [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr icon);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandle(string? name);
}
