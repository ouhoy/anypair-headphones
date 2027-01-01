// Replays bytes captured from real headphones: a Space Pro, an H3 (recorded by OpenPeats and PairFree) and oraimo
// SpaceBuds Fit. Also checks how releases are compared. Run by build.sh.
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
check(same(fit.feed(bytes("FE 01 02") + adv), [(.battery, 95), (.left, 100), (.right, 95), (.game, 1)]), "both batteries, one earbud charging, and game mode")
check(same(fit.feed(bytes("FE DC BA 00 C1 00 07 00 06 04 00 00 5A 00 EF")), [(.battery, 90), (.left, 0), (.right, 90)]), "the left earbud is away")
check(same(fit.feed(bytes("FE DC BA 80 FF 00 03 7B 10 02 EF")), [(.spatial, 1)]) && fit.set(.spatial, 0)?.suffix(3) == [0x10, 1, 0xEF], "spatial audio")
check(same(fit.feed(bytes("FE DC BA 80 FF 00 03 81 1D 02 EF FE DC BA 80 FF 00 03 82 21 02 EF")), [(.inEar, 1)]) && fit.ask(.inEar)?.suffix(3) == [0x1D, 0, 0xEF], "in-ear detection, and a command it doesn't know")
check(Soundpeats().ask(.spatial) == nil && Soundpeats().set(.spatial, 1) == nil, "no spatial audio on SOUNDPEATS")
check(same(fit.feed(bytes("FE DC BA 80 FF 00 03 07 0A 01 EF FE DC BA 00 FF 00 02 00 07 EF")), [(.dualDevice, 0)]), "dual device")
check(fit.feed(bytes("FE DC BA 80 09 00 0D 13 FF 0A 0D 00 40 00 40 00 40 00 40 00 EF")).first?.value == 0, "notice after a change")
check(fit.feed(bytes("FE DC BA 00 07 00 04 01 05 FF 0D EF FE DC BA 00 C1 00 04 00 01 FF 00 EF")).isEmpty, "a refusal and a broken list")
check(fit.ask(.movie) == nil && fit.set(.game, 1)?.suffix(4) == [2, 5, 2, 0xEF], "no movie mode, game on")

check(newerVersion("v1.10", than: "1.9") == "1.10" && newerVersion("v1.2.1", than: "1.2") == "1.2.1", "newer releases")
check(newerVersion("v1.3", than: "1.3") == nil && newerVersion("v1.2.1", than: "1.3") == nil, "same and older releases")
check(newerVersion("latest", than: "1.3") == nil && newerVersion("vNext", than: "1.3") == nil, "tags without a version")
print("checks passed")
