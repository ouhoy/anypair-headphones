using System.Drawing;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace SpacePro;

/// The icon in the taskbar's notification area. WinUI has none of its own, so this is the Win32 one,
/// with its clicks delivered to the panel's window.
sealed class Tray : IDisposable
{
    const uint Clicked = 0x8001; // WM_APP + 1
    const uint SettingChange = 0x001A;
    const int LeftButtonUp = 0x0202, RightButtonUp = 0x0205;
    const int Add = 0, Modify = 1, Delete = 2;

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
            Tip = tip,
        };
        proc = Message;
        SetWindowSubclass(window, proc, 1, 0);
        Show(Add);
    }

    public void Dispose()
    {
        Shell_NotifyIcon(Delete, ref data);
        DestroyIcon(data.Icon);
    }

    void Show(int how)
    {
        var old = data.Icon;
        data.Icon = Draw();
        Shell_NotifyIcon(how, ref data);
        if (old != 0) DestroyIcon(old);
    }

    IntPtr Message(IntPtr window, uint message, IntPtr wParam, IntPtr lParam, IntPtr id, IntPtr reference)
    {
        if (message == Clicked && (int)lParam is LeftButtonUp or RightButtonUp) clicked();
        else if (message == taskbarCreated) Show(Add); // Explorer restarted and forgot the icon
        else if (message == SettingChange && lParam != 0 && Marshal.PtrToStringUni(lParam) == "ImmersiveColorSet") Show(Modify);
        return DefSubclassProc(window, message, wParam, lParam);
    }

    /// The system's headphone glyph, white on a dark taskbar and black on a light one.
    static IntPtr Draw()
    {
        bool light = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "SystemUsesLightTheme", 0) is 1;
        int size = GetSystemMetrics(49); // small icon width
        using var bitmap = new Bitmap(size, size);
        using var graphics = Graphics.FromImage(bitmap);
        graphics.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        var font = new Font("Segoe Fluent Icons", size, GraphicsUnit.Pixel);
        if (font.Name != "Segoe Fluent Icons") font = new Font("Segoe MDL2 Assets", size, GraphicsUnit.Pixel); // Windows 10
        using var format = new StringFormat(StringFormat.GenericTypographic) { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center };
        // Drawn from the centre point: given a box to fit in, GDI+ drops the glyph entirely at some sizes.
        graphics.DrawString("\uE7F6", font, light ? Brushes.Black : Brushes.White, size / 2f, size / 2f, format);
        font.Dispose();
        return bitmap.GetHicon();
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
    [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr icon);
}
