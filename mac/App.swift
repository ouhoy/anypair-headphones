import IOBluetooth
import ServiceManagement
import SwiftUI

@main @MainActor final class SpaceProApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private static let delegate = SpaceProApp()
    static func main() {
        NSApplication.shared.delegate = delegate
        NSApp.run()
    }

    private let headphones = Headphones()
    private let updates = Updates()
    private let popover = NSPopover()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    func applicationDidFinishLaunching(_ notification: Notification) {
        let icon = NSImage(named: "glyph.svg")
        icon?.isTemplate = true // so macOS colours it to suit the menu bar
        icon?.size = NSSize(width: 16, height: 16)
        icon?.accessibilityDescription = "Space Pro"
        item.button?.image = icon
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
    /// The settings this model has: the ones it answers. All of them until it has been asked.
    @Published private(set) var supported = Set(Setting.allCases)

    private var channel: IOBluetoothRFCOMMChannel?
    private var openResult: IOReturn?
    private var reader = FrameReader()
    private var replyCount = 0
    private var loop: Task<Void, Never>?
    private var lastRequest: Task<Void, Never>?
    private var connectNotification: IOBluetoothUserNotification?
    /// No opening before this. An open that lands while the headphones are (re)connecting wedges macOS's
    /// RFCOMM stack: every later open fails until the headphones are power cycled.
    private var holdUntil = Date.distantPast

    override init() {
        super.init()
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected))
    }

    @objc private func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if Self.isSoundpeats(device) { hold(4) }
    }

    private func hold(_ seconds: Double) { holdUntil = max(holdUntil, Date(timeIntervalSinceNow: seconds)) }

    func start() {
        if loop == nil { loop = Task { await run() } }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        hangUp()
    }

    /// Sent once, never retried: a repeated set replays its voice prompt. Polling shows what really happened.
    func set(_ setting: Setting, _ value: UInt8) {
        guard channel != nil else { return }
        values[setting] = value
        Task {
            await request(frame(setting.setOpcode, [value]))
            // The headphones drop and remake the whole Bluetooth link about 5 s after this one.
            if setting == .dualDevice { hold(10) }
        }
    }

    private func run() async {
        var failures = 0
        while !Task.isCancelled {
            guard let device = Self.device else {
                hangUp()
                (link, values, failures) = (.disconnected, [:], 0)
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            if device.name != name { // a different pair than last time
                hangUp()
                (name, values, supported) = (device.name, [:], Set(Setting.allCases))
                link = .connecting
            }
            if Date() < holdUntil {
                hangUp()
                if link != .silent { link = .connecting }
                try? await Task.sleep(for: .milliseconds(250))
                continue
            }
            if link == .disconnected { link = .connecting }
            if channel == nil { await open(device) }
            if Task.isCancelled { return }
            let opened = channel != nil, before = replyCount
            if opened {
                for s in Setting.allCases { await request(frame(s.rawValue)) }
                // A dropped request looks just like a setting the model doesn't have, so ask twice before hiding it.
                if link != .ready { for s in Setting.allCases where values[s] == nil { await request(frame(s.rawValue)) } }
                if Task.isCancelled { return }
            }
            if replyCount > before {
                failures = 0
                (link, supported) = (.ready, Set(values.keys))
                try? await Task.sleep(for: .seconds(1))
            } else if Date() >= holdUntil {
                hangUp()
                hold(opened ? 6 : 0.5) // gone quiet: the link may be about to drop
                failures += opened ? 2 : 1
                link = failures < 2 ? .connecting : .silent
            }
        }
    }

    private static func isSoundpeats(_ device: IOBluetoothDevice) -> Bool {
        device.name?.localizedCaseInsensitiveContains("SOUNDPEATS") == true
    }
    // ponytail: the first one connected; add a picker if anyone wears two at once.
    private static var device: IOBluetoothDevice? {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice])?.first { isSoundpeats($0) && $0.isConnected() }
    }

    /// The channel of the headphones' serial port service. It differs by model: 1 on a Space Pro, 11 on an H3.
    private func controlChannel(_ device: IOBluetoothDevice) async -> BluetoothRFCOMMChannelID {
        var id: BluetoothRFCOMMChannelID = 1
        func find() -> Bool {
            device.getServiceRecord(for: IOBluetoothSDPUUID(uuid16: 0x1101))?.getRFCOMMChannelID(&id) == kIOReturnSuccess
        }
        if find() { return id }
        device.performSDPQuery(nil) // macOS has no record of this pair's services yet
        for _ in 0..<20 where !find() && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
        return id
    }

    private func open(_ device: IOBluetoothDevice) async {
        openResult = nil
        reader = FrameReader()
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
    }

    /// One request at a time, each waiting for its reply: the headphones drop requests that arrive in a burst.
    private func request(_ bytes: [UInt8]) async {
        let previous = lastRequest
        let task = Task {
            await previous?.value
            var bytes = bytes
            let seen = replyCount
            guard let channel else { return }
            guard channel.writeSync(&bytes, length: UInt16(bytes.count)) == kIOReturnSuccess else { return hangUp() }
            for _ in 0..<20 where replyCount == seen { try? await Task.sleep(for: .milliseconds(20)) }
        }
        lastRequest = task
        await task.value
    }

    private func hangUp() {
        channel?.setDelegate(nil)
        channel?.close()
        channel = nil
    }

    func rfcommChannelOpenComplete(_ c: IOBluetoothRFCOMMChannel!, status: IOReturn) { openResult = status }
    func rfcommChannelClosed(_ c: IOBluetoothRFCOMMChannel!) { channel = nil }
    func rfcommChannelData(_ c: IOBluetoothRFCOMMChannel!, data: UnsafeMutableRawPointer!, length: Int) {
        let replies = reader.feed(Array(UnsafeRawBufferPointer(start: data, count: length)))
        replyCount += replies.count
        for r in replies where values[r.setting] != r.value { values[r.setting] = r.value }
    }
}

struct Panel: View {
    @ObservedObject var headphones: Headphones
    @ObservedObject var updates: Updates
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(headphones.link == .disconnected ? "Space Pro" : headphones.name ?? "Space Pro").font(.headline).lineLimit(1)
                Spacer()
                if headphones.link == .connecting { ProgressView().controlSize(.small) }
                if let battery = headphones.values[.battery] {
                    Text("\(battery)%").foregroundStyle(.secondary).monospacedDigit()
                    Image(systemName: "battery.\(Int((Double(battery) / 25).rounded()) * 25)percent")
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                    if !headphones.supported.isDisjoint(with: [.game, .movie, .dualDevice]) { Divider() }
                    toggle("Game Mode", .game)
                    toggle("Movie Mode", .movie)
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
        }
        .padding(14)
        .frame(width: 280)
    }

    private var message: String? {
        switch headphones.link {
        case .disconnected: "Not connected. Connect your headphones from the Bluetooth menu."
        case .silent: "The headphones aren't answering. Close the SOUNDPEATS app on your phone. If that doesn't help, turn the headphones off and on."
        case .connecting, .ready: nil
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
