import AppKit
import Testing
@testable import SmoothWheelAppCore

struct ReleaseClientTests {
    private let data = Data(#"{"tag_name":"v0.6.0","draft":false,"prerelease":false,"body":" Notes "}"#.utf8)

    @Test func localResponseUsesProductionRequestAndParser() async throws {
        let release = try await ReleaseClient.latest(installed: "0.5.0") { session, request in
            let url = try #require(request.url)
            #expect(url.absoluteString == "https://api.github.com/repos/AntonMazur/SmoothWheel/releases/latest")
            #expect(request.value(forHTTPHeaderField: "User-Agent") == "SmoothWheel")
            #expect(session.configuration.timeoutIntervalForResource == 15)
            #expect(!session.configuration.httpShouldSetCookies)
            #expect(session.configuration.urlCredentialStorage == nil)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (data, response)
        }
        #expect(release.isNewer && release.notes == "Notes")
        #expect(release.releaseURL.absoluteString == "https://github.com/AntonMazur/SmoothWheel/releases/tag/v0.6.0")
    }

    @Test func invalidResponsesAreRejectedBeforeParsing() async throws {
        let url = try #require(URL(string: "https://example.invalid"))
        let failure = try #require(HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil))
        for response in [failure, URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)] {
            do {
                _ = try await ReleaseClient.latest(installed: "0.5.0") { _, _ in (data, response) }
                Issue.record("Unexpected success")
            } catch let error as URLError {
                #expect(error.code == .badServerResponse)
            }
        }
    }

    @Test @MainActor func terminationCancelsSingleRequestAndRestoresMenu() async throws {
        let (suite, defaults) = try presetDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AppDelegate(engine: ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in }),
                              defaults: defaults)
        let item = NSMenuItem(title: "Check for Updates…", action: nil, keyEquivalent: "")
        let original = item.title
        app.startConfirmedUpdate(item) {
            try ReleaseCheck(data: data, installed: "0.5.0")
        }
        let task = try #require(app.updateTask)
        #expect(!item.isEnabled && item.title == "Checking for Updates…")
        app.startConfirmedUpdate(item) {
            Issue.record("Overlapping request")
            throw CancellationError()
        }
        #expect(app.updateTask == task)
        // No suspension on the main actor before termination. Even a successful late result must be ignored.
        app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        #expect(task.isCancelled)
        await task.value
        #expect(app.updateTask == nil)
        #expect(item.isEnabled && item.title == original)
    }
}
