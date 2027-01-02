/// How one brand's headphones are asked about a setting, and how one is changed. Values are always: battery in percent,
/// with the top bit on while it charges, noise control 0 off, 1 noise cancellation, 2 transparency, and the rest 0 or 1.
/// Nil means the brand doesn't have it.
protocol Language {
    /// Sent once, before anything else.
    mutating func hello() -> [UInt8]?
    mutating func ask(_ setting: Setting) -> [UInt8]?
    mutating func set(_ setting: Setting, _ value: UInt8) -> [UInt8]?
    /// Splits what arrives into replies; they can arrive glued together or cut in half.
    mutating func feed(_ bytes: [UInt8]) -> [(setting: Setting, value: UInt8)]
}
extension Language { mutating func hello() -> [UInt8]? { nil } }

/// Nil if this app can't control them.
func headphoneLanguage(_ name: String) -> Language? {
    switch Oraimo.hasBluetrumChip(name) {
    case true?: Bluetrum(oneBattery: Oraimo.hasOneBattery(name))
    case false?: JieLi(oneBattery: Oraimo.hasOneBattery(name))
    case nil: NothingEar.made(name) ? NothingEar(name: name) : name.uppercased().contains("SOUNDPEATS") ? Soundpeats() : nil
    }
}

/// Earbuds send a level for each of them and for the case, with the top bit on while it charges. 0 is one that's away, or
/// a case that says nothing. The battery is the lowest of both earbuds, or the only one headphones have.
func batteries(_ levels: UInt8...) -> [(setting: Setting, value: UInt8)] {
    let levels = levels.map { (1...100).contains($0 & 0x7F) ? $0 : 0 }
    guard let lowest = levels.prefix(2).filter({ $0 > 0 }).min(by: { $0 & 0x7F < $1 & 0x7F }) else { return [] }
    return levels.count == 1 ? [(.battery, lowest)] : [(.battery, lowest), (.left, levels[0]), (.right, levels[1]), (.chargingCase, levels[2])]
}

// SOUNDPEATS control frames, as confirmed on a Space Pro (firmware ZKLXSPACEPRO_20250701_v1.0.17). Most other
// models use the same ones and just don't answer for a setting they lack:
//   send   FF 04 00 <len> 00 0A 03 <op> <payload>
//   reply  FF 04 00 <len> 00 0A 83 <op> 00 <value>
// The set opcode is always get + 1, and a set is answered with the *get* reply. The second byte of a reply can
// be 03 (H3), and a battery of FF means "unknown".

enum Setting: UInt8, CaseIterable {
    case battery = 0x06, game = 0x0E, noise = 0x10, dualDevice = 0x14, movie = 0x27
    case spatial = 0xF0, inEar = 0xF1, left = 0xF2, right = 0xF3, chargingCase = 0xF4 // not SOUNDPEATS; the last three are batteries
    var setOpcode: UInt8 { rawValue + 1 }
}

func frame(_ opcode: UInt8, _ payload: [UInt8] = []) -> [UInt8] {
    [0xFF, 0x04, 0x00, UInt8(payload.count), 0x00, 0x0A, 0x03, opcode] + payload
}

struct Soundpeats: Language {
    private var buffer: [UInt8] = []

    func ask(_ setting: Setting) -> [UInt8]? { setting.rawValue < 0xF0 ? frame(setting.rawValue) : nil }
    func set(_ setting: Setting, _ value: UInt8) -> [UInt8]? { setting.rawValue < 0xF0 ? frame(setting.setOpcode, [value]) : nil }

    mutating func feed(_ bytes: [UInt8]) -> [(setting: Setting, value: UInt8)] {
        buffer += bytes
        var replies: [(setting: Setting, value: UInt8)] = []
        while let start = buffer.firstIndex(of: 0xFF) {
            buffer.removeFirst(start)
            guard buffer.count >= 8 else { return replies }
            guard buffer[4] == 0x00, buffer[5] == 0x0A else { buffer.removeFirst(); continue }
            let size = 8 + Int(buffer[3])
            guard buffer.count >= size else { return replies }
            let f = Array(buffer[..<size])
            buffer.removeFirst(size)
            if f[6] == 0x83, size == 10, f[8] == 0, let s = Setting(rawValue: f[7]), s != .battery || f[9] <= 100 {
                replies.append((s, f[9]))
            }
        }
        buffer = []
        return replies
    }
}
