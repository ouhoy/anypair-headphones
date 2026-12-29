// Replays bytes captured from real headphones: a Space Pro, and an H3 (recorded by OpenPeats and PairFree).
// Also checks how releases are compared. Run by build.ps1.
using SpacePro;

static void Check(bool ok, string what) { if (!ok) throw new Exception("check failed: " + what); }

Check(Protocol.Frame(Setting.Noise.SetOpcode(), 1).SequenceEqual(new byte[] { 0xFF, 4, 0, 1, 0, 0x0A, 3, 0x11, 1 }), "set noise frame");
Check(Setting.Movie.SetOpcode() == 0x28 && Setting.DualDevice.SetOpcode() == 0x15, "set opcodes");

byte[] battery60 = [0xFF, 4, 0, 2, 0, 0x0A, 0x83, 0x06, 0, 0x3C];
byte[] dualOn = [0xFF, 4, 0, 2, 0, 0x0A, 0x83, 0x14, 0, 1];
byte[] firmware = [0xFF, 4, 0, 3, 0, 0x0A, 0x83, 0x09, 0x5A, 0x4B, 0x4C];

var reader = new FrameReader();
var glued = reader.Feed([0x00, 0xFF, 0x12, .. battery60, .. firmware, .. dualOn]);
Check(glued.SequenceEqual([(Setting.Battery, (byte)60), (Setting.DualDevice, (byte)1)]), "glued frames with junk");
Check(reader.Feed(battery60[..7]).Count == 0, "half a frame yields nothing");
Check(reader.Feed(battery60[7..]).FirstOrDefault().Value == 60, "rest of the frame completes it");

byte[] h3Transparency = [0xFF, 3, 0, 2, 0, 0x0A, 0x83, 0x10, 0, 2];
byte[] h3BatteryUnknown = [0xFF, 3, 0, 2, 0, 0x0A, 0x83, 0x06, 0, 0xFF];
Check(reader.Feed([.. h3BatteryUnknown, .. h3Transparency]).SequenceEqual([(Setting.Noise, (byte)2)]), "H3 replies, without its unknown battery");

static string? Newer(string page, string current) => Update.Newer(new("https://github.com/x/y/releases/" + page), new(current))?.ToString();
Check(Newer("tag/v1.10", "1.9.0.0") == "1.10" && Newer("tag/v1.2.1", "1.2.0.0") == "1.2.1", "newer releases");
Check(Newer("tag/v1.3", "1.3.0.0") == null && Newer("tag/v1.2.1", "1.3.0.0") == null, "same and older releases");
Check(Newer("latest", "1.3.0.0") == null && Newer("tag/vNext", "1.3.0.0") == null, "pages without a version");
Console.WriteLine("checks passed");
