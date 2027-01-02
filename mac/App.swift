import CoreAudio
import IOBluetooth
import ServiceManagement
import SwiftUI

@main @MainActor final class AnypairApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private static let delegate = AnypairApp()
    static func main() {
        NSApplication.shared.delegate = delegate
        NSApp.run()
    }

    private let headphones = Headphones()
    private let updates = Updates()
    private let popover = NSPopover()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.image = NSImage(systemSymbolName: "headphones", accessibilityDescription: "Anypair Headphones")
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        let panel = NSHostingController(rootView: Panel(headphones: headphones, updates: updates))
        panel.sizingOptions = .preferredContentSize
        popover.contentViewController = panel
        popover.behavior = .transient
        popover.delegate = self
    }

    @objc private func togglePanel() {
        guard !popover.isShown, let button = item.button else { return popover.performClose(nil) }
        NSApp.activate(ignoringOtherApps: true) // so a click anywhere else closes the panel
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverWillShow(_ notification: Notification) {
        headphones.start()
        Task { await updates.check() }
    }
    func popoverDidClose(_ notification: Notification) { headphones.stop() }
}

/// Holds the control channel only while the panel is open: the headphones answer one client at a
/// time, so keeping it would lock out the phone app.
@MainActor final class Headphones: NSObject, ObservableObject, @preconcurrency IOBluetoothRFCOMMChannelDelegate {
    enum Link { case connecting, ready, silent, disconnected }
    @Published private(set) var link = Link.connecting
    @Published private(set) var values: [Setting: UInt8] = [:]
    @Published private(set) var name: String?
    /// The pairs that are connected and can be controlled, and the address of the one being shown.
    @Published private(set) var pairs: [Pair] = []
    @Published private(set) var shown: String?
    struct Pair: Identifiable, Equatable { let id, name: String }
    /// Headphones that are connected but can't be controlled. Only looked for when there are none that can.
    @Published private(set) var unsupported: String?
    /// The settings this model has: the ones it answers. All of them until it has been asked.
    @Published private(set) var supported = Set(Setting.allCases)

    private var channel: IOBluetoothRFCOMMChannel?
    private var openResult: IOReturn?
    /// The pair picked in the panel. Without one, it's the pair the sound plays through.
    private var chosen: String?
    /// The last settings of the pairs that aren't shown, so that switching back shows them right away.
    private var remembered: [String: [Setting: UInt8]] = [:]
    private var lowEnergy: LowEnergy? // instead of the channel, for oraimo with a JieLi chip
    private var isOpen: Bool { channel != nil && openResult == kIOReturnSuccess || lowEnergy?.isOpen == true }
    private var language: Language = Soundpeats()
    /// Clicks from before the headphones had answered the first questions. They're sent as soon as they have: some refuse
    /// changes until they've been asked something, or want the noise mode together with the strength they answered.
    private var early: [Setting: UInt8] = [:]
    private var hasAnswered = false
    /// The noise mode the headphones still have to accept.
    private var wantedNoise: UInt8?
    private var replyCount = 0
    private var loop: Task<Void, Never>?
    private var closing: Task<Void, Never>?
    private var lastRequest: Task<Void, Never>?
    private var connectNotification: IOBluetoothUserNotification?
    /// No opening a pair before this. An open that lands while the headphones are (re)connecting wedges macOS's
    /// RFCOMM stack: every later open fails until the headphones are power cycled.
    private var holds: [String: Date] = [:]

    override init() {
        super.init()
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected))
    }

    @objc private func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if !Self.usesLowEnergy(device) { hold(4, device.addressString) }
    }

    private func hold(_ seconds: Double, _ pair: String) {
        holds[pair] = max(holds[pair] ?? .distantPast, Date(timeIntervalSinceNow: seconds))
    }
    private func isHeld(_ pair: String?) -> Bool { pair.flatMap { holds[$0] }.map { Date() < $0 } ?? false }

    func start() {
        closing?.cancel()
        guard loop == nil else { return }
        chosen = nil
        loop = Task { await run() }
    }

    func show(_ pair: String) {
        guard pair != shown else { return }
        chosen = pair
        let old = loop
        old?.cancel()
        hangUp()
        loop = Task {
            await old?.value
            await run()
        }
    }

    func stop() {
        closing = Task {
            // The panel can close before the last click has arrived.
            for _ in 0..<100 where !Task.isCancelled && (!early.isEmpty || wantedNoise != nil) { try? await Task.sleep(for: .milliseconds(100)) }
            if Task.isCancelled { return }
            loop?.cancel()
            loop = nil
            early = [:]
            hangUp()
        }
    }

    /// Sent once, never retried: a repeated set replays its voice prompt. Polling shows what really happened.
    func set(_ setting: Setting, _ value: UInt8) {
        chosen = shown // stay with this pair, even if the change makes it reconnect
        values[setting] = value
        if isOpen, hasAnswered { Task { await send(setting, value) } } else { early[setting] = value }
    }

    private func send(_ setting: Setting, _ value: UInt8) async {
        if setting == .noise, lowEnergy != nil { return insist(on: value) }
        await request(language.set(setting, value))
        // SOUNDPEATS drop and remake the whole Bluetooth link about 5 s after this one. Those on Bluetooth LE carry on.
        if setting == .dualDevice, lowEnergy == nil, let shown { hold(10, shown) }
    }

    /// The ones on Bluetooth LE refuse a new noise mode, without a sound, until they've finished announcing the last one.
    private func insist(on mode: UInt8) {
        wantedNoise = mode
        Task {
            for _ in 0..<20 where wantedNoise == mode && isOpen {
                await request(language.set(.noise, mode))
                if wantedNoise == mode { try? await Task.sleep(for: .milliseconds(400)) }
            }
            if wantedNoise == mode { wantedNoise = nil } // polling shows what it really is
        }
    }

    private func run() async {
        var failures = 0
        while !Task.isCancelled {
            let devices = Self.devices, now = devices.map { Pair(id: $0.addressString, name: $0.name) }
            if pairs != now { pairs = now }
            var device = devices.first { $0.addressString == chosen }
            if device == nil, !isHeld(chosen) {
                device = devices.first(where: Self.isPlaying) ?? devices.first { $0.addressString == shown } ?? devices.first
            }
            guard let device, let pair = device.addressString else {
                hangUp()
                if isHeld(chosen) { link = .connecting } else { (link, values, early, failures) = (.disconnected, [:], [:], 0) }
                let other = Self.unsupportedDevice
                if unsupported != other { unsupported = other }
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            if pair != shown {
                hangUp()
                if let shown { remembered[shown] = values }
                (shown, name, language, early, wantedNoise) = (pair, device.name, Self.language(of: device) ?? Soundpeats(), [:], nil)
                values = remembered[pair] ?? [:]
                supported = values.isEmpty ? Set(Setting.allCases.filter { language.ask($0) != nil }) : Set(values.keys)
                link = values.isEmpty ? .connecting : .ready
            }
            if isHeld(pair) {
                hangUp()
                if link != .silent { link = .connecting }
                try? await Task.sleep(for: .milliseconds(250))
                continue
            }
            if link == .disconnected { link = .connecting }
            if !isOpen { await open(device) }
            if Task.isCancelled { return }
            let opened = isOpen, before = replyCount
            if opened {
                for s in Setting.allCases { await request(language.ask(s)) }
                if Task.isCancelled { return } // the panel may be open again already, with clicks for the next round
                hasAnswered = replyCount > before
                while hasAnswered, let (setting, value) = early.first {
                    await send(setting, value)
                    early[setting] = nil
                }
                // A dropped request looks just like a setting the model doesn't have, so ask twice before hiding it.
                if link != .ready { for s in Setting.allCases where values[s] == nil { await request(language.ask(s)) } }
                if Task.isCancelled { return }
            }
            if replyCount > before {
                failures = 0
                (link, supported) = (.ready, Set(values.keys))
                try? await Task.sleep(for: .seconds(1))
            } else if !isHeld(pair) {
                hangUp()
                hold(opened ? 6 : 0.5, pair) // gone quiet: the link may be about to drop
                failures += opened || Self.usesLowEnergy(device) ? 2 : 1
                link = failures < 2 ? .connecting : .silent
                if link == .silent { early = [:] }
            }
        }
    }

    private static func language(of device: IOBluetoothDevice) -> Language? { headphoneLanguage(device.name ?? "") }
    private static func usesLowEnergy(_ device: IOBluetoothDevice) -> Bool { language(of: device) is JieLi }
    private static var paired: [IOBluetoothDevice] { IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [] }
    private static var devices: [IOBluetoothDevice] {
        paired.filter {
            switch language(of: $0) {
            case nil: false
            case is JieLi, is Bluetrum: soundDevice($0) != nil
            default: $0.isConnected()
            }
        }
    }
    private static var unsupportedDevice: String? {
        let kinds = [kBluetoothDeviceClassMinorAudioHeadset, kBluetoothDeviceClassMinorAudioHandsFree, kBluetoothDeviceClassMinorAudioHeadphones]
        return paired.first {
            language(of: $0) == nil && $0.isConnected() && $0.deviceClassMajor == kBluetoothDeviceClassMajorAudio && kinds.contains(Int($0.deviceClassMinor))
        }?.name
    }
    /// What the Mac plays sound through them with. For oraimo it's also how to tell that they're connected: closing our
    /// Bluetooth LE connection turns isConnected() false while the sound goes on, and opening it looks like they've just connected.
    private static func soundDevice(_ device: IOBluetoothDevice) -> AudioDeviceID? {
        var uid = "\(device.addressString.uppercased()):output" as CFString
        return audioDevice(kAudioHardwarePropertyTranslateUIDToDevice, &uid, UInt32(MemoryLayout<CFString>.size))
    }
    private static func isPlaying(_ device: IOBluetoothDevice) -> Bool {
        soundDevice(device).map { $0 == audioDevice(kAudioHardwarePropertyDefaultOutputDevice, nil, 0) } ?? false
    }
    private static func audioDevice(_ question: AudioObjectPropertySelector, _ about: UnsafeRawPointer?, _ aboutSize: UInt32) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: question, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, aboutSize, about, &size, &id)
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    /// The channel of the headphones' serial port service. It differs by model: 1 on a Space Pro, 11 on an H3.
    private func controlChannel(_ device: IOBluetoothDevice) async -> BluetoothRFCOMMChannelID {
        let own = language is NothingEar
        let service = own ? IOBluetoothSDPUUID(bytes: NothingEar.service, length: 16) : IOBluetoothSDPUUID(uuid16: 0x1101)
        var id: BluetoothRFCOMMChannelID = own ? NothingEar.channel : 1
        func find() -> Bool {
            device.getServiceRecord(for: service)?.getRFCOMMChannelID(&id) == kIOReturnSuccess
        }
        if find() { return id }
        device.performSDPQuery(nil) // macOS has no record of this pair's services yet
        for _ in 0..<20 where !find() && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        return id
    }

    private func open(_ device: IOBluetoothDevice) async {
        language = Self.language(of: device) ?? Soundpeats()
        hasAnswered = false
        if Self.usesLowEnergy(device) { return await openLowEnergy(device) }
        openResult = nil
        var new: IOBluetoothRFCOMMChannel?
        let id = await controlChannel(device)
        if Task.isCancelled { return }
        guard device.openRFCOMMChannelAsync(&new, withChannelID: id, delegate: self) == kIOReturnSuccess else { return }
        channel = new
        // The first open in a process can succeed without ever calling back, so give up early and let run()
        // retry. Opens that do call back take under a second.
        for _ in 0..<20 where openResult == nil && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        if Task.isCancelled { return }
        guard openResult == kIOReturnSuccess else { return hangUp() }
        // Commands sent the instant the channel opens can be dropped.
        try? await Task.sleep(for: .milliseconds(300))
        await request(language.hello())
    }

    private func openLowEnergy(_ device: IOBluetoothDevice) async {
        let new = LowEnergy(address: device.addressString) { [weak self] in self?.receive($0) }
        lowEnergy = new
        for i in 0..<150 where !new.isOpen && !Task.isCancelled {
            if i == 50 { link = .silent } // it usually takes 2 or 3 seconds, but never works while oraimo's app has them
            try? await Task.sleep(for: .milliseconds(100))
        }
        if !new.isOpen && !Task.isCancelled { hangUp() }
    }

    /// One request at a time, each waiting for its reply: the headphones drop requests that arrive in a burst.
    private func request(_ bytes: [UInt8]?) async {
        guard var bytes else { return } // this brand doesn't have that setting
        let previous = lastRequest
        let task = Task {
            await previous?.value
            let seen = replyCount
            if let channel {
                guard channel.writeSync(&bytes, length: UInt16(bytes.count)) == kIOReturnSuccess else { return hangUp() }
            } else if let lowEnergy, lowEnergy.isOpen {
                lowEnergy.send(bytes)
            } else { return }
            for _ in 0..<20 where replyCount == seen { try? await Task.sleep(for: .milliseconds(20)) }
        }
        lastRequest = task
        await task.value
    }

    private func hangUp() {
        channel?.setDelegate(nil)
        channel?.close()
        channel = nil
        lowEnergy?.close()
        lowEnergy = nil
    }

    private func receive(_ bytes: [UInt8]) {
        let replies = language.feed(bytes)
        replyCount += replies.count
        for r in replies where early[r.setting] == nil { // a click that's still waiting says what it should be
            if r.setting == .noise, let wantedNoise {
                if r.value != wantedNoise { continue } // not yet
                self.wantedNoise = nil
            }
            if values[r.setting] != r.value { values[r.setting] = r.value }
        }
    }

    func rfcommChannelOpenComplete(_ c: IOBluetoothRFCOMMChannel!, status: IOReturn) { openResult = status }
    func rfcommChannelClosed(_ c: IOBluetoothRFCOMMChannel!) { channel = nil }
    func rfcommChannelData(_ c: IOBluetoothRFCOMMChannel!, data: UnsafeMutableRawPointer!, length: Int) {
        receive(Array(UnsafeRawBufferPointer(start: data, count: length)))
    }
}

struct Panel: View {
    @ObservedObject var headphones: Headphones
    @ObservedObject var updates: Updates
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if headphones.pairs.count > 1 {
                    Menu {
                        Picker("Headphones", selection: Binding { headphones.shown ?? "" } set: { headphones.show($0) }) {
                            ForEach(headphones.pairs) { Text($0.name) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    } label: {
                        Text(headphones.name ?? "Anypair Headphones").font(.headline)
                    }
                    .menuStyle(.borderlessButton).fixedSize().padding(.leading, -3) // in line with the rest
                } else {
                    Text(headphones.link == .disconnected ? "Anypair Headphones" : headphones.name ?? "Anypair Headphones").font(.headline).lineLimit(1)
                }
                Spacer()
                if headphones.link == .connecting { ProgressView().controlSize(.small) }
                if headphones.values[.left] == nil { battery(.battery) }
            }
            if headphones.values[.left] != nil {
                HStack(spacing: 10) { battery(.left, "L"); battery(.right, "R"); battery(.chargingCase, "Case") }.font(.callout).padding(.top, -4)
            }
            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if headphones.link == .disconnected, let other = headphones.unsupported, !isApple(other) {
                Link("Ask for it to be added", destination: feedback).font(.callout)
            }
            if headphones.link != .disconnected {
                Group {
                    if headphones.supported.contains(.noise) {
                        Divider()
                        Text("Noise Control").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        VStack(spacing: 2) {
                            noise("Off", "person.fill", 0)
                            noise("Transparency", "person.and.background.dotted", 2)
                            noise("Noise Cancellation", "person.and.background.striped.horizontal", 1)
                        }
                    }
                    if !headphones.supported.isDisjoint(with: [.game, .movie, .spatial, .inEar, .dualDevice]) { Divider() }
                    toggle("Game Mode", .game)
                    toggle("Movie Mode", .movie)
                    toggle("Spatial Audio", .spatial)
                    toggle("In-Ear Detection", .inEar)
                    toggle("Dual Device Connection", .dualDevice)
                }
                .disabled(headphones.link != .ready)
            }
            Divider()
            if let version = updates.version {
                HStack {
                    Text("Version \(version) is available")
                    Spacer()
                    Button(updates.installing ? "Updating…" : "Update") { Task { await updates.install() } }
                        .disabled(updates.installing)
                }
                .controlSize(.small)
            }
            HStack {
                Toggle("Open at Login", isOn: $openAtLogin).toggleStyle(.checkbox)
                    .onChange(of: openAtLogin) { _, on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        openAtLogin = SMAppService.mainApp.status == .enabled
                    }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
            HStack {
                Text("Version \(appVersion)").foregroundStyle(.secondary)
                Spacer()
                Link("Report a problem", destination: feedback)
            }
            .font(.caption)
        }
        .padding(14)
        .frame(width: 280)
    }

    private var message: String? {
        switch headphones.link {
        case .disconnected:
            if let other = headphones.unsupported {
                isApple(other) ? "Your Mac has its own controls for \(other). Click Sound in Control Center." : "\(other) can't be controlled from here yet."
            } else {
                "Not connected. Connect your headphones from the Bluetooth menu."
            }
        case .silent: "The headphones aren't answering. Close their app on your phone. If that doesn't help, turn the headphones off and on."
        case .connecting, .ready: nil
        }
    }

    private func isApple(_ name: String) -> Bool { name.contains("AirPods") || name.contains("Beats") }

    @ViewBuilder private func battery(_ setting: Setting, _ side: String? = nil) -> some View {
        if let value = headphones.values[setting], side == nil || value > 0 {
            let level = value & 0x7F, charging = value > 0x7F
            HStack(spacing: 4) {
                if let side { Text(side).accessibilityLabel(side == "L" ? "Left" : side == "R" ? "Right" : side) }
                Text("\(level)%").monospacedDigit()
                Image(systemName: charging ? "battery.100percent.bolt" : "battery.\(Int((Double(level) / 25).rounded()) * 25)percent")
                    .accessibilityHidden(!charging).accessibilityLabel("Charging")
            }
            .foregroundStyle(.secondary)
        }
    }

    private func noise(_ title: String, _ symbol: String, _ mode: UInt8) -> some View {
        let selected = headphones.values[.noise] == mode
        return Button { headphones.set(.noise, mode) } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .frame(width: 28, height: 28)
                    .foregroundStyle(selected ? Color.white : .primary)
                    .background(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Circle())
                Text(title)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func toggle(_ title: String, _ setting: Setting) -> some View {
        if headphones.supported.contains(setting) {
            Toggle(isOn: Binding { headphones.values[setting] == 1 } set: { headphones.set(setting, $0 ? 1 : 0) }) {
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch).controlSize(.small)
        }
    }
}
