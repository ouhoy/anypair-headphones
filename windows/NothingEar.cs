// What Nothing and CMF headphones and earbuds understand, the same as ../mac/NothingEar.swift, which says where it's from:
//   55 <control, 2 bytes> <command, 2 bytes> <len, 2 bytes> <counter> <data> <checksum, 2 bytes>
// Two-byte numbers have their low byte first. C0xx asks, F0xx changes and E0xx is a notice. A reply has its question's
// command without the top bit, so C007 is answered with 4007, and its control byte ends in 0 if all is well.
namespace SpacePro;

sealed class NothingEar(string name) : ILanguage
{
    /// Their own serial port service.
    public static readonly Guid Service = new("AEAC4A03-DFF5-498F-843A-34487CF133EB");

    static readonly Dictionary<Setting, byte> Questions = new() { [Setting.Battery] = 0x07, [Setting.Game] = 0x41, [Setting.Noise] = 0x1E, [Setting.DualDevice] = 0x27, [Setting.Spatial] = 0x4F, [Setting.InEar] = 0x0E };
    readonly bool hasChecksum = !name.Contains("ear (1)", StringComparison.OrdinalIgnoreCase);
    readonly bool hasSpatialAudio = name.ToLowerInvariant() is not ("cmf buds" or "cmf buds pro" or "cmf buds 2a"); // they say it's off, but don't have it
    readonly List<byte> buffer = [];
    byte counter;
    bool needsActivating;
    /// How strong noise cancellation was last: 1 high, 2 mid, 3 low, 4 adaptive. Turning it on means picking one.
    byte strength = 1;
    byte[] headTracking = []; // some models send it after Spatial Audio, and want it back

    /// Nothing also makes phones and watches.
    public static bool Made(string name)
    {
        name = name.ToLowerInvariant();
        return name.StartsWith("ear (") || name == "buds pro" || (name.Contains("nothing ") || name.Contains("cmf ")) && new[] { "ear", "buds", "headphone", "neckband", "clip" }.Any(name.Contains);
    }

    byte[] Frame(byte kind, byte command, params byte[] data)
    {
        byte[] bytes = [0x55, (byte)(hasChecksum ? 0x60 : 0x40), 0x01, command, kind, (byte)data.Length, 0, counter, .. data];
        counter = (byte)((counter + 1) % 254);
        if (!hasChecksum) return bytes;
        int sum = 0xFFFF; // CRC-16/MODBUS
        foreach (byte b in bytes)
        {
            sum ^= b;
            for (int i = 0; i < 8; i++) sum = (sum & 1) == 1 ? sum >> 1 ^ 0xA001 : sum >> 1;
        }
        return [.. bytes, (byte)sum, (byte)(sum >> 8)];
    }

    /// Most models want to be asked for their version before anything else.
    public byte[]? Hello() => Frame(0xC0, 0x01);

    public byte[]? Ask(Setting setting)
    {
        if (needsActivating)
        {
            needsActivating = false;
            return Frame(0xF0, 0x01); // instead of this question, which gets asked again
        }
        if (!Questions.TryGetValue(setting, out byte command) || setting == Setting.Spatial && !hasSpatialAudio) return null;
        return setting == Setting.Noise ? Frame(0xC0, command, 3) : Frame(0xC0, command);
    }

    public byte[]? Set(Setting setting, byte value) => setting switch
    {
        Setting.Game => Frame(0xF0, 0x40, (byte)(value == 1 ? 1 : 2)),
        Setting.Noise => Frame(0xF0, 0x0F, 1, value switch { 0 => 5, 2 => 7, _ => strength }, 0),
        Setting.DualDevice => Frame(0xF0, 0x1A, value),
        Setting.Spatial => Frame(0xF0, 0x52, [value, .. headTracking]),
        Setting.InEar => Frame(0xF0, 0x04, 1, 1, value),
        _ => null,
    };

    public List<(Setting Setting, byte Value)> Feed(byte[] bytes)
    {
        buffer.AddRange(bytes);
        var replies = new List<(Setting, byte)>();
        while (true)
        {
            int start = buffer.IndexOf(0x55);
            if (start < 0) { buffer.Clear(); return replies; }
            buffer.RemoveRange(0, start);
            if (buffer.Count < 8) return replies;
            int control = buffer[1], length = buffer[5] + (buffer[6] << 8);
            if ((buffer[2] & 0x0F) != 1 || length > 1024) { buffer.RemoveAt(0); continue; }
            // Their checksums aren't checked: CMF earbuds send ones that are wrong.
            int size = 8 + length + ((control & 0x20) == 0 ? 0 : 2);
            if (buffer.Count < size) return replies;
            byte command = buffer[3], kind = buffer[4];
            byte[] data = [.. buffer.GetRange(8, length)];
            buffer.RemoveRange(0, size);
            if ((control & 0x1F) == 2) needsActivating = true;
            if ((control & 0x1F) == 0) Read(kind, command, data, replies);
        }
    }

    void Read(byte kind, byte command, byte[] data, List<(Setting, byte)> replies)
    {
        IEnumerable<(byte, byte)> Pairs(int start, int size)
        {
            for (int at = start; at + size <= data.Length; at += size) yield return (data[at], data[at + 1]);
        }
        switch (kind, command)
        {
            case (0x40, 0x07) or (0xE0, 0x01): // how many, then each part and its level. A part that's away isn't there.
                byte? both = null;
                byte left = 0, right = 0, chargingCase = 0;
                foreach (var (part, level) in Pairs(1, 2))
                {
                    if (part == 2) left = level;
                    if (part == 3) right = level;
                    if (part == 4) chargingCase = level;
                    if (part == 6) both = level;
                }
                replies.AddRange(both is { } one ? Brand.Batteries(one) : Brand.Batteries(left, right, chargingCase));
                break;
            case (0x40, 0x1E) or (0xE0, 0x03): // 1 is the mode, and 2 the strength it goes back to
                foreach (var (type, value) in Pairs(0, 3))
                {
                    if (value is >= 1 and <= 4) strength = value;
                    if (type == 1 && value is >= 1 and <= 8) replies.Add((Setting.Noise, value switch { 5 => 0, 7 => 2, _ => 1 }));
                }
                break;
            case (0x40, 0x0E): // how many, then each feature and whether it's on
                foreach (var (feature, on) in Pairs(1, 2))
                    if (feature == 1) replies.Add((Setting.InEar, (byte)(on == 0 ? 0 : 1)));
                break;
            case (0x40, 0x41) when data is [1 or 2, ..]: replies.Add((Setting.Game, (byte)(data[0] == 1 ? 1 : 0))); break;
            case (0x40, 0x27) when data.Length > 0: replies.Add((Setting.DualDevice, (byte)(data[0] == 0 ? 0 : 1))); break;
            case (0x40, 0x4F) when data.Length > 0:
                headTracking = data[1..];
                replies.Add((Setting.Spatial, (byte)(data[0] == 0 ? 0 : 1))); // above 1 it's a kind of Spatial Audio, such as for movies
                break;
        }
    }
}
