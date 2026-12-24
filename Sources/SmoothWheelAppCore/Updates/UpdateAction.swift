import AppKit

extension ReleaseCheck {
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
    @MainActor @objc func checkForUpdates(_ sender: NSMenuItem) {
        guard updateTask == nil else { return }
        let prompt = NSAlert()
        prompt.messageText = "Check GitHub for updates?"
        prompt.informativeText = "SmoothWheel will request the latest public release notes from GitHub. Your settings and scrolling activity stay on this Mac."
        prompt.addButton(withTitle: "Check for Updates")
        prompt.addButton(withTitle: "Cancel")
        guard prompt.runModal() == .alertFirstButtonReturn else { return }
        startConfirmedUpdate(sender) { try await ReleaseClient.latest() }
    }

    @MainActor func startConfirmedUpdate(_ sender: NSMenuItem, fetch: @escaping () async throws -> ReleaseCheck) {
        guard updateTask == nil else { return }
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
                let release = try await fetch()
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
