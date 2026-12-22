import AppKit

struct ReleaseCheck {
    static var installed: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development build"
    }

    let installedVersion: String
    let version: String
    let isNewer: Bool
    let notes: String
    let releaseURL: URL

    private struct Release: Decodable {
        let tag_name: String
        let body: String?
        let draft: Bool
        let prerelease: Bool
    }

    private static func components(_ value: String) throws -> [Int] {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { throw URLError(.cannotParseResponse) }
        return try parts.map { part in
            guard let number = Int(part), String(number) == part, number >= 0 else {
                throw URLError(.cannotParseResponse)
            }
            return number
        }
    }

    init(data: Data, installed: String) throws {
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard !release.draft, !release.prerelease, release.tag_name.hasPrefix("v") else {
            throw URLError(.cannotParseResponse)
        }
        installedVersion = installed
        version = String(release.tag_name.dropFirst())
        isNewer = try Self.components(installed).lexicographicallyPrecedes(Self.components(version))
        notes = release.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // Only a validated numeric tag can be appended to this project's release URL.
        releaseURL = URL(string: "https://github.com/AntonMazur/SmoothWheel/releases/tag/")!
            .appendingPathComponent(release.tag_name)
    }

    static func latest() async throws -> ReleaseCheck {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let endpoint = URL(string: "https://api.github.com/repos/AntonMazur/SmoothWheel/releases/latest")!
        var request = URLRequest(url: endpoint)
        request.setValue("SmoothWheel", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try ReleaseCheck(data: data, installed: installed)
    }

    @MainActor func present() {
        let panel = ReleaseNotesPanel(release: self)
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        let response = NSApp.runModal(for: panel)
        panel.orderOut(nil)
        if response == .OK { NSWorkspace.shared.open(releaseURL) }
    }
}

extension AppDelegate {
    @objc func checkForUpdates(_ sender: NSMenuItem) {
        guard updateTask == nil else { return }
        let prompt = NSAlert()
        prompt.messageText = "Check GitHub for updates?"
        prompt.informativeText = "SmoothWheel will request the latest public release notes from GitHub. Your settings and scrolling activity stay on this Mac."
        prompt.addButton(withTitle: "Check for Updates")
        prompt.addButton(withTitle: "Cancel")
        guard prompt.runModal() == .alertFirstButtonReturn else { return }
        let title = sender.title
        sender.title = "Checking for Updates…"
        sender.isEnabled = false
        updateTask = Task { @MainActor [weak self] in
            defer {
                sender.title = title
                sender.isEnabled = true
                self?.updateTask = nil
            }
            do {
                let release = try await ReleaseCheck.latest()
                if !Task.isCancelled { release.present() }
            } catch {
                guard !Task.isCancelled else { return }
                let alert = NSAlert()
                alert.messageText = "Couldn’t check for updates"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }
}
