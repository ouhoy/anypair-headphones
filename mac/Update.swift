import Foundation

/// GitHub forwards this to the newest release, such as …/releases/tag/v1.3.
let latestRelease = URL(string: "https://github.com/ouhoy/space-pro-menubar/releases/latest")!

/// The version a release page is for, if it's newer than the current one.
func newerVersion(at page: URL?, than current: String) -> String? {
    guard let match = page?.lastPathComponent.wholeMatch(of: #/v(\d+(?:\.\d+)*)/#) else { return nil }
    let version = String(match.1)
    return version.compare(current, options: .numeric) == .orderedDescending ? version : nil
}

/// Looks for a newer release when the panel opens, at most once a day.
@MainActor final class Updates: ObservableObject {
    @Published private(set) var version: String?
    private var checked = Date.distantPast

    func check() async {
        guard -checked.timeIntervalSinceNow > 24 * 60 * 60,
              let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else { return }
        var request = URLRequest(url: latestRelease)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return } // offline: try again next time
        checked = Date()
        version = newerVersion(at: response.url, than: current)
    }
}
