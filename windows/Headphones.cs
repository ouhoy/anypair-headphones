using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Devices.Enumeration;
using Windows.Networking.Sockets;
using Windows.Storage.Streams;

namespace SpacePro;

enum Link { Connecting, Ready, Silent, Disconnected }

/// Holds the control channel only while the panel is open: the headphones answer one client at a
/// time, so keeping it would lock out the phone app. Everything here runs on the UI thread.
sealed class Headphones
{
    public Link Link { get; private set; } = Link.Connecting;
    public string? Name { get; private set; }
    /// Only the settings the headphones have answered, so a model without one of them just doesn't show it.
    public Dictionary<Setting, byte> Values { get; } = [];
    public event Action? Changed;

    BluetoothDevice? device;
    StreamSocket? socket;
    DataWriter? writer;
    FrameReader reader = new();
    int replyCount;
    TaskCompletionSource reply = new();
    CancellationTokenSource? cancel;
    Task loop = Task.CompletedTask;
    Task lastRequest = Task.CompletedTask;
    DateTime holdUntil = DateTime.MinValue;

    public void Start()
    {
        if (cancel != null) return;
        cancel = new();
        loop = Run(loop, cancel.Token);
    }

    public void Stop()
    {
        cancel?.Cancel();
        cancel = null;
        HangUp();
        if (Link == Link.Ready) SetLink(Link.Connecting); // nothing to click until the channel is open again
    }

    /// Sent once, never retried: a repeated set replays its voice prompt. Polling shows what really happened.
    public async void Set(Setting setting, byte value)
    {
        if (socket != null) Values[setting] = value;
        Changed?.Invoke();
        if (socket == null) return;
        await Request(Protocol.Frame(setting.SetOpcode(), value));
        // The headphones drop and remake the whole Bluetooth link about 5 s after this one.
        if (setting == Setting.DualDevice) Hold(10);
    }

    void Hold(double seconds)
    {
        var until = DateTime.UtcNow.AddSeconds(seconds);
        if (until > holdUntil) holdUntil = until;
    }

    void SetLink(Link link)
    {
        if (Link == link) return;
        Link = link;
        Changed?.Invoke();
    }

    async Task Run(Task previous, CancellationToken stop)
    {
        await previous; // a loop that was just stopped finishes before the next one touches the channel
        int failures = 0;
        while (!stop.IsCancellationRequested)
        {
            var found = await FindDevice();
            if (stop.IsCancellationRequested) return;
            if (found == null)
            {
                HangUp();
                Values.Clear();
                failures = 0;
                Link = Link.Disconnected;
                Changed?.Invoke();
                await Sleep(1000, stop);
                continue;
            }
            if (DateTime.UtcNow < holdUntil)
            {
                HangUp();
                if (Link != Link.Silent) SetLink(Link.Connecting);
                await Sleep(250, stop);
                continue;
            }
            if (Link == Link.Disconnected) SetLink(Link.Connecting);
            if (socket == null) await Open(found, stop);
            if (stop.IsCancellationRequested) return;
            bool opened = socket != null;
            int before = replyCount;
            if (opened)
            {
                foreach (var setting in Enum.GetValues<Setting>()) await Request(Protocol.Frame((byte)setting));
                if (stop.IsCancellationRequested) return;
            }
            if (replyCount > before)
            {
                failures = 0;
                SetLink(Link.Ready);
                await Sleep(1000, stop);
            }
            else if (DateTime.UtcNow >= holdUntil)
            {
                HangUp();
                Hold(opened ? 6 : 0.5); // gone quiet: the link may be about to drop
                failures += opened ? 2 : 1;
                SetLink(failures < 2 ? Link.Connecting : Link.Silent);
            }
        }
    }

    static async Task Sleep(int milliseconds, CancellationToken stop)
    {
        try { await Task.Delay(milliseconds, stop); } catch (OperationCanceledException) { }
    }

    /// The first paired SOUNDPEATS device that is connected right now.
    async Task<BluetoothDevice?> FindDevice()
    {
        if (device?.ConnectionStatus == BluetoothConnectionStatus.Connected) return device;
        device?.Dispose();
        device = null;
        try
        {
            foreach (var info in await DeviceInformation.FindAllAsync(BluetoothDevice.GetDeviceSelectorFromPairingState(true)))
            {
                if (!info.Name.Contains("SOUNDPEATS", StringComparison.OrdinalIgnoreCase)) continue;
                var candidate = await BluetoothDevice.FromIdAsync(info.Id);
                if (candidate?.ConnectionStatus == BluetoothConnectionStatus.Connected)
                {
                    Name = candidate.Name;
                    return device = candidate;
                }
                candidate?.Dispose();
            }
        }
        catch { } // Bluetooth is off or missing: same as not connected
        return device;
    }

    async Task Open(BluetoothDevice device, CancellationToken stop)
    {
        reader = new();
        var opening = new StreamSocket();
        try
        {
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(stop);
            timeout.CancelAfter(5000);
            var services = (await device.GetRfcommServicesForIdAsync(RfcommServiceId.SerialPort, BluetoothCacheMode.Cached).AsTask(timeout.Token)).Services;
            if (services.Count == 0) throw new IOException("no serial port service");
            await opening.ConnectAsync(services[0].ConnectionHostName, services[0].ConnectionServiceName).AsTask(timeout.Token);
            foreach (var service in services) service.Dispose();
        }
        catch
        {
            opening.Dispose();
            return;
        }
        if (stop.IsCancellationRequested) // the panel closed just as the channel opened: don't keep it
        {
            opening.Dispose();
            return;
        }
        socket = opening;
        writer = new DataWriter(opening.OutputStream);
        _ = Read(opening);
        // Commands sent the instant the channel opens can be dropped.
        await Task.Delay(300);
    }

    async Task Read(StreamSocket from)
    {
        try
        {
            var input = new DataReader(from.InputStream) { InputStreamOptions = InputStreamOptions.Partial };
            while (await input.LoadAsync(256) is > 0 and var count)
            {
                var bytes = new byte[count];
                input.ReadBytes(bytes);
                if (socket != from) return;
                var replies = reader.Feed(bytes);
                if (replies.Count == 0) continue;
                replyCount += replies.Count;
                bool changed = false;
                foreach (var (setting, value) in replies)
                {
                    if (Values.TryGetValue(setting, out byte old) && old == value) continue;
                    Values[setting] = value;
                    changed = true;
                }
                var answered = reply;
                reply = new();
                answered.TrySetResult();
                if (changed) Changed?.Invoke();
            }
        }
        catch { } // closed by us, or the link dropped
        if (socket == from) HangUp();
    }

    /// One request at a time, each waiting for its reply: the headphones drop requests that arrive in a burst.
    Task Request(byte[] bytes)
    {
        var previous = lastRequest;
        return lastRequest = Send();

        async Task Send()
        {
            await previous;
            if (writer is not { } to) return;
            var answered = reply.Task;
            try
            {
                to.WriteBytes(bytes);
                await to.StoreAsync();
            }
            catch
            {
                if (writer == to) HangUp();
                return;
            }
            await Task.WhenAny(answered, Task.Delay(400));
        }
    }

    void HangUp()
    {
        socket?.Dispose();
        socket = null;
        writer = null;
    }
}
