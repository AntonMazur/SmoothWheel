import AppKit
import Testing
@testable import SmoothWheelAppCore

@MainActor private func notesPanel(_ body: String, installed: String = "0.5.0",
                                   size: NSSize = NSSize(width: 1280, height: 800)) throws -> ReleaseNotesPanel {
    _ = NSApplication.shared
    let data = try JSONSerialization.data(withJSONObject: [
        "tag_name": "v0.4.0", "draft": false, "prerelease": false, "body": body
    ])
    return ReleaseNotesPanel(release: try ReleaseCheck(data: data, installed: installed), screenSize: size)
}

@Test @MainActor func completeReleaseNotesScrollToFinalLineWithoutMovingActions() throws {
    let token = String(repeating: "a", count: 1800)
    let lines = (1...5).map { "- Change \($0). " + String(repeating: "Wrapping details. ", count: 10) }
    let body = lines.joined(separator: "\r\n") + """

    ### More
    \(token)
    <table><tr><td><img src="https://example.invalid/icon" alt="Screenshot"></td></tr></table>
    [Last paragraph](https://example.invalid/notes) with **the final words**.
    """
    for size in [NSSize(width: 1280, height: 800), NSSize(width: 390, height: 500)] {
        let panel = try notesPanel(body, size: size)
        defer { panel.close() }
        let text = panel.notes
        #expect(text.string.filter { $0 == "•" }.count == 5)
        #expect(text.string.contains(token))
        #expect(text.string.contains("Screenshot"))
        #expect(!text.string.contains("<img"))
        #expect(text.string.hasSuffix("Last paragraph with the final words."))
        #expect(panel.frame.height <= size.height)
        #expect(panel.frame.width <= size.width)
        #expect(panel.scroll.hasVerticalScroller && !panel.scroll.hasHorizontalScroller)
        let layout = try #require(text.layoutManager)
        let container = try #require(text.textContainer)
        layout.ensureLayout(for: container)
        let bounds = layout.usedRect(for: container)
        #expect(bounds.maxX <= panel.scroll.contentSize.width)
        #expect(bounds.maxY <= text.frame.height)
        let footer = panel.github.frame
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "\u{f72b}",
            charactersIgnoringModifiers: "\u{f72b}", isARepeat: false, keyCode: 119))
        panel.sendEvent(key)
        #expect(panel.scroll.contentView.bounds.maxY >= bounds.maxY)
        #expect(panel.github.frame == footer && panel.github.frame.minY > panel.scroll.frame.maxY)
        #expect(panel.github.frame.width >= panel.github.intrinsicContentSize.width)
        #expect(panel.dismiss.primary && !panel.github.primary)
    }
}

@Test @MainActor func shortAndEmptyReleaseNotesFitAndReflectAvailableUpdate() throws {
    for body in ["", "One change."] {
        let panel = try notesPanel(body, installed: "0.3.17")
        defer { panel.close() }
        #expect(!panel.scroll.hasVerticalScroller)
        #expect(panel.notes.string == (body.isEmpty ? "No release notes were published for this version." : body))
        #expect(panel.github.primary && !panel.dismiss.primary)
        #expect(panel.dismiss.title == "Later")
        #expect(panel.frame.height < 320)
    }
}
