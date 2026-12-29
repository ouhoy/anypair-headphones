// Replays bytes captured from real headphones: a Space Pro, and an H3 (recorded by OpenPeats and PairFree). Also checks
// how releases are compared. Run by build.sh.
import Foundation

func check(_ ok: Bool, _ what: String) { precondition(ok, what) }

check(frame(Setting.noise.setOpcode, [1]) == [0xFF, 4, 0, 1, 0, 0x0A, 3, 0x11, 1], "set noise frame")
check(Setting.movie.setOpcode == 0x28 && Setting.dualDevice.setOpcode == 0x15, "set opcodes")

let battery60: [UInt8] = [0xFF, 4, 0, 2, 0, 0x0A, 0x83, 0x06, 0, 0x3C]
let dualOn: [UInt8] = [0xFF, 4, 0, 2, 0, 0x0A, 0x83, 0x14, 0, 1]
let firmware: [UInt8] = [0xFF, 4, 0, 3, 0, 0x0A, 0x83, 0x09, 0x5A, 0x4B, 0x4C]

var r = FrameReader()
let glued = r.feed([0x00, 0xFF, 0x12] + battery60 + firmware + dualOn)
check(glued.map(\.setting) == [.battery, .dualDevice] && glued.map(\.value) == [60, 1], "glued frames with junk")
check(r.feed(Array(battery60[..<7])).isEmpty, "half a frame yields nothing")
check(r.feed(Array(battery60[7...])).first?.value == 60, "rest of the frame completes it")

let h3Transparency: [UInt8] = [0xFF, 3, 0, 2, 0, 0x0A, 0x83, 0x10, 0, 2]
let h3BatteryUnknown: [UInt8] = [0xFF, 3, 0, 2, 0, 0x0A, 0x83, 0x06, 0, 0xFF]
let h3 = r.feed(h3BatteryUnknown + h3Transparency)
check(h3.map(\.setting) == [.noise] && h3.map(\.value) == [2], "H3 replies, without its unknown battery")

func newer(_ page: String, than current: String) -> String? { newerVersion(at: URL(string: "https://github.com/x/y/releases/" + page), than: current) }
check(newer("tag/v1.10", than: "1.9") == "1.10" && newer("tag/v1.2.1", than: "1.2") == "1.2.1", "newer releases")
check(newer("tag/v1.3", than: "1.3") == nil && newer("tag/v1.2.1", than: "1.3") == nil, "same and older releases")
check(newer("latest", than: "1.3") == nil && newer("tag/vNext", than: "1.3") == nil, "pages without a version")
print("checks passed")
