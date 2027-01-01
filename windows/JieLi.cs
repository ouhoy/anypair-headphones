// What oraimo earbuds with a JieLi chip understand, the same as ../mac/JieLi.swift, which was confirmed on SpaceBuds
// Fit (firmware 2.4.0):
//   send    FE DC BA C0 <op> <len, 2 bytes> <counter> <data> EF
//   reply   FE DC BA 00 <op> <len, 2 bytes> <status> <counter> <data> EF
//   notice  FE DC BA 80 <op> <len, 2 bytes> <counter> <data> EF
// Most data is a list of <len> <type> <value>. They ignore everything until the greeting below is done.
using System.Security.Cryptography;

namespace SpacePro;

sealed class JieLi : ILanguage
{
    /// Each noise mode with its strength, as the earbuds list them. That's also the form they want one back in.
    readonly Dictionary<byte, byte[]> noiseModes = [];
    /// oraimo's own on/off commands: 0 asks, 1 is off and 2 is on. The earbuds answer with a notice.
    static readonly Dictionary<Setting, byte> Switches = new() { [Setting.DualDevice] = 0x0A, [Setting.Spatial] = 0x10, [Setting.InEar] = 0x1D };
    readonly List<byte> buffer = [];
    byte counter;

    byte[] Frame(byte op, params byte[] data) => [0xFE, 0xDC, 0xBA, 0xC0, op, 0, (byte)(data.Length + 1), ++counter, .. data, 0xEF];

    public byte[]? Ask(Setting setting) => setting switch
    {
        Setting.Battery => Frame(0xC1, 0, 0, 0, 0x01),
        Setting.Game => Frame(0xC1, 0, 0, 0, 0x20),
        Setting.Noise => Frame(0x07, 0xFF, 0, 0, 0x60, 0), // the current mode, and the list of all
        _ when Switches.TryGetValue(setting, out byte command) => Frame(0xFF, command, 0),
        _ => null, // the battery's answer has left and right
    };

    public byte[]? Set(Setting setting, byte value) => setting switch
    {
        Setting.Game => Frame(0xC0, 2, 0x05, (byte)(value + 1)),
        Setting.Noise when noiseModes.TryGetValue(value, out var mode) => Frame(0x08, [0xFF, (byte)(mode.Length + 1), 0x0D, .. mode]),
        _ when Switches.TryGetValue(setting, out byte command) => Frame(0xFF, command, (byte)(value + 1)),
        _ => null,
    };

    public List<(Setting Setting, byte Value)> Feed(byte[] bytes)
    {
        buffer.AddRange(bytes);
        var replies = new List<(Setting, byte)>();
        while (true)
        {
            int start = buffer.IndexOf(0xFE);
            if (start < 0) { buffer.Clear(); return replies; }
            buffer.RemoveRange(0, start);
            if (buffer.Count < 8) return replies;
            int size = 8 + (buffer[5] << 8) + buffer[6];
            if (buffer[1] != 0xDC || buffer[2] != 0xBA || size > 1024) { buffer.RemoveAt(0); continue; }
            if (buffer.Count < size) return replies;
            if (buffer[size - 1] != 0xEF) { buffer.RemoveAt(0); continue; }
            bool isReply = (buffer[3] & 0x80) == 0;
            byte op = buffer[4];
            byte[] body = [.. buffer.GetRange(7, size - 8)];
            buffer.RemoveRange(0, size);
            if (isReply && (body.Length == 0 || body[0] != 0)) continue; // refused
            Read(op, [.. body.Skip(isReply ? 2 : 1)], isReply, replies);
        }
    }

    void Read(byte op, byte[] data, bool isReply, List<(Setting, byte)> replies)
    {
        if (op is 0x07 or 0x09) // settings: the answer to a question, and the notice after a change
        {
            foreach (var (type, value) in Items(data, 1))
            {
                if (type == 0x0D && value.Length > 0) replies.Add((Setting.Noise, value[0]));
                if (type == 0x0E)
                    for (int i = 1; i + 9 <= value.Length; i += 9) noiseModes[value[i]] = value[i..(i + 9)];
            }
        }
        else if (op == 0xC1 && isReply)
        {
            foreach (var (type, value) in Items(data, 0))
            {
                // Left, right and case, each with a top bit for charging; 0 is an earbud that's away.
                byte[] levels = [.. value.Take(2).Select(b => (byte)(b & 0x7F)).Select(b => b <= 100 ? b : (byte)0)];
                if (type == 0x00 && levels.Any(b => b > 0))
                    replies.AddRange([(Setting.Battery, levels.Where(b => b > 0).Min()), (Setting.Left, levels[0]), (Setting.Right, levels[^1])]);
                if (type == 0x05 && value.Length > 0) replies.Add((Setting.Game, (byte)(value[0] == 2 ? 1 : 0)));
            }
        }
        else if (op == 0xFF && !isReply && data.Length == 2)
        {
            foreach (var (setting, command) in Switches)
                if (command == data[0]) replies.Add((setting, (byte)(data[1] == 2 ? 1 : 0)));
        }
    }

    /// The address of their normal connection, from their Bluetooth LE broadcast: a byte, the model (2 bytes), and the
    /// address with every byte XOR AD. It comes after the company, 42 09.
    public static ulong AddressIn(byte[] broadcast) =>
        broadcast.Length < 9 ? 0 : broadcast[3..9].Aggregate(0UL, (address, b) => address << 8 | (byte)(b ^ 0xAD));

    static IEnumerable<(byte Type, byte[] Value)> Items(byte[] data, int at)
    {
        for (; at < data.Length && data[at] > 0 && at + data[at] < data.Length; at += data[at] + 1)
            yield return (data[at + 1], data[(at + 2)..(at + 1 + data[at])]);
    }
}

/// Both sides prove they know JieLi's key: each sends 16 random bytes, and the other answers with Answer of them.
///   send 00 + 16 random   get 01 + their answer   send 02 "pass"   get 00 + 16 random   send 01 + our answer   get 02 "pass"
static class Greeting
{
    public static readonly byte[] Start = [0xFE, 0xDC, 0xBA, 0xC0, 0x06, 0, 2, 0, 1, 0xEF];
    public static readonly byte[] Pass = [2, .. "pass"u8];

    public static byte[] Question() => [0, .. RandomNumberGenerator.GetBytes(16)];

    /// What to say back. Nothing once they're done, or if this isn't part of a greeting.
    public static byte[]? Reply(byte[] message) => message switch
    {
        [1, ..] when message.Length == 17 => Pass,
        [0, ..] when message.Length == 17 => [1, .. Answer(message[1..])],
        _ => null,
    };

    // The answer is Bluetooth's old E1 function (the SAFER+ cipher, used twice), with a fixed key and address.
    static readonly byte[] Key = [0x06, 0x77, 0x5F, 0x87, 0x91, 0x8D, 0xD4, 0x23, 0x00, 0x5D, 0xF1, 0xD8, 0xCF, 0x0C, 0x14, 0x2B];
    static readonly byte[] Address = [0x11, 0x22, 0x33, 0x33, 0x22, 0x11];
    static readonly byte[] Primes = [233, 229, 223, 193, 179, 167, 149, 131];
    static readonly int[] Order = [8, 11, 12, 15, 2, 1, 6, 5, 10, 9, 14, 13, 0, 7, 4, 3];
    static readonly byte[] Exp = new byte[256], Log = new byte[256];

    static Greeting()
    {
        for (int i = 0, v = 1; i < 256; i++, v = v * 45 % 257)
        {
            Exp[i] = (byte)v;
            Log[(byte)v] = (byte)i;
        }
    }

    public static byte[] Answer(byte[] question)
    {
        var first = Encrypt(question, Key, again: false);
        byte[] second = [.. Enumerable.Range(0, 16).Select(i => (byte)((first[i] ^ question[i]) + Address[i % 6]))];
        byte[] otherKey = [.. Enumerable.Range(0, 16).Select(i => (byte)((i % 2 == 0) == (i < 8) ? Key[i] + Primes[i % 8] : Key[i] ^ Primes[i % 8]))];
        return Encrypt(second, otherKey, again: true);
    }

    static byte[] Encrypt(byte[] input, byte[] key, bool again)
    {
        byte[] r = [.. key, key.Aggregate((a, b) => (byte)(a ^ b))], x = [.. input];
        var keys = new List<byte[]> { key };
        for (int p = 2; p <= 17; p++)
        {
            r = [.. r.Select(b => (byte)(b << 3 | b >> 5))];
            var next = new byte[16];
            for (int i = 0; i < 16; i++) next[i] = (byte)(r[(p - 1 + i) % 17] + Exp[Exp[(17 * p + i + 1) % 256]]);
            keys.Add(next);
        }
        static bool Xors(int i) => i % 4 is 0 or 3;
        void Mix(byte[] k, bool flipped = false) { for (int i = 0; i < 16; i++) x[i] = (byte)(Xors(i) != flipped ? x[i] ^ k[i] : x[i] + k[i]); }
        for (int round = 0; round < 8; round++)
        {
            if (again && round == 2) Mix(input);
            Mix(keys[2 * round]);
            for (int i = 0; i < 16; i++) x[i] = Xors(i) ? Exp[x[i]] : Log[x[i]];
            Mix(keys[2 * round + 1], flipped: true);
            for (int pass = 0; pass < 4; pass++)
            {
                for (int i = 0; i < 16; i += 2) (x[i], x[i + 1]) = ((byte)(2 * x[i] + x[i + 1]), (byte)(x[i] + x[i + 1]));
                if (pass < 3) x = [.. Order.Select(i => x[i])];
            }
        }
        Mix(keys[16]);
        return x;
    }
}
