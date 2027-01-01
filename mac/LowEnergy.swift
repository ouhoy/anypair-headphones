import CoreBluetooth

/// The Bluetooth LE connection that oraimo earbuds are controlled through, next to the normal one that carries the sound.
@MainActor final class LowEnergy: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    /// Connected and greeted, so commands get answers.
    private(set) var isOpen = false
    private let address: String
    private let received: ([UInt8]) -> Void
    private var central: CBCentralManager?
    private var earbuds: CBPeripheral?
    private var input: CBCharacteristic?
    private var rememberedKey: String { "le " + address }

    /// The address of their normal connection, such as 11-22-33-44-55-66.
    init(address: String, received: @escaping ([UInt8]) -> Void) {
        (self.address, self.received) = (address, received)
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func send(_ bytes: [UInt8]) {
        guard let earbuds, let input else { return }
        earbuds.writeValue(Data(bytes), for: input, type: .withoutResponse)
    }

    func close() {
        isOpen = false
        central?.delegate = nil
        if central?.state == .poweredOn {
            central?.stopScan()
            if let earbuds { central?.cancelPeripheralConnection(earbuds) }
        }
        (central, earbuds, input) = (nil, nil, nil)
    }

    private func connect(_ found: CBPeripheral) {
        if let earbuds, earbuds != found { central?.cancelPeripheralConnection(earbuds) }
        earbuds = found
        found.delegate = self
        central?.connect(found)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { return }
        // Hearing them broadcast can take over 10 seconds, so go straight to the ones from last time, and look as well.
        if let id = UserDefaults.standard.string(forKey: rememberedKey).flatMap(UUID.init),
           let known = central.retrievePeripherals(withIdentifiers: [id]).first { connect(known) }
        central.scanForPeripherals(withServices: nil)
    }

    /// oraimo's broadcast is 42 09, a byte, the model (2 bytes), and the normal address with every byte XOR AD.
    func centralManager(_ central: CBCentralManager, didDiscover found: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data, data.count >= 11, data.starts(with: [0x42, 0x09]),
              data.dropFirst(5).prefix(6).map({ String(format: "%02x", $0 ^ 0xAD) }).joined(separator: "-") == address.lowercased() else { return }
        central.stopScan()
        UserDefaults.standard.set(found.identifier.uuidString, forKey: rememberedKey)
        if found != earbuds { connect(found) }
    }

    func centralManager(_ central: CBCentralManager, didConnect earbuds: CBPeripheral) {
        central.stopScan()
        earbuds.discoverServices([CBUUID(string: "AE00")])
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral: CBPeripheral, error: Error?) { isOpen = false }

    func peripheral(_ earbuds: CBPeripheral, didDiscoverServices error: Error?) {
        for service in earbuds.services ?? [] {
            earbuds.discoverCharacteristics([CBUUID(string: "AE01"), CBUUID(string: "AE02")], for: service)
        }
    }

    func peripheral(_ earbuds: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            if c.uuid == CBUUID(string: "AE01") { input = c } else { earbuds.setNotifyValue(true, for: c) }
        }
    }

    func peripheral(_ earbuds: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard c.isNotifying else { return }
        send(Greeting.start)
        send([0] + (0..<16).map { _ in .random(in: 0...255) })
    }

    func peripheral(_ earbuds: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        let bytes = Array(c.value ?? Data())
        if isOpen { received(bytes) } else if let reply = Greeting.reply(to: bytes) { send(reply) } else if bytes == Greeting.pass { isOpen = true }
    }
}
