using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.Win32;

namespace SpacePro;

/// The panel that opens above the taskbar icon and closes when you click anywhere else.
public sealed partial class PanelWindow : Window
{
    readonly Headphones headphones = new();
    readonly Dictionary<Setting, (FrameworkElement Row, ToggleSwitch Switch)> toggles;
    readonly Tray tray;
    readonly IntPtr handle;
    DateTime hidden;

    public PanelWindow()
    {
        InitializeComponent();
        handle = WinRT.Interop.WindowNative.GetWindowHandle(this);
        toggles = new() { [Setting.Game] = (GameRow, Game), [Setting.Movie] = (MovieRow, Movie), [Setting.Spatial] = (SpatialRow, Spatial), [Setting.InEar] = (InEarRow, InEar), [Setting.DualDevice] = (DualDeviceRow, DualDevice) };

        var presenter = (OverlappedPresenter)AppWindow.Presenter;
        presenter.SetBorderAndTitleBar(true, false);
        presenter.IsResizable = presenter.IsMaximizable = presenter.IsMinimizable = false;
        presenter.IsAlwaysOnTop = true;
        AppWindow.IsShownInSwitchers = false;
        AppWindow.Closing += (_, e) => { e.Cancel = true; HidePanel(); };
        Activated += (_, e) => { if (e.WindowActivationState == WindowActivationState.Deactivated) HidePanel(); };

        if (Login.Enabled) Login.Enabled = true; // the app may have been moved since
        OpenAtLogin.IsChecked = Login.Enabled;
        VersionText.Text = $"Version {Update.Current}";
        Report.NavigateUri = AskForIt.NavigateUri = Update.Feedback;
        headphones.Changed += Render;
        Render();
        tray = new Tray(handle, "Anypair Headphones", Toggle);
    }

    public void ShowPanel()
    {
        Fit();
        headphones.Start();
        Activate();
        SetForegroundWindow(handle);
        CheckForUpdate();
    }

    async void CheckForUpdate()
    {
        if (await Update.Check() is not { } version) return;
        UpdateText.Text = $"Version {version} is available";
        UpdateRow.Visibility = Visibility.Visible;
    }

    async void UpdateClicked(object sender, RoutedEventArgs e)
    {
        UpdateButton.IsEnabled = false;
        UpdateButton.Content = "Updating…";
        try
        {
            await Update.Install();
            Quit();
        }
        catch // this version stays, and the new one can be downloaded by hand
        {
            Process.Start(new ProcessStartInfo(Update.Page) { UseShellExecute = true })?.Dispose();
            UpdateButton.IsEnabled = true;
            UpdateButton.Content = "Update";
        }
    }

    void HidePanel()
    {
        if (!AppWindow.IsVisible) return;
        hidden = DateTime.UtcNow;
        AppWindow.Hide();
        headphones.Stop();
    }

    void Toggle()
    {
        if (AppWindow.IsVisible) HidePanel();
        // Clicking the icon while the panel is open closes it first, by taking the focus away. Don't reopen it.
        else if (DateTime.UtcNow - hidden > TimeSpan.FromMilliseconds(300)) ShowPanel();
    }

    /// Sizes the window to its content and puts it in the corner above the taskbar's icons.
    void Fit()
    {
        double scale = GetDpiForWindow(handle) / 96.0;
        double height = Body.ActualHeight > 0 ? Body.ActualHeight : 300;
        // The window is wider than what you see of it: it keeps an invisible border at the sides and bottom.
        GetClientRect(handle, out var client);
        int border = (AppWindow.Size.Width - client.Right) / 2;
        int width = (int)Math.Ceiling(Body.Width * scale) + AppWindow.Size.Width - client.Right;
        int tall = (int)Math.Ceiling(height * scale) + AppWindow.Size.Height - client.Bottom;
        var area = DisplayArea.Primary.WorkArea;
        int gap = (int)(12 * scale) - border;
        AppWindow.MoveAndResize(new(area.X + area.Width - width - gap, area.Y + area.Height - tall - gap, width, tall));
    }

    static void ShowBattery(TextBlock text, FontIcon icon, string side, byte? value)
    {
        text.Visibility = icon.Visibility = Shown(value != null);
        int level = (value ?? 0) & 0x7F;
        bool charging = value > 0x7F;
        text.Text = $"{side}{level}%";
        int tenths = Math.Clamp((int)Math.Round(level / 10.0), 0, 10);
        // Battery0 … Battery10, and BatteryCharging0 … BatteryCharging10
        icon.Glyph = ((char)((charging, tenths) switch { (false, 10) => 0xE83F, (false, _) => 0xE850 + tenths, (true, 10) => 0xEA93, (true, 9) => 0xE83E, _ => 0xE85A + tenths })).ToString();
        AutomationProperties.SetName(icon, charging ? "Charging" : "");
    }

    void Render()
    {
        var (link, values) = (headphones.Link, headphones.Values);
        Switcher.Content = Heading.Text = link == Link.Disconnected ? "Anypair Headphones" : headphones.Shown?.Name ?? "Anypair Headphones";
        Switcher.Visibility = Shown(headphones.Pairs.Count > 1);
        Heading.Visibility = Shown(headphones.Pairs.Count < 2);
        Busy.IsActive = link == Link.Connecting;
        Busy.Visibility = Shown(link == Link.Connecting);

        bool each = values.ContainsKey(Setting.Left);
        EachBattery.Visibility = Shown(each);
        ShowBattery(BatteryText, BatteryIcon, "", each ? null : Level(Setting.Battery));
        ShowBattery(LeftText, LeftIcon, "L ", Level(Setting.Left));
        ShowBattery(RightText, RightIcon, "R ", Level(Setting.Right));
        ShowBattery(CaseText, CaseIcon, "Case ", Level(Setting.ChargingCase));
        byte? Level(Setting setting) => values.TryGetValue(setting, out byte level) && (level > 0 || setting == Setting.Battery) ? level : null;

        bool isApple = headphones.Unsupported is { } other && (other.Contains("AirPods") || other.Contains("Beats"));
        Message.Text = link switch
        {
            Link.Disconnected when isApple => $"{headphones.Unsupported} can't be controlled from Windows.", // it keeps apps away from the connection they use
            Link.Disconnected when headphones.Unsupported != null => $"{headphones.Unsupported} can't be controlled from here yet.",
            Link.Disconnected => "Not connected. Connect your headphones from Bluetooth settings.",
            Link.Silent => "The headphones aren't answering. Close their app on your phone. If that doesn't help, turn the headphones off and on.",
            _ => "",
        };
        Message.Visibility = Shown(Message.Text != "");
        AskForIt.Visibility = Shown(link == Link.Disconnected && headphones.Unsupported != null && !isApple);

        bool hasNoise = values.TryGetValue(Setting.Noise, out byte noise);
        NoiseSection.Visibility = Shown(hasNoise);
        foreach (var button in Noise.Children.Cast<RadioButton>())
        {
            button.IsEnabled = link == Link.Ready;
            button.IsChecked = hasNoise && (string)button.Tag == noise.ToString();
        }

        ToggleSection.Visibility = Shown(toggles.Keys.Any(values.ContainsKey));
        foreach (var (setting, toggle) in toggles)
        {
            toggle.Row.Visibility = Shown(values.TryGetValue(setting, out byte value));
            toggle.Switch.IsEnabled = link == Link.Ready;
            toggle.Switch.IsOn = value == 1;
        }
    }

    void SwitcherClicked(object sender, RoutedEventArgs e)
    {
        // A new menu each time: one that's opened again after the window has changed size ignores the first click.
        var menu = new MenuFlyout { Placement = FlyoutPlacementMode.BottomEdgeAlignedLeft };
        foreach (var pair in headphones.Pairs)
        {
            var item = new RadioMenuFlyoutItem { Text = pair.Name, GroupName = "Pairs", IsChecked = pair.Id == headphones.Shown?.Id };
            item.Click += (_, _) => headphones.Show(pair);
            menu.Items.Add(item);
        }
        menu.ShowAt(Switcher);
    }

    static Visibility Shown(bool shown) => shown ? Visibility.Visible : Visibility.Collapsed;

    // These also fire when Render changes a control, so they only pass on what differs from the headphones.
    void NoiseChecked(object sender, RoutedEventArgs e)
    {
        byte mode = byte.Parse((string)((RadioButton)sender).Tag);
        if (Differs(Setting.Noise, mode)) headphones.Set(Setting.Noise, mode);
    }

    void Toggled(object sender, RoutedEventArgs e)
    {
        var toggle = (ToggleSwitch)sender;
        var setting = Enum.Parse<Setting>((string)toggle.Tag);
        byte value = (byte)(toggle.IsOn ? 1 : 0);
        if (Differs(setting, value)) headphones.Set(setting, value);
    }

    bool Differs(Setting setting, byte value) => headphones.Values.TryGetValue(setting, out byte current) && current != value;

    void BodySizeChanged(object sender, SizeChangedEventArgs e) => Fit();

    void EscapePressed(KeyboardAccelerator sender, KeyboardAcceleratorInvokedEventArgs e) => HidePanel();

    void OpenAtLoginClicked(object sender, RoutedEventArgs e)
    {
        Login.Enabled = OpenAtLogin.IsChecked == true;
        OpenAtLogin.IsChecked = Login.Enabled;
    }

    void QuitClicked(object sender, RoutedEventArgs e) => Quit();

    void Quit()
    {
        headphones.Stop();
        tray.Dispose();
        Application.Current.Exit();
    }

    struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] static extern uint GetDpiForWindow(IntPtr window);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr window);
}

/// "Open at Login" is an entry in the user's Run key.
static class Login
{
    public const string Argument = "--login";
    const string Key = @"Software\Microsoft\Windows\CurrentVersion\Run", Name = "SpacePro"; // from when the app was called Space Pro; a new one would forget the setting

    public static bool Enabled
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(Key);
            return key?.GetValue(Name) != null;
        }
        set
        {
            using var key = Registry.CurrentUser.CreateSubKey(Key);
            if (value) key.SetValue(Name, $"\"{Environment.ProcessPath}\" {Argument}");
            else key.DeleteValue(Name, false);
        }
    }
}
