// Replays bytes captured from the real headphones. Run by build.sh.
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
print("protocol check passed")
