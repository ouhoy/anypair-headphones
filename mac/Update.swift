import AppKit
import CryptoKit

let latestRelease = URL(string: "https://github.com/ouhoy/anypair-headphones/releases/latest")!
let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
/// The form for new issues, with the version filled in.
let feedback = URL(string: "https://github.com/ouhoy/anypair-headphones/issues/new?template=headphones.yml&version=\(appVersion)%20on%20a%20Mac")!
private let latestReleaseData = URL(string: "https://api.github.com/repos/ouhoy/anypair-headphones/releases/latest")!

private struct Release: Decodable {
    struct File: Decodable { let name: String, browser_download_url: URL, digest: String? }
    let tag_name: String, assets: [File]
}

/// The version in a release's tag, such as v1.3, if it's newer than the current one.
func newerVersion(_ tag: String, than current: String) -> String? {
    guard let match = tag.wholeMatch(of: #/v(\d+(?:\.\d+)*)/#) else { return nil }
    let version = String(match.1)
    return version.compare(current, options: .numeric) == .orderedDescending ? version : nil
}

@MainActor final class Updates: ObservableObject {
    /// The newer version, if there is one.
    @Published private(set) var version: String?
    @Published private(set) var installing = false
    private var release: Release?
    private var checked = Date.distantPast

    /// Asks GitHub for the newest release, at most once a day.
    func check() async {
        guard -checked.timeIntervalSinceNow > 24 * 60 * 60, !installing,
              let (data, _) = try? await URLSession.shared.data(from: latestReleaseData),
              let latest = try? JSONDecoder().decode(Release.self, from: data) else { return } // offline: try again next time
        checked = Date()
        release = latest
        version = newerVersion(latest.tag_name, than: appVersion)
    }

    /// Puts the new version in this app's place and starts it. If anything goes wrong, this app stays, and the
    /// download page opens instead.
    func install() async {
        installing = true
        defer { installing = false }
        do {
            guard let file = release?.assets.first(where: { $0.name == "Anypair-Headphones.dmg" }) else { throw CocoaError(.fileNoSuchFile) }
            let (data, _) = try await URLSession.shared.data(from: file.browser_download_url)
            let digest = "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == file.digest else { throw CocoaError(.fileReadCorruptFile) }

            let files = FileManager.default, app = Bundle.main.bundleURL
            let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
            defer { try? files.removeItem(at: folder) }
            let image = folder.appending(path: "new.dmg"), disk = folder.appending(path: "disk"), new = folder.appending(path: "new.app")
            try data.write(to: image)
            try await run("/usr/bin/hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", disk.path, image.path)
            let copy = Result { try files.copyItem(at: disk.appending(path: "Anypair Headphones.app"), to: new) }
            try? await run("/usr/bin/hdiutil", "detach", "-force", disk.path)
            try copy.get()
            // New metadata only: the old app's "downloaded from the internet" mark would get the new one blocked.
            _ = try files.replaceItemAt(app, withItemAt: new, options: .usingNewMetadataOnly)

            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            _ = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
            NSApp.terminate(nil)
        } catch {
            NSWorkspace.shared.open(latestRelease)
        }
    }

    private func run(_ tool: String, _ arguments: String...) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { $0.terminationStatus == 0 ? done.resume() : done.resume(throwing: CocoaError(.fileReadUnknown)) }
            do { try process.run() } catch { done.resume(throwing: error) }
        }
    }
}
