// SOUNDPEATS control frames, the same ones ../mac/Protocol.swift describes. Confirmed on a Space Pro
// (firmware ZKLXSPACEPRO_20250701_v1.0.17) and a C30 (firmware S22_20251209_v0.7.5):
//   send   FF 04 00 <len> 00 0A 03 <op> <payload>
//   reply  FF 04 00 <len> 00 0A 83 <op> 00 <value>
// The set opcode is always get + 1, and a set is answered with the *get* reply. The second byte of a reply can
// be 03 (H3), and a battery of FF means "unknown".
namespace SpacePro;

enum Setting : byte
{
    Battery = 0x06, Game = 0x0E, Noise = 0x10, DualDevice = 0x14, Movie = 0x27,
    Spatial = 0xF0, InEar = 0xF1, Left = 0xF2, Right = 0xF3, ChargingCase = 0xF4, // not SOUNDPEATS; the last three are batteries
}

/// How one brand's headphones are asked about a setting, and how one is changed. Values are always: battery in percent,
/// with the top bit on while it charges, noise control 0 off, 1 noise cancellation, 2 transparency, and the rest 0 or 1.
/// Null means the brand doesn't have it.
interface ILanguage
{
    /// Sent once, before anything else.
    byte[]? Hello() => null;
    byte[]? Ask(Setting setting);
    byte[]? Set(Setting setting, byte value);
    /// Splits what arrives into replies; they can arrive glued together or cut in half.
    List<(Setting Setting, byte Value)> Feed(byte[] bytes);
}

static class Brand
{
    /// Null if this app can't control them.
    public static ILanguage? LanguageOf(string name) => Oraimo.HasBluetrumChip(name) switch
    {
        true => new Bluetrum(Oraimo.HasOneBattery(name)),
        false => new JieLi(Oraimo.HasOneBattery(name)),
        null when NothingEar.Made(name) => new NothingEar(name),
        null => name.Contains("SOUNDPEATS", StringComparison.OrdinalIgnoreCase) ? new Soundpeats() : null,
    };

    /// Earbuds send a level for each of them and for the case, with the top bit on while it charges. 0 is one that's away,
    /// or a case that says nothing. The battery is the lowest of both earbuds, or the only one headphones have.
    public static List<(Setting, byte)> Batteries(params byte[] levels)
    {
        levels = [.. levels.Select(b => (b & 0x7F) is >= 1 and <= 100 ? b : (byte)0)];
        byte lowest = levels.Take(2).Where(b => b > 0).DefaultIfEmpty().MinBy(b => b & 0x7F);
        if (lowest == 0) return [];
        return levels.Length == 1 ? [(Setting.Battery, lowest)]
            : [(Setting.Battery, lowest), (Setting.Left, levels[0]), (Setting.Right, levels[1]), (Setting.ChargingCase, levels[2])];
    }
}

sealed class Soundpeats : ILanguage
{
    readonly List<byte> buffer = [];

    static byte[] Frame(int opcode, params byte[] payload) =>
        [0xFF, 0x04, 0x00, (byte)payload.Length, 0x00, 0x0A, 0x03, (byte)opcode, .. payload];

    public byte[]? Ask(Setting setting) => setting < Setting.Spatial ? Frame((byte)setting) : null;
    public byte[]? Set(Setting setting, byte value) => setting < Setting.Spatial ? Frame((byte)setting + 1, value) : null;

    public List<(Setting Setting, byte Value)> Feed(byte[] bytes)
    {
        buffer.AddRange(bytes);
        var replies = new List<(Setting, byte)>();
        while (true)
        {
            int start = buffer.IndexOf(0xFF);
            if (start < 0) { buffer.Clear(); return replies; }
            buffer.RemoveRange(0, start);
            if (buffer.Count < 8) return replies;
            if (buffer[4] != 0x00 || buffer[5] != 0x0A) { buffer.RemoveAt(0); continue; }
            int size = 8 + buffer[3];
            if (buffer.Count < size) return replies;
            if (buffer[6] == 0x83 && size == 10 && buffer[8] == 0 && Enum.IsDefined((Setting)buffer[7])
                && ((Setting)buffer[7] != Setting.Battery || buffer[9] <= 100))
                replies.Add(((Setting)buffer[7], buffer[9]));
            buffer.RemoveRange(0, size);
        }
    }
}
