using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Advertisement;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Devices.Enumeration;
using Windows.Media.Devices;
using Windows.Networking.Sockets;
using Windows.Security.Cryptography;
using Windows.Storage.Streams;

namespace SpacePro;

/// The pairs that can be controlled.
static class Nearby
{
    static readonly Dictionary<string, BluetoothDevice> devices = [];

    /// The ones that are connected right now.
    public static async Task<List<Pair>> Find()
    {
        var pairs = new List<Pair>();
        try
        {
            foreach (var info in await DeviceInformation.FindAllAsync(BluetoothDevice.GetDeviceSelectorFromPairingState(true)))
            {
                if (Brand.LanguageOf(info.Name) == null) continue;
                if (!devices.TryGetValue(info.Id, out var device) || device.ConnectionStatus != BluetoothConnectionStatus.Connected)
                {
                    devices.Remove(info.Id);
                    device?.Dispose();
                    device = await BluetoothDevice.FromIdAsync(info.Id);
                    if (device == null) continue;
                    devices[info.Id] = device;
                }
                if (device.ConnectionStatus == BluetoothConnectionStatus.Connected) pairs.Add(new(info.Id, device.Name));
            }
        }
        catch { } // Bluetooth is off or missing: same as not connected
        return pairs;
    }

    /// The name of connected headphones of another brand.
    public static async Task<string?> Unsupported()
    {
        try
        {
            foreach (var info in await DeviceInformation.FindAllAsync(BluetoothDevice.GetDeviceSelectorFromConnectionStatus(BluetoothConnectionStatus.Connected)))
            {
                if (Brand.LanguageOf(info.Name) != null) continue;
                using var device = await BluetoothDevice.FromIdAsync(info.Id);
                if (device?.ClassOfDevice is { MajorClass: BluetoothMajorClass.AudioVideo, MinorClass: BluetoothMinorClass.AudioVideoWearableHeadset
                    or BluetoothMinorClass.AudioVideoHandsFree or BluetoothMinorClass.AudioVideoHeadphones }) return device.Name;
            }
        }
        catch { }
        return null;
    }

    /// The one Windows plays sound through. Its name is part of the sound device's, as in "Headphones (SOUNDPEATS C30)".
    public static async Task<Pair?> Playing(List<Pair> pairs)
    {
        try
        {
            var sound = await DeviceInformation.CreateFromIdAsync(MediaDevice.GetDefaultAudioRenderId(AudioDeviceRole.Default));
            return pairs.Find(pair => sound.Name.Contains(pair.Name));
        }
        catch { return null; } // no sound device at all
    }

    public static Connection ConnectionTo(Pair pair) => pair.UsesLowEnergy ? new LowEnergy(devices[pair.Id].BluetoothAddress)
        : new SerialPort(devices[pair.Id], pair.Language is NothingEar ? RfcommServiceId.FromUuid(NothingEar.Service) : RfcommServiceId.SerialPort);
}

/// What carries the commands, next to the connection that carries the sound. Used once: opened, then closed.
abstract class Connection
{
    public bool IsOpen { get; protected set; }
    /// Called on the UI thread.
    public Action<byte[]>? Received;

    /// Leaves it closed if it doesn't work, or if it's stopped.
    public async Task Open(CancellationToken stop)
    {
        try { await Connect(stop); } catch { }
        if (!IsOpen || stop.IsCancellationRequested) Close();
    }

    protected abstract Task Connect(CancellationToken stop);
    public abstract Task Send(byte[] bytes);
    public virtual void Close() => IsOpen = false;
}

/// SOUNDPEATS, oraimo with a Bluetrum chip, and Nothing: the headphones' serial port service.
sealed class SerialPort(BluetoothDevice device, RfcommServiceId id) : Connection
{
    StreamSocket? socket = new();
    DataWriter? writer;

    protected override async Task Connect(CancellationToken stop)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(stop);
        timeout.CancelAfter(5000);
        var services = (await device.GetRfcommServicesForIdAsync(id, BluetoothCacheMode.Cached).AsTask(timeout.Token)).Services;
        if (services.Count == 0) services = (await device.GetRfcommServicesForIdAsync(id, BluetoothCacheMode.Uncached).AsTask(timeout.Token)).Services;
        if (services.Count == 0) return;
        await socket!.ConnectAsync(services[0].ConnectionHostName, services[0].ConnectionServiceName).AsTask(timeout.Token);
        foreach (var service in services) service.Dispose();
        writer = new DataWriter(socket.OutputStream);
        _ = Read(socket.InputStream);
        // Commands sent the instant the channel opens can be dropped.
        await Task.Delay(300, stop);
        IsOpen = writer != null;
    }

    async Task Read(IInputStream stream)
    {
        try
        {
            var input = new DataReader(stream) { InputStreamOptions = InputStreamOptions.Partial };
            while (await input.LoadAsync(256) is > 0 and var count)
            {
                var bytes = new byte[count];
                input.ReadBytes(bytes);
                if (writer == null) return;
                Received?.Invoke(bytes);
            }
        }
        catch { } // closed by us, or the link dropped
        Close();
    }

    public override async Task Send(byte[] bytes)
    {
        if (writer == null) return;
        writer.WriteBytes(bytes);
        await writer.StoreAsync();
    }

    public override void Close()
    {
        base.Close();
        writer = null;
        socket?.Dispose();
        socket = null;
    }
}

/// oraimo with a JieLi chip: Bluetooth LE. `address` is the one of their normal connection.
sealed class LowEnergy(ulong address) : Connection
{
    /// Where each pair's LE side was last time. Hearing its broadcast can take over 10 seconds.
    static readonly Dictionary<ulong, (ulong Address, BluetoothAddressType Type)> known = [];

    readonly SynchronizationContext ui = SynchronizationContext.Current!;
    readonly TaskCompletionSource greeted = new();
    BluetoothLEDevice? device;
    GattDeviceService? service;
    GattCharacteristic? input, output;

    protected override async Task Connect(CancellationToken stop)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(stop);
        timeout.CancelAfter(15000);
        if (!known.Remove(address, out var there)) there = await Hear(timeout.Token);
        device = await BluetoothLEDevice.FromBluetoothAddressAsync(there.Address, there.Type).AsTask(timeout.Token);
        var services = await device.GetGattServicesForUuidAsync(BluetoothUuidHelper.FromShortId(0xAE00), BluetoothCacheMode.Uncached).AsTask(timeout.Token);
        service = services.Services[0];
        var all = (await service.GetCharacteristicsAsync(BluetoothCacheMode.Uncached).AsTask(timeout.Token)).Characteristics;
        input = all.First(c => c.Uuid == BluetoothUuidHelper.FromShortId(0xAE01));
        output = all.First(c => c.Uuid == BluetoothUuidHelper.FromShortId(0xAE02));
        output.ValueChanged += ValueChanged;
        var listening = await output.WriteClientCharacteristicConfigurationDescriptorAsync(GattClientCharacteristicConfigurationDescriptorValue.Notify).AsTask(timeout.Token);
        if (listening != GattCommunicationStatus.Success) return;
        await Send(Greeting.Start);
        await Send(Greeting.Question());
        await greeted.Task.WaitAsync(timeout.Token);
        known[address] = there; // it works, so go straight there next time
        IsOpen = true;
    }

    /// Waits for the earbuds' broadcast.
    async Task<(ulong, BluetoothAddressType)> Hear(CancellationToken stop)
    {
        var heard = new TaskCompletionSource<(ulong, BluetoothAddressType)>(TaskCreationOptions.RunContinuationsAsynchronously);
        var watcher = new BluetoothLEAdvertisementWatcher { ScanningMode = BluetoothLEScanningMode.Active };
        watcher.Received += (_, e) =>
        {
            foreach (var data in e.Advertisement.ManufacturerData)
                if (data.CompanyId == 0x0942 && JieLi.AddressIn(Bytes(data.Data)) == address) heard.TrySetResult((e.BluetoothAddress, e.BluetoothAddressType));
        };
        watcher.Start();
        try { return await heard.Task.WaitAsync(stop); } finally { watcher.Stop(); }
    }

    void ValueChanged(GattCharacteristic from, GattValueChangedEventArgs e)
    {
        var bytes = Bytes(e.CharacteristicValue);
        ui.Post(async _ =>
        {
            if (output == null) return; // closed since
            if (IsOpen) Received?.Invoke(bytes);
            else if (bytes.SequenceEqual(Greeting.Pass)) greeted.TrySetResult();
            else if (Greeting.Reply(bytes) is { } reply) try { await Send(reply); } catch { }
        }, null);
    }

    static byte[] Bytes(IBuffer buffer)
    {
        CryptographicBuffer.CopyToByteArray(buffer, out var bytes);
        return bytes ?? [];
    }

    public override async Task Send(byte[] bytes)
    {
        if (input == null) return;
        var status = await input.WriteValueAsync(CryptographicBuffer.CreateFromByteArray(bytes), GattWriteOption.WriteWithoutResponse);
        if (status != GattCommunicationStatus.Success) throw new IOException("the earbuds are gone");
    }

    /// Windows hangs up once nothing uses the earbuds' LE side any more.
    public override void Close()
    {
        base.Close();
        if (output != null) output.ValueChanged -= ValueChanged;
        service?.Dispose();
        device?.Dispose();
        (input, output, service, device) = (null, null, null, null);
    }
}
