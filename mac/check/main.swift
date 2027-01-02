// Replays bytes captured from real headphones: a Space Pro, an H3 (recorded by OpenPeats and PairFree), oraimo SpaceBuds
// Fit, oraimo FreePods 4 (recorded by omarchy-oraimo-freepods) and Nothing and CMF pairs (recorded by PairFree's users). Also checks how releases are compared. Run by build.sh.
import Foundation

func check(_ ok: Bool, _ what: String) { precondition(ok, what) }

check(frame(Setting.noise.setOpcode, [1]) == [0xFF, 4, 0, 1, 0, 0x0A, 3, 0x11, 1], "set noise frame")
check(Setting.movie.setOpcode == 0x28 && Setting.dualDevice.setOpcode == 0x15, "set opcodes")

let battery60: [UInt8] = [0xFF, 4, 0, 2, 0, 0x0A, 0x83, 0x06, 0, 0x3C]
let dualOn: [UInt8] = [0xFF, 4, 0, 2, 0, 0x0A, 0x83, 0x14, 0, 1]
let firmware: [UInt8] = [0xFF, 4, 0, 3, 0, 0x0A, 0x83, 0x09, 0x5A, 0x4B, 0x4C]

var r = Soundpeats()
let glued = r.feed([0x00, 0xFF, 0x12] + battery60 + firmware + dualOn)
check(glued.map(\.setting) == [.battery, .dualDevice] && glued.map(\.value) == [60, 1], "glued frames with junk")
check(r.feed(Array(battery60[..<7])).isEmpty, "half a frame yields nothing")
check(r.feed(Array(battery60[7...])).first?.value == 60, "rest of the frame completes it")

let h3Transparency: [UInt8] = [0xFF, 3, 0, 2, 0, 0x0A, 0x83, 0x10, 0, 2]
let h3BatteryUnknown: [UInt8] = [0xFF, 3, 0, 2, 0, 0x0A, 0x83, 0x06, 0, 0xFF]
let h3 = r.feed(h3BatteryUnknown + h3Transparency)
check(h3.map(\.setting) == [.noise] && h3.map(\.value) == [2], "H3 replies, without its unknown battery")

func bytes(_ hex: String) -> [UInt8] { hex.split(separator: " ").map { UInt8($0, radix: 16)! } }
func same(_ a: [(setting: Setting, value: UInt8)], _ b: [(Setting, UInt8)]) -> Bool { a.map(\.setting) == b.map(\.0) && a.map(\.value) == b.map(\.1) }

// greetings recorded from SpaceBuds Neo (spacebuds-ctl) and a HOCO EQ34 (OpenRCSP)
check(Greeting.answer(bytes("DD 74 2B 3E 96 13 1D E7 3A 01 48 F8 6D 20 3C AB")) == bytes("31 D2 89 04 D9 F4 04 CD 8B 4D C8 BC 46 43 AE 5D"), "greeting answer")
check(Greeting.answer(bytes("AB B2 CD C6 9B B4 54 11 0E 82 74 41 21 3D DC 87")) == bytes("61 72 1F 97 C8 69 52 3C CC E0 93 D7 F8 49 CA 02"), "greeting answer 2")
check(Greeting.reply(to: [1] + Array(repeating: 9, count: 16)) == Greeting.pass && Greeting.reply(to: Greeting.pass) == nil, "greeting steps")

var fit = JieLi()
check(fit.set(.noise, 2) == nil, "no noise change before the earbuds have listed their modes")
let noise = bytes("FE DC BA 00 07 00 2C 00 01 FF 0A 0D 01 40 00 40 00 40 00 40 00 1D 0E 03 00 40 00 40 00 40 00 40 00 01 40 00 40 00 40 00 40 00 02 40 00 40 00 20 00 20 00 EF")
check(fit.feed(Array(noise[..<20])).isEmpty && same(fit.feed(Array(noise[20...])), [(.noise, 1)]), "noise control, cut in half")
check(fit.set(.noise, 2)?.dropFirst(8) == bytes("FF 0A 0D 02 40 00 40 00 20 00 20 00 EF")[...], "transparency with the strength they listed")
let adv = bytes("FE DC BA 00 C1 00 13 00 01 04 00 E4 5F 00 02 04 02 02 05 02 07 06 05 D6 00 00 EF")
check(same(fit.feed(bytes("FE 01 02") + adv), [(.battery, 95), (.left, 0x80 + 100), (.right, 95), (.chargingCase, 0), (.game, 1)]), "both batteries, one earbud charging, and game mode")
check(same(fit.feed(bytes("FE DC BA 00 C1 00 07 00 06 04 00 00 5A 00 EF")), [(.battery, 90), (.left, 0), (.right, 90), (.chargingCase, 0)]), "the left earbud is away")
check(same(fit.feed(bytes("FE DC BA 80 FF 00 03 7B 10 02 EF")), [(.spatial, 1)]) && fit.set(.spatial, 0)?.suffix(3) == [0x10, 1, 0xEF], "spatial audio")
check(same(fit.feed(bytes("FE DC BA 80 FF 00 03 81 1D 02 EF FE DC BA 80 FF 00 03 82 21 02 EF")), [(.inEar, 1)]) && fit.ask(.inEar)?.suffix(3) == [0x1D, 0, 0xEF], "in-ear detection, and a command it doesn't know")
check(Soundpeats().ask(.spatial) == nil && Soundpeats().set(.spatial, 1) == nil, "no spatial audio on SOUNDPEATS")
check(same(fit.feed(bytes("FE DC BA 80 FF 00 03 07 0A 01 EF FE DC BA 00 FF 00 02 00 07 EF")), [(.dualDevice, 0)]), "dual device")
check(fit.feed(bytes("FE DC BA 80 09 00 0D 13 FF 0A 0D 00 40 00 40 00 40 00 40 00 EF")).first?.value == 0, "notice after a change")
check(fit.feed(bytes("FE DC BA 00 07 00 04 01 05 FF 0D EF FE DC BA 00 C1 00 04 00 01 FF 00 EF")).isEmpty, "a refusal and a broken list")
check(fit.ask(.movie) == nil && fit.set(.game, 1)?.suffix(4) == [2, 5, 2, 0xEF], "no movie mode, game on")

var boomPop = JieLi(oneBattery: true)
check(same(boomPop.feed(bytes("FE DC BA 00 C1 00 07 00 06 04 00 5A 00 00 EF")), [(.battery, 90)]), "headphones have one battery")
check(same(Bluetrum.battery([0x80 + 20], oneBattery: true), [(.battery, 0x80 + 20)]) && same(Bluetrum.battery([0, 55], oneBattery: true), [(.battery, 55)]) && Bluetrum.battery([0, 0, 50], oneBattery: false).isEmpty, "short battery answers")

var pods = Bluetrum()
check(pods.ask(.battery) == bytes("00 27 01 00 04 FE 00 01 00") && pods.set(.noise, 1) == bytes("01 2C 01 00 01 01"), "FreePods 4 frames")
check(pods.set(.game, 1) == bytes("02 25 01 00 01 01") && pods.set(.dualDevice, 0) == bytes("03 33 01 00 03 01 01 00") && pods.ask(.spatial) == nil, "changes")
let pods4 = bytes("00 27 02 00 12 FE 02 09 00 01 03 32 1E 49 02 04 00 04 00 00 0C 01 02")
check(pods.feed(Array(pods4[..<11])).isEmpty && same(pods.feed(Array(pods4[11...])), [(.battery, 30), (.left, 50), (.right, 30), (.chargingCase, 73), (.noise, 2)]), "FreePods 4, cut in half")
check(same(pods.feed(bytes("FF 99 00 2C 02 00 01 00 05 28 03 00 03 0C 01 01")), [(.noise, 1)]), "junk, an accepted change, and the notice after it")
check(pods.feed(bytes("01 27 02 00 04 01 09 32 1E 02 27 02 10 01 08 03 27 02 00 03 0C 01 07")).isEmpty, "a broken list, a part, and an unknown mode")
check(pods.feed(bytes("04 27 02 00 07 FE 02 01 00 0C 01 00")).isEmpty, "no noise control on a model that says it has none")

let jieLi = ["FreePods 3C", "FreePods Pro+", "AirBuds 4", "SpaceBuds", "SpaceBuds Fit", "SpaceBuds 2", "SpaceBuds 2i", "SpaceBuds Neo", "SpaceBuds Neo+",
    "SpaceBuds Air+", "OpenSnap Air", "OpenSnap HAYATO", "OpenSnap N2", "OpenSnap N3", "OpenSnap 2", "OpenArc Air", "Necklace Lite", "Necklace 5",
    "BoomPop Air", "BoomPop Air+", "BoomPop Lite", "BoomPop2", "BoomPop2S", "BoomPop Pro"]
let bluetrum = ["FreePods 4", "FreePods Lite", "FreePods Neo", "SpacePods", "SpaceBuds Air", "SpaceBuds Air 2", "SpaceBuds Lite", "SpaceBuds Lite 2",
    "SpaceBuds Lite 2+", "SpaceBuds MOCO", "SpaceBuds Z", "SpaceBuds N", "SpaceBuds Pro", "SpaceBuds Pro 2", "Riff 2", "OpenSnap", "OpenSnap N",
    "OpenCirclet 2", "OpenArc", "SpaceArc", "Necklace Neo", "BoomPop 3", "BoomPop N", "OpenLoop"]
for name in jieLi { check(Oraimo.hasBluetrumChip("oraimo " + name) == false, name) }
for name in bluetrum { check(Oraimo.hasBluetrumChip("oraimo " + name) == true, name) }

var ear = NothingEar(name: "Nothing Ear (2)")
check(ear.ask(.battery) == bytes("55 60 01 07 C0 00 00 00 6D 1F"), "Nothing frame, with its checksum")
_ = (ear.ask(.game), ear.ask(.dualDevice))
check(ear.ask(.noise) == bytes("55 60 01 1E C0 01 00 03 03 9D E9"), "the question about noise control")
_ = ear.ask(.inEar)
check(ear.set(.noise, 2) == bytes("55 60 01 0F F0 03 00 05 01 07 00 FB 47"), "transparency")
let transparency = bytes("55 20 01 1E 40 06 00 03 01 07 00 02 04 00 11 BA")
check(ear.feed(Array(transparency[..<9])).isEmpty && same(ear.feed(Array(transparency[9...])), [(.noise, 2)]), "a CMF Buds 2 Plus, cut in half")
check(ear.set(.noise, 1)?[8..<11] == [1, 4, 0] && ear.set(.noise, 0)?[8..<11] == [1, 5, 0], "noise cancellation as strong as it was: adaptive")
/// A reply as they send it, with a wrong checksum like CMF's. PairFree's reports have just the command and the data.
func reply(_ command: String, _ data: String, control: String = "60") -> [UInt8] {
    let data = bytes(data)
    return bytes("55 \(control) 01 \(command)") + [UInt8(data.count), 0, 9] + data + [0, 0]
}
check(same(ear.feed([0x55, 0] + reply("07 40", "03 02 46 03 4B 04 8A") + reply("1E 40", "02 01 00 01 07 00")), [(.battery, 70), (.left, 70), (.right, 75), (.chargingCase, 0x80 + 10), (.noise, 2)]), "CMF Buds 2a after junk, with the case charging")
check(same(ear.feed(reply("07 40", "01 03 64")), [(.battery, 100), (.left, 0), (.right, 100), (.chargingCase, 0)]), "Ear (3) with just the right earbud")
check(same(ear.feed(reply("01 E0", "01 06 32")), [(.battery, 50)]), "Headphone (1) has one battery")
check(same(ear.feed(reply("0E 40", "09 01 01 02 01 07 01 09 01 0A 01 0B 00 0E 01 12 01 15 01") + reply("41 40", "02") + reply("27 40", "01") + reply("4F 40", "00 00")), [(.inEar, 1), (.game, 0), (.dualDevice, 1), (.spatial, 0)]), "the switches of an Ear (3)")
check(ear.set(.spatial, 1)?[5..<10] == [2, 0, 8, 1, 0], "head tracking stays as it was")
check(ear.feed(reply("0E 40", "08 07 00 09 00 0A 00 0C 00 0E 00 0F 00 15 00 16 00") + reply("41 40", "", control: "63") + reply("0F 70", "")).isEmpty, "no in-ear detection on CMF Buds 2a, a refusal, and an accepted change")
check(ear.feed(reply("07 40", "", control: "62")).isEmpty && ear.ask(.battery)?[3..<5] == [0x01, 0xF0] && ear.ask(.battery)?[3..<5] == [0x07, 0xC0], "activated when they ask for it")
var one = NothingEar(name: "Nothing ear (1)"), buds2a = NothingEar(name: "CMF Buds 2a")
check(one.ask(.battery) == bytes("55 40 01 07 C0 00 00 00"), "Ear (1) takes no checksum")
check(buds2a.ask(.spatial) == nil && one.ask(.movie) == nil && one.hello() == bytes("55 40 01 01 C0 00 00 01"), "what they don't have, and the hello")
for name in ["Nothing ear (1)", "Ear (2)", "Nothing Ear", "Nothing Ear (open)", "Nothing Headphone (1)", "CMF Buds Pro 2", "CMF Headphone Pro", "CMF Neckband Pro", "CMF Clip Pro", "Buds Pro"] {
    check(headphoneLanguage(name) is NothingEar, name)
}
for name in ["Nothing Phone (2)", "CMF Watch Pro", "CMF Phone 1", "Galaxy Buds Pro", "WH-1000XM5", "Abdallah’s AirPods"] { check(headphoneLanguage(name) == nil, name) }
check(headphoneLanguage("SOUNDPEATS Space Pro") is Soundpeats && headphoneLanguage("oraimo FreePods 4") is Bluetrum && headphoneLanguage("oraimo SpaceBuds Fit") is JieLi, "the other brands")
for name in ["SOUNDPEATS Space Pro", "oraimo Watch 6 Nano", "oraimo SpaceBox Pro", "Necklace"] { check(Oraimo.hasBluetrumChip(name) == nil, name) }

check(newerVersion("v1.10", than: "1.9") == "1.10" && newerVersion("v1.2.1", than: "1.2") == "1.2.1", "newer releases")
check(newerVersion("v1.3", than: "1.3") == nil && newerVersion("v1.2.1", than: "1.3") == nil, "same and older releases")
check(newerVersion("latest", than: "1.3") == nil && newerVersion("vNext", than: "1.3") == nil, "tags without a version")
print("checks passed")
