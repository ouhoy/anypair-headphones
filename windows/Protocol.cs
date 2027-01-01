// SOUNDPEATS control frames, the same ones ../mac/Protocol.swift describes. Confirmed on a Space Pro
// (firmware ZKLXSPACEPRO_20250701_v1.0.17) and a C30 (firmware S22_20251209_v0.7.5):
//   send   FF 04 00 <len> 00 0A 03 <op> <payload>
//   reply  FF 04 00 <len> 00 0A 83 <op> 00 <value>
// The set opcode is always get + 1, and a set is answered with the *get* reply. The second byte of a reply can
// be 03 (H3), and a battery of FF means "unknown".
namespace SpacePro;

enum Setting : byte { Battery = 0x06, Game = 0x0E, Noise = 0x10, DualDevice = 0x14, Movie = 0x27 }

/// How one brand's headphones are asked about a setting, and how one is changed. Values are always: battery in percent,
/// noise control 0 off, 1 noise cancellation, 2 transparency, and the rest 0 or 1. Null means the brand doesn't have it.
interface ILanguage
{
    byte[]? Ask(Setting setting);
    byte[]? Set(Setting setting, byte value);
    /// Splits what arrives into replies; they can arrive glued together or cut in half.
    List<(Setting Setting, byte Value)> Feed(byte[] bytes);
}

sealed class Soundpeats : ILanguage
{
    readonly List<byte> buffer = [];

    static byte[] Frame(int opcode, params byte[] payload) =>
        [0xFF, 0x04, 0x00, (byte)payload.Length, 0x00, 0x0A, 0x03, (byte)opcode, .. payload];

    public byte[] Ask(Setting setting) => Frame((byte)setting);
    public byte[] Set(Setting setting, byte value) => Frame((byte)setting + 1, value);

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
