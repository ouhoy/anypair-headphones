// What Nothing and CMF headphones and earbuds understand. All of them share these commands. Worked out from nada
// (github.com/chukfinley/nada) and nadamas (github.com/ezvk/nadamas), both MIT, which were used with real pairs, and from
// PairFree's notes and its owners' recordings. Every message:
//   55 <control, 2 bytes> <command, 2 bytes> <len, 2 bytes> <counter> <data> <checksum, 2 bytes>
// Two-byte numbers have their low byte first. C0xx asks, F0xx changes and E0xx is a notice. A reply has its question's
// command without the top bit, so C007 is answered with 4007, and its control byte ends in 0 if all is well.
struct NothingEar: Language {
    /// Their own serial port service, and the channel it's usually on.
    static let service: [UInt8] = [0xAE, 0xAC, 0x4A, 0x03, 0xDF, 0xF5, 0x49, 0x8F, 0x84, 0x3A, 0x34, 0x48, 0x7C, 0xF1, 0x33, 0xEB]
    static let channel: UInt8 = 15

    private static let questions: [Setting: UInt8] = [.battery: 0x07, .game: 0x41, .noise: 0x1E, .dualDevice: 0x27, .spatial: 0x4F, .inEar: 0x0E]
    private let hasChecksum: Bool, hasSpatialAudio: Bool
    private var counter: UInt8 = 0
    private var buffer: [UInt8] = []
    private var needsActivating = false
    /// How strong noise cancellation was last: 1 high, 2 mid, 3 low, 4 adaptive. Turning it on means picking one.
    private var strength: UInt8 = 1
    private var headTracking: [UInt8] = [] // some models send it after Spatial Audio, and want it back

    init(name: String) {
        hasChecksum = !name.lowercased().contains("ear (1)")
        hasSpatialAudio = !["cmf buds", "cmf buds pro", "cmf buds 2a"].contains(name.lowercased()) // they say it's off, but don't have it
    }

    /// Nothing also makes phones and watches.
    static func made(_ name: String) -> Bool {
        let name = name.lowercased()
        return name.hasPrefix("ear (") || name == "buds pro" || ["nothing ", "cmf "].contains(where: name.contains)
            && ["ear", "buds", "headphone", "neckband", "clip"].contains(where: name.contains)
    }

    private mutating func frame(_ kind: UInt8, _ command: UInt8, _ data: [UInt8] = []) -> [UInt8] {
        defer { counter = (counter + 1) % 254 }
        let bytes = [0x55, hasChecksum ? 0x60 : 0x40, 0x01, command, kind, UInt8(data.count), 0, counter] + data
        guard hasChecksum else { return bytes }
        var sum: UInt16 = 0xFFFF // CRC-16/MODBUS
        for byte in bytes {
            sum ^= UInt16(byte)
            for _ in 0..<8 { sum = sum & 1 == 1 ? sum >> 1 ^ 0xA001 : sum >> 1 }
        }
        return bytes + [UInt8(sum & 0xFF), UInt8(sum >> 8)]
    }

    /// Most models want to be asked for their version before anything else.
    mutating func hello() -> [UInt8]? { frame(0xC0, 0x01) }

    mutating func ask(_ setting: Setting) -> [UInt8]? {
        if needsActivating {
            needsActivating = false
            return frame(0xF0, 0x01) // instead of this question, which gets asked again
        }
        guard let command = Self.questions[setting], setting != .spatial || hasSpatialAudio else { return nil }
        return frame(0xC0, command, setting == .noise ? [3] : [])
    }

    mutating func set(_ setting: Setting, _ value: UInt8) -> [UInt8]? {
        switch setting {
        case .game: frame(0xF0, 0x40, [value == 1 ? 1 : 2])
        case .noise: frame(0xF0, 0x0F, [1, value == 0 ? 5 : value == 2 ? 7 : strength, 0])
        case .dualDevice: frame(0xF0, 0x1A, [value])
        case .spatial: frame(0xF0, 0x52, [value] + headTracking)
        case .inEar: frame(0xF0, 0x04, [1, 1, value])
        default: nil
        }
    }

    mutating func feed(_ bytes: [UInt8]) -> [(setting: Setting, value: UInt8)] {
        buffer += bytes
        var replies: [(setting: Setting, value: UInt8)] = []
        while let start = buffer.firstIndex(of: 0x55) {
            buffer.removeFirst(start)
            guard buffer.count >= 8 else { return replies }
            let control = buffer[1], length = Int(buffer[5]) + Int(buffer[6]) << 8
            guard buffer[2] & 0x0F == 1, length <= 1024 else { buffer.removeFirst(); continue }
            // Their checksums aren't checked: CMF earbuds send ones that are wrong.
            let size = 8 + length + (control & 0x20 == 0 ? 0 : 2)
            guard buffer.count >= size else { return replies }
            let (command, kind, data) = (buffer[3], buffer[4], Array(buffer[8..<(8 + length)]))
            buffer.removeFirst(size)
            if control & 0x1F == 2 { needsActivating = true }
            if control & 0x1F == 0 { read(kind, command, data, &replies) }
        }
        buffer = []
        return replies
    }

    private mutating func read(_ kind: UInt8, _ command: UInt8, _ data: [UInt8], _ replies: inout [(setting: Setting, value: UInt8)]) {
        func pairs(from start: Int, each size: Int) -> [(UInt8, UInt8)] { stride(from: start, through: data.count - size, by: size).map { (data[$0], data[$0 + 1]) } }
        switch (kind, command) {
        case (0x40, 0x07), (0xE0, 0x01): // how many, then each part and its level. A part that's away isn't there.
            let levels = Dictionary(pairs(from: 1, each: 2), uniquingKeysWith: { $1 })
            replies += levels[6].map { batteries($0) } ?? batteries(levels[2] ?? 0, levels[3] ?? 0, levels[4] ?? 0)
        case (0x40, 0x1E), (0xE0, 0x03): // 1 is the mode, and 2 the strength it goes back to
            for (type, value) in pairs(from: 0, each: 3) {
                if (1...4).contains(value) { strength = value }
                if type == 1, (1...8).contains(value) { replies.append((.noise, value == 5 ? 0 : value == 7 ? 2 : 1)) }
            }
        case (0x40, 0x0E): // how many, then each feature and whether it's on
            if let inEar = pairs(from: 1, each: 2).first(where: { $0.0 == 1 }) { replies.append((.inEar, inEar.1 == 0 ? 0 : 1)) }
        case (0x40, 0x41) where data.first == 1 || data.first == 2: replies.append((.game, data[0] == 1 ? 1 : 0))
        case (0x40, 0x27) where !data.isEmpty: replies.append((.dualDevice, data[0] == 0 ? 0 : 1))
        case (0x40, 0x4F) where !data.isEmpty:
            headTracking = Array(data.dropFirst())
            replies.append((.spatial, data[0] == 0 ? 0 : 1)) // above 1 it's a kind of Spatial Audio, such as for movies
        default: break
        }
    }
}
