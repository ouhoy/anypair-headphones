// oraimo's models have one of two kinds of chip, and each kind understands its own commands: JieLi (JieLi.cs) and
// Bluetrum, whose "AB Mate" commands are below. The same as ../mac/Bluetrum.swift.
namespace SpacePro;

static class Oraimo
{
    // How the names of each kind start, without spaces. The longest match counts, so a new model goes with its family.
    // From the list in github.com/0xKernelEclipse/oraimo-sound-desktop (MIT) and the model numbers in oraimo's shop.
    // Speakers aren't here.
    static readonly string[] JieLi = ["airbuds", "boompop", "freepods3", "freepodspro", "necklace", "openarcair", "opensnap2", "opensnapair",
        "opensnaphayato", "opensnapn2", "opensnapn3", "spacebuds", "spacebudsair+", "spacebudsneo"];
    static readonly string[] Bluetrum = ["boompop3", "boompopn", "freepods", "necklaceneo", "openarc", "opencirclet", "openloop", "opensnap", "riff",
        "spacearc", "spacebudsair", "spacebudslite", "spacebudsmoco", "spacebudsn", "spacebudspro", "spacebudsz", "spacepods"];

    /// Null if it isn't one of oraimo's headphones.
    public static bool? HasBluetrumChip(string name)
    {
        name = name.ToLowerInvariant().Replace(" ", "");
        if (!name.Contains("oraimo")) return null;
        int Longest(string[] models) => models.Where(name.Contains).Select(model => model.Length).DefaultIfEmpty().Max();
        int a = Longest(JieLi), b = Longest(Bluetrum);
        return a == 0 && b == 0 ? null : b > a;
    }

    /// Headphones and neckbands have one battery, not one in each earbud.
    public static bool HasOneBattery(string name) =>
        new[] { "boompop", "necklace", "openloop" }.Any(model => name.Contains(model, StringComparison.OrdinalIgnoreCase));
}

// Every message, as recorded from FreePods 4 (firmware 0.4.0, github.com/karem505/omarchy-oraimo-freepods, MIT) and as in
// Bluetrum's own sample code:
//   <counter, 0 to 15> <command> <1 request, 2 reply, 3 notice> <part> <len> <data>
// What they report is a list of <item> <len> <value>. A change is answered with just 00, and polling shows the result.
// There's no Spatial Audio here: the sources disagree on its command.
sealed class Bluetrum(bool oneBattery = false) : ILanguage
{
    static readonly Dictionary<Setting, byte> ItemOf = new() { [Setting.Battery] = 0x01, [Setting.Game] = 0x08, [Setting.Noise] = 0x0C, [Setting.DualDevice] = 0x19 };
    readonly List<byte> buffer = [];
    byte counter;
    bool hasNoiseControl = true; // until they say they don't

    byte[] Frame(byte command, params byte[] data) => [(byte)(counter++ % 16), command, 1, 0, (byte)data.Length, .. data];

    public byte[]? Ask(Setting setting) => setting switch
    {
        Setting.Battery => Frame(0x27, 0xFE, 0, 0x01, 0), // FE: what the model can do
        _ when ItemOf.TryGetValue(setting, out byte item) => Frame(0x27, item, 0),
        _ => null, // the battery's answer has left and right
    };

    public byte[]? Set(Setting setting, byte value) => setting switch
    {
        Setting.Game => Frame(0x25, value),
        Setting.Noise => Frame(0x2C, value),
        Setting.DualDevice => Frame(0x33, 1, 1, value),
        _ => null,
    };

    public List<(Setting Setting, byte Value)> Feed(byte[] bytes)
    {
        buffer.AddRange(bytes);
        var replies = new List<(Setting, byte)>();
        while (buffer.Count >= 5)
        {
            if (buffer[0] > 15 || buffer[2] is < 1 or > 3) { buffer.RemoveAt(0); continue; }
            int size = 5 + buffer[4];
            if (buffer.Count < size) break;
            byte command = buffer[1], type = buffer[2], part = buffer[3];
            byte[] data = [.. buffer.GetRange(5, size - 5)];
            buffer.RemoveRange(0, size);
            // Only long answers come in parts, and nothing asked for here is long.
            if (part == 0 && (command, type) is (0x27, 2) or (0x28, 3)) Read(data, replies);
        }
        return replies;
    }

    void Read(byte[] data, List<(Setting, byte)> replies)
    {
        for (int at = 0; at + 2 < data.Length && at + 2 + data[at + 1] <= data.Length; at += 2 + data[at + 1])
        {
            byte[] value = data[(at + 2)..(at + 2 + data[at + 1])];
            if (value.Length == 0) continue;
            switch (data[at])
            {
                case 0x01: replies.AddRange(Battery(value, oneBattery)); break;
                case 0x08 when value[0] < 2: replies.Add((Setting.Game, value[0])); break;
                case 0x0C when value[0] < 3 && hasNoiseControl: replies.Add((Setting.Noise, value[0])); break;
                case 0x19 when value[0] < 2: replies.Add((Setting.DualDevice, value[0])); break;
                case 0xFE: hasNoiseControl = (value[0] & 8) != 0; break;
            }
        }
    }

    /// Left, right and case, each with a top bit for charging; 0 is an earbud that's away. Both kinds of chip send this.
    public static List<(Setting, byte)> Battery(byte[] value, bool oneBattery)
    {
        byte[] levels = [.. value.Take(2).Select(b => (byte)(b & 0x7F)).Select(b => b <= 100 ? b : (byte)0)];
        if (!levels.Any(b => b > 0)) return [];
        byte lowest = levels.Where(b => b > 0).Min();
        return oneBattery ? [(Setting.Battery, lowest)] : [(Setting.Battery, lowest), (Setting.Left, levels[0]), (Setting.Right, levels[^1])];
    }
}
