using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;

namespace SpacePro;

public partial class App : Application
{
    PanelWindow? panel;

    public App() => InitializeComponent();

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        Update.Finish();
        // Started a second time (say, because the icon is tucked away in the taskbar's overflow):
        // open the running copy's panel instead.
        var show = new EventWaitHandle(false, EventResetMode.AutoReset, "SpacePro.Show", out bool first);
        if (!first)
        {
            show.Set();
            Environment.Exit(0);
        }
        var window = panel = new PanelWindow();
        var ui = DispatcherQueue.GetForCurrentThread();
        ThreadPool.RegisterWaitForSingleObject(show, (_, _) => ui.TryEnqueue(window.ShowPanel), null, -1, false);
        // Windows hides new taskbar icons at first, so show the panel unless this is the quiet start at login.
        if (!Environment.GetCommandLineArgs().Contains(Login.Argument)) window.ShowPanel();
    }
}
