// What oraimo earbuds with a JieLi chip understand, as confirmed on SpaceBuds Fit (firmware 2.4.0):
//   send    FE DC BA C0 <op> <len, 2 bytes> <counter> <data> EF
//   reply   FE DC BA 00 <op> <len, 2 bytes> <status> <counter> <data> EF
//   notice  FE DC BA 80 <op> <len, 2 bytes> <counter> <data> EF
// Most data is a list of <len> <type> <value>. They ignore everything until the greeting below is done.

struct JieLi: Language {
    /// Each noise mode with its strength, as the earbuds list them. That's also the form they want one back in.
    private var noiseModes: [UInt8: [UInt8]] = [:]
    /// oraimo's own on/off commands: 0 asks, 1 is off and 2 is on. The earbuds answer with a notice.
    private static let switches: [Setting: UInt8] = [.dualDevice: 0x0A, .spatial: 0x10, .inEar: 0x1D]
    private var counter: UInt8 = 0
    private var buffer: [UInt8] = []

    private mutating func frame(_ op: UInt8, _ data: [UInt8]) -> [UInt8] {
        counter &+= 1
        return [0xFE, 0xDC, 0xBA, 0xC0, op, 0, UInt8(data.count + 1), counter] + data + [0xEF]
    }

    mutating func ask(_ setting: Setting) -> [UInt8]? {
        switch setting {
        case .battery: frame(0xC1, [0, 0, 0, 0x01])
        case .game: frame(0xC1, [0, 0, 0, 0x20])
        case .noise: frame(0x07, [0xFF, 0, 0, 0x60, 0]) // the current mode, and the list of all
        case .dualDevice, .spatial, .inEar: frame(0xFF, [Self.switches[setting]!, 0])
        case .movie, .left, .right: nil // the battery's answer has left and right
        }
    }

    mutating func set(_ setting: Setting, _ value: UInt8) -> [UInt8]? {
        switch setting {
        case .game: frame(0xC0, [2, 0x05, value + 1])
        case .noise: noiseModes[value].map { frame(0x08, [0xFF, UInt8($0.count + 1), 0x0D] + $0) }
        case .dualDevice, .spatial, .inEar: frame(0xFF, [Self.switches[setting]!, value + 1])
        case .battery, .movie, .left, .right: nil
        }
    }

    mutating func feed(_ bytes: [UInt8]) -> [(setting: Setting, value: UInt8)] {
        buffer += bytes
        var replies: [(setting: Setting, value: UInt8)] = []
        while let start = buffer.firstIndex(of: 0xFE) {
            buffer.removeFirst(start)
            guard buffer.count >= 8 else { return replies }
            let size = 8 + Int(buffer[5]) << 8 + Int(buffer[6])
            guard buffer[1] == 0xDC, buffer[2] == 0xBA, size <= 1024 else { buffer.removeFirst(); continue }
            guard buffer.count >= size else { return replies }
            guard buffer[size - 1] == 0xEF else { buffer.removeFirst(); continue }
            let isReply = buffer[3] & 0x80 == 0, op = buffer[4], body = Array(buffer[7..<(size - 1)])
            buffer.removeFirst(size)
            if isReply, body.first != 0 { continue } // refused
            read(op, Array(body.dropFirst(isReply ? 2 : 1)), isReply, &replies)
        }
        buffer = []
        return replies
    }

    private mutating func read(_ op: UInt8, _ data: [UInt8], _ isReply: Bool, _ replies: inout [(setting: Setting, value: UInt8)]) {
        switch op {
        case 0x07, 0x09: // settings: the answer to a question, and the notice after a change
            for (type, value) in Self.list(data.dropFirst()) {
                if type == 0x0D, let mode = value.first { replies.append((.noise, mode)) }
                if type == 0x0E {
                    for start in stride(from: 1, to: value.count - 8, by: 9) { noiseModes[value[start]] = Array(value[start..<(start + 9)]) }
                }
            }
        case 0xC1 where isReply:
            for (type, value) in Self.list(data[...]) {
                // Left, right and case, each with a top bit for charging; 0 is an earbud that's away.
                let levels = value.prefix(2).map { $0 & 0x7F }.map { $0 <= 100 ? $0 : 0 }
                if type == 0x00, let lowest = levels.filter({ $0 > 0 }).min() { replies += [(.battery, lowest), (.left, levels[0]), (.right, levels.last!)] }
                if type == 0x05, let game = value.first { replies.append((.game, game == 2 ? 1 : 0)) }
            }
        case 0xFF where !isReply && data.count == 2:
            if let setting = Self.switches.first(where: { $0.value == data[0] })?.key { replies.append((setting, data[1] == 2 ? 1 : 0)) }
        default: break
        }
    }

    private static func list(_ data: ArraySlice<UInt8>) -> [(type: UInt8, value: [UInt8])] {
        var rest = data, items: [(type: UInt8, value: [UInt8])] = []
        while let length = rest.first.map(Int.init), length > 0, rest.count > length {
            let item = rest.dropFirst().prefix(length)
            items.append((item.first!, Array(item.dropFirst())))
            rest = rest.dropFirst(length + 1)
        }
        return items
    }
}

/// Both sides prove they know JieLi's key: each sends 16 random bytes, and the other answers with `answer` of them.
///   send 00 + 16 random   get 01 + their answer   send 02 "pass"   get 00 + 16 random   send 01 + our answer   get 02 "pass"
enum Greeting {
    static let start: [UInt8] = [0xFE, 0xDC, 0xBA, 0xC0, 0x06, 0, 2, 0, 1, 0xEF]
    static let pass: [UInt8] = [2] + Array("pass".utf8)

    /// What to say back. Nothing once they're done, or if this isn't part of a greeting.
    static func reply(to message: [UInt8]) -> [UInt8]? {
        switch (message.first, message.count) {
        case (1, 17): pass
        case (0, 17): [1] + answer(Array(message.dropFirst()))
        default: nil
        }
    }

    // The answer is Bluetooth's old E1 function (the SAFER+ cipher, used twice), with a fixed key and address.
    private static let key: [UInt8] = [0x06, 0x77, 0x5F, 0x87, 0x91, 0x8D, 0xD4, 0x23, 0x00, 0x5D, 0xF1, 0xD8, 0xCF, 0x0C, 0x14, 0x2B]
    private static let address: [UInt8] = [0x11, 0x22, 0x33, 0x33, 0x22, 0x11]
    private static let exp: [UInt8] = { var v = 1; return (0..<256).map { _ in defer { v = v * 45 % 257 }; return UInt8(v & 255) } }()
    private static let log: [UInt8] = { var t = [UInt8](repeating: 0, count: 256); for (i, v) in exp.enumerated() { t[Int(v)] = UInt8(i) }; return t }()

    static func answer(_ challenge: [UInt8]) -> [UInt8] {
        let first = encrypt(challenge, key, again: false)
        let second = (0..<16).map { (first[$0] ^ challenge[$0]) &+ address[$0 % 6] }
        let primes: [UInt8] = [233, 229, 223, 193, 179, 167, 149, 131]
        let otherKey = (0..<16).map { ($0 % 2 == 0) == ($0 < 8) ? key[$0] &+ primes[$0 % 8] : key[$0] ^ primes[$0 % 8] }
        return encrypt(second, otherKey, again: true)
    }

    private static func encrypt(_ input: [UInt8], _ key: [UInt8], again: Bool) -> [UInt8] {
        var r = key + [key.reduce(0, ^)], keys = [key], x = input
        for p in 2...17 {
            r = r.map { $0 << 3 | $0 >> 5 }
            keys.append((0..<16).map { r[(p - 1 + $0) % 17] &+ exp[Int(exp[(17 * p + $0 + 1) % 256])] })
        }
        func xors(_ i: Int) -> Bool { i % 4 == 0 || i % 4 == 3 }
        func mix(_ k: [UInt8], flipped: Bool = false) { for i in 0..<16 { x[i] = xors(i) != flipped ? x[i] ^ k[i] : x[i] &+ k[i] } }
        let order = [8, 11, 12, 15, 2, 1, 6, 5, 10, 9, 14, 13, 0, 7, 4, 3]
        for round in 0..<8 {
            if again, round == 2 { mix(input) }
            mix(keys[2 * round])
            for i in 0..<16 { x[i] = xors(i) ? exp[Int(x[i])] : log[Int(x[i])] }
            mix(keys[2 * round + 1], flipped: true)
            for pass in 0..<4 {
                for i in stride(from: 0, to: 16, by: 2) { (x[i], x[i + 1]) = (2 &* x[i] &+ x[i + 1], x[i] &+ x[i + 1]) }
                if pass < 3 { x = order.map { x[$0] } }
            }
        }
        mix(keys[16])
        return x
    }
}
