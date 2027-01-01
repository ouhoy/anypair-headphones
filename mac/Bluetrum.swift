// oraimo's models have one of two kinds of chip, and each kind understands its own commands: JieLi (JieLi.swift) and
// Bluetrum, whose "AB Mate" commands are below.

enum Oraimo {
    // How the names of each kind start, without spaces. The longest match counts, so a new model goes with its family.
    // From the list in github.com/0xKernelEclipse/oraimo-sound-desktop (MIT) and the model numbers in oraimo's shop.
    // Speakers aren't here.
    private static let jieLi = ["airbuds", "boompop", "freepods3", "freepodspro", "necklace", "openarcair", "opensnap2", "opensnapair",
        "opensnaphayato", "opensnapn2", "opensnapn3", "spacebuds", "spacebudsair+", "spacebudsneo"]
    private static let bluetrum = ["boompop3", "boompopn", "freepods", "necklaceneo", "openarc", "opencirclet", "openloop", "opensnap", "riff",
        "spacearc", "spacebudsair", "spacebudslite", "spacebudsmoco", "spacebudsn", "spacebudspro", "spacebudsz", "spacepods"]

    /// Nil if it isn't one of oraimo's headphones.
    static func hasBluetrumChip(_ name: String) -> Bool? {
        let name = name.lowercased().filter { $0 != " " }
        guard name.contains("oraimo") else { return nil }
        func longest(_ models: [String]) -> Int { models.filter(name.contains).map(\.count).max() ?? 0 }
        let (a, b) = (longest(jieLi), longest(bluetrum))
        return a == 0 && b == 0 ? nil : b > a
    }

    /// Headphones and neckbands have one battery, not one in each earbud.
    static func hasOneBattery(_ name: String) -> Bool {
        let name = name.lowercased()
        return ["boompop", "necklace", "openloop"].contains(where: name.contains)
    }
}

// Every message, as recorded from FreePods 4 (firmware 0.4.0, github.com/karem505/omarchy-oraimo-freepods, MIT) and as in
// Bluetrum's own sample code:
//   <counter, 0 to 15> <command> <1 request, 2 reply, 3 notice> <part> <len> <data>
// What they report is a list of <item> <len> <value>. A change is answered with just 00, and polling shows the result.
// There's no Spatial Audio here: the sources disagree on its command.
struct Bluetrum: Language {
    private let oneBattery: Bool
    private var counter: UInt8 = 0
    private var buffer: [UInt8] = []
    private var hasNoiseControl = true // until they say they don't
    private static let items: [Setting: UInt8] = [.battery: 0x01, .game: 0x08, .noise: 0x0C, .dualDevice: 0x19]

    init(oneBattery: Bool = false) { self.oneBattery = oneBattery }

    private mutating func frame(_ command: UInt8, _ data: [UInt8]) -> [UInt8] {
        defer { counter = (counter + 1) % 16 }
        return [counter, command, 1, 0, UInt8(data.count)] + data
    }

    mutating func ask(_ setting: Setting) -> [UInt8]? {
        guard let item = Self.items[setting] else { return nil } // the battery's answer has left and right
        return frame(0x27, setting == .battery ? [0xFE, 0, item, 0] : [item, 0]) // FE: what the model can do
    }

    mutating func set(_ setting: Setting, _ value: UInt8) -> [UInt8]? {
        switch setting {
        case .game: frame(0x25, [value])
        case .noise: frame(0x2C, [value])
        case .dualDevice: frame(0x33, [1, 1, value])
        default: nil
        }
    }

    mutating func feed(_ bytes: [UInt8]) -> [(setting: Setting, value: UInt8)] {
        buffer += bytes
        var replies: [(setting: Setting, value: UInt8)] = []
        while buffer.count >= 5 {
            guard buffer[0] < 16, (1...3).contains(buffer[2]) else { buffer.removeFirst(); continue }
            let size = 5 + Int(buffer[4])
            guard buffer.count >= size else { break }
            let (command, type, part, data) = (buffer[1], buffer[2], buffer[3], Array(buffer[5..<size]))
            buffer.removeFirst(size)
            // Only long answers come in parts, and nothing asked for here is long.
            if part == 0, command == 0x27 && type == 2 || command == 0x28 && type == 3 { read(data, &replies) }
        }
        return replies
    }

    private mutating func read(_ data: [UInt8], _ replies: inout [(setting: Setting, value: UInt8)]) {
        var rest = data[...]
        while rest.count > 2, rest.count >= 2 + Int(rest[rest.startIndex + 1]) {
            let item = rest.removeFirst(), value = Array(rest.dropFirst().prefix(Int(rest.first!)))
            rest = rest.dropFirst(1 + value.count)
            guard let first = value.first else { continue }
            switch item {
            case 0x01: replies += Self.battery(value, oneBattery: oneBattery)
            case 0x08 where first < 2: replies.append((.game, first))
            case 0x0C where first < 3 && hasNoiseControl: replies.append((.noise, first))
            case 0x19 where first < 2: replies.append((.dualDevice, first))
            case 0xFE: hasNoiseControl = first & 8 != 0
            default: break
            }
        }
    }

    /// Left, right and case, each with a top bit for charging; 0 is an earbud that's away. Both kinds of chip send this.
    static func battery(_ value: [UInt8], oneBattery: Bool) -> [(setting: Setting, value: UInt8)] {
        let levels = value.prefix(2).map { $0 & 0x7F }.map { $0 <= 100 ? $0 : 0 }
        guard let lowest = levels.filter({ $0 > 0 }).min() else { return [] }
        return oneBattery ? [(.battery, lowest)] : [(.battery, lowest), (.left, levels[0]), (.right, levels.last!)]
    }
}
