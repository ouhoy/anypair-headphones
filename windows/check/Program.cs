// Replays bytes captured from real headphones: a Space Pro, an H3 (recorded by OpenPeats and PairFree), oraimo SpaceBuds
// Fit and oraimo FreePods 4 (recorded by omarchy-oraimo-freepods). Also checks how releases are compared. Run by build.ps1.
using SpacePro;

static void Check(bool ok, string what) { if (!ok) throw new Exception("check failed: " + what); }

static byte[] Bytes(string hex) => Convert.FromHexString(hex.Replace(" ", ""));

var reader = new Soundpeats();
Check(reader.Set(Setting.Noise, 1)!.SequenceEqual(Bytes("FF 04 00 01 00 0A 03 11 01")), "set noise frame");
Check(reader.Ask(Setting.Movie)!.SequenceEqual(Bytes("FF 04 00 00 00 0A 03 27")) && reader.Set(Setting.DualDevice, 1)![7] == 0x15, "ask frame and set opcode");

byte[] battery60 = [0xFF, 4, 0, 2, 0, 0x0A, 0x83, 0x06, 0, 0x3C];
byte[] dualOn = [0xFF, 4, 0, 2, 0, 0x0A, 0x83, 0x14, 0, 1];
byte[] firmware = [0xFF, 4, 0, 3, 0, 0x0A, 0x83, 0x09, 0x5A, 0x4B, 0x4C];

var glued = reader.Feed([0x00, 0xFF, 0x12, .. battery60, .. firmware, .. dualOn]);
Check(glued.SequenceEqual([(Setting.Battery, (byte)60), (Setting.DualDevice, (byte)1)]), "glued frames with junk");
Check(reader.Feed(battery60[..7]).Count == 0, "half a frame yields nothing");
Check(reader.Feed(battery60[7..]).FirstOrDefault().Value == 60, "rest of the frame completes it");

byte[] h3Transparency = [0xFF, 3, 0, 2, 0, 0x0A, 0x83, 0x10, 0, 2];
byte[] h3BatteryUnknown = [0xFF, 3, 0, 2, 0, 0x0A, 0x83, 0x06, 0, 0xFF];
Check(reader.Feed([.. h3BatteryUnknown, .. h3Transparency]).SequenceEqual([(Setting.Noise, (byte)2)]), "H3 replies, without its unknown battery");

// greetings recorded from SpaceBuds Neo (spacebuds-ctl), a HOCO EQ34 (OpenRCSP) and SpaceBuds Fit
Check(Greeting.Answer(Bytes("DD 74 2B 3E 96 13 1D E7 3A 01 48 F8 6D 20 3C AB")).SequenceEqual(Bytes("31 D2 89 04 D9 F4 04 CD 8B 4D C8 BC 46 43 AE 5D")), "greeting answer");
Check(Greeting.Answer(Bytes("AB B2 CD C6 9B B4 54 11 0E 82 74 41 21 3D DC 87")).SequenceEqual(Bytes("61 72 1F 97 C8 69 52 3C CC E0 93 D7 F8 49 CA 02")), "greeting answer 2");
Check(Greeting.Reply(Bytes("00 E8 49 AC 21 C6 CA 68 8E BF 68 BA FC 6F 46 64 3F"))!.SequenceEqual(Bytes("01 2B A3 C2 55 55 CB 13 E4 1E 9E E0 D8 97 90 24 58")), "greeting SpaceBuds Fit");
Check(Greeting.Reply([1, .. new byte[16]]) == Greeting.Pass && Greeting.Reply(Greeting.Pass) == null && Greeting.Question().Length == 17, "greeting steps");

var fit = new JieLi();
Check(fit.Set(Setting.Noise, 2) == null, "no noise change before the earbuds have listed their modes");
var noise = Bytes("FE DC BA 00 07 00 2C 00 01 FF 0A 0D 01 40 00 40 00 40 00 40 00 1D 0E 03 00 40 00 40 00 40 00 40 00 01 40 00 40 00 40 00 40 00 02 40 00 40 00 20 00 20 00 EF");
Check(fit.Feed(noise[..20]).Count == 0 && fit.Feed(noise[20..]).SequenceEqual([(Setting.Noise, (byte)1)]), "noise control, cut in half");
Check(fit.Set(Setting.Noise, 2)![8..].SequenceEqual(Bytes("FF 0A 0D 02 40 00 40 00 20 00 20 00 EF")), "transparency with the strength they listed");
Check(fit.Feed(Bytes("FE 01 02 FE DC BA 00 C1 00 13 00 01 04 00 E4 5F 00 02 04 02 02 05 02 07 06 05 D6 00 00 EF")).SequenceEqual([(Setting.Battery, (byte)95), (Setting.Left, (byte)100), (Setting.Right, (byte)95), (Setting.Game, (byte)1)]), "both batteries, one earbud charging, and game mode");
Check(fit.Feed(Bytes("FE DC BA 00 C1 00 07 00 06 04 00 00 5A 00 EF")).SequenceEqual([(Setting.Battery, (byte)90), (Setting.Left, (byte)0), (Setting.Right, (byte)90)]), "the left earbud is away");
Check(fit.Feed(Bytes("FE DC BA 80 FF 00 03 7B 10 02 EF")).SequenceEqual([(Setting.Spatial, (byte)1)]) && fit.Set(Setting.Spatial, 0)![^3..].SequenceEqual(Bytes("10 01 EF")), "spatial audio");
Check(fit.Feed(Bytes("FE DC BA 80 FF 00 03 81 1D 02 EF FE DC BA 80 FF 00 03 82 21 02 EF")).SequenceEqual([(Setting.InEar, (byte)1)]) && fit.Ask(Setting.InEar)![^3..].SequenceEqual(Bytes("1D 00 EF")), "in-ear detection, and a command it doesn't know");
Check(new Soundpeats().Ask(Setting.Spatial) == null && new Soundpeats().Set(Setting.Spatial, 1) == null, "no spatial audio on SOUNDPEATS");
Check(fit.Feed(Bytes("FE DC BA 80 FF 00 03 07 0A 01 EF FE DC BA 00 FF 00 02 00 07 EF")).SequenceEqual([(Setting.DualDevice, (byte)0)]), "dual device");
Check(fit.Feed(Bytes("FE DC BA 80 09 00 0D 13 FF 0A 0D 00 40 00 40 00 40 00 40 00 EF")).SequenceEqual([(Setting.Noise, (byte)0)]), "notice after a change");
Check(fit.Feed(Bytes("FE DC BA 00 07 00 04 01 05 FF 0D EF FE DC BA 00 C1 00 04 00 01 FF 00 EF")).Count == 0, "a refusal and a broken list");
Check(fit.Ask(Setting.Movie) == null && fit.Set(Setting.Game, 1)![^4..].SequenceEqual(Bytes("02 05 02 EF")), "no movie mode, game on");
byte first = fit.Ask(Setting.Battery)![7], second = fit.Ask(Setting.Battery)![7];
Check(second == first + 1, "a new counter each time, or the earbuds ignore it");
Check(JieLi.AddressIn(Bytes("41 37 00 BC 8F 9E E9 F8 CB 00")) == 0x112233445566 && JieLi.AddressIn([1, 2]) == 0, "address in a broadcast");

Check(new JieLi(oneBattery: true).Feed(Bytes("FE DC BA 00 C1 00 07 00 06 04 00 5A 00 00 EF")).SequenceEqual([(Setting.Battery, (byte)90)]), "headphones have one battery");

var pods = new Bluetrum();
Check(pods.Ask(Setting.Battery)!.SequenceEqual(Bytes("00 27 01 00 04 FE 00 01 00")) && pods.Set(Setting.Noise, 1)!.SequenceEqual(Bytes("01 2C 01 00 01 01")), "FreePods 4 frames");
Check(pods.Set(Setting.Game, 1)!.SequenceEqual(Bytes("02 25 01 00 01 01")) && pods.Set(Setting.DualDevice, 0)!.SequenceEqual(Bytes("03 33 01 00 03 01 01 00")) && pods.Ask(Setting.Spatial) == null, "changes");
var pods4 = Bytes("00 27 02 00 12 FE 02 09 00 01 03 32 1E 49 02 04 00 04 00 00 0C 01 02");
Check(pods.Feed(pods4[..11]).Count == 0 && pods.Feed(pods4[11..]).SequenceEqual([(Setting.Battery, (byte)30), (Setting.Left, (byte)50), (Setting.Right, (byte)30), (Setting.Noise, (byte)2)]), "FreePods 4, cut in half");
Check(pods.Feed(Bytes("FF 99 00 2C 02 00 01 00 05 28 03 00 03 0C 01 01")).SequenceEqual([(Setting.Noise, (byte)1)]), "junk, an accepted change, and the notice after it");
Check(pods.Feed(Bytes("01 27 02 00 04 01 09 32 1E 02 27 02 10 01 08 03 27 02 00 03 0C 01 07")).Count == 0, "a broken list, a part, and an unknown mode");
Check(pods.Feed(Bytes("04 27 02 00 07 FE 02 01 00 0C 01 00")).Count == 0, "no noise control on a model that says it has none");

foreach (var name in new[] { "FreePods 3C", "FreePods Pro+", "AirBuds 4", "SpaceBuds", "SpaceBuds Fit", "SpaceBuds 2", "SpaceBuds 2i", "SpaceBuds Neo", "SpaceBuds Neo+",
    "SpaceBuds Air+", "OpenSnap Air", "OpenSnap HAYATO", "OpenSnap N2", "OpenSnap N3", "OpenSnap 2", "OpenArc Air", "Necklace Lite", "Necklace 5",
    "BoomPop Air", "BoomPop Air+", "BoomPop Lite", "BoomPop2", "BoomPop2S", "BoomPop Pro" })
    Check(Oraimo.HasBluetrumChip("oraimo " + name) == false, name);
foreach (var name in new[] { "FreePods 4", "FreePods Lite", "FreePods Neo", "SpacePods", "SpaceBuds Air", "SpaceBuds Air 2", "SpaceBuds Lite", "SpaceBuds Lite 2",
    "SpaceBuds Lite 2+", "SpaceBuds MOCO", "SpaceBuds Z", "SpaceBuds N", "SpaceBuds Pro", "SpaceBuds Pro 2", "Riff 2", "OpenSnap", "OpenSnap N",
    "OpenCirclet 2", "OpenArc", "SpaceArc", "Necklace Neo", "BoomPop 3", "BoomPop N", "OpenLoop" })
    Check(Oraimo.HasBluetrumChip("oraimo " + name) == true, name);
foreach (var name in new[] { "SOUNDPEATS Space Pro", "oraimo Watch 6 Nano", "oraimo SpaceBox Pro", "Necklace" }) Check(Oraimo.HasBluetrumChip(name) == null, name);

static string? Newer(string tag, string current) => Update.Newer(tag, new(current))?.ToString();
Check(Newer("v1.10", "1.9.0.0") == "1.10" && Newer("v1.2.1", "1.2.0.0") == "1.2.1", "newer releases");
Check(Newer("v1.3", "1.3.0.0") == null && Newer("v1.2.1", "1.3.0.0") == null, "same and older releases");
Check(Newer("latest", "1.3.0.0") == null && Newer("vNext", "1.3.0.0") == null, "tags without a version");
Console.WriteLine("checks passed");
