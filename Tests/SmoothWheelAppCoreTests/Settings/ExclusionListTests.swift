import AppKit
import Testing
@testable import SmoothWheelAppCore

@Test @MainActor func perAppListRecyclesRowsAndRejectsStaleActions() throws {
    _ = NSApplication.shared
    let (suite, defaults) = try presetDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
    let app = AppDelegate(engine: engine, defaults: defaults)
    let ids = (0..<150).map { String(format: "test.fixture.%03d", $0) }
    engine.excluded = Set(ids)
    let settings = SettingsWindowController(coordinator: app, reduceMotion: { true })
    app.settings = settings
    let window = try #require(settings.window)
    let root = try #require(window.contentView)
    func rows(_ view: NSView) -> [ExclusionRow] {
        if let row = view as? ExclusionRow { return [row] }
        return view.subviews.flatMap(rows)
    }
    window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
    defer { window.close(); engine.stop() }
    #expect(rows(root).isEmpty)
    window.orderBack(nil)
    root.layoutSubtreeIfNeeded()
    let prepared = rows(root)
    #expect(prepared.count == 6)
    #expect(prepared.allSatisfy { !$0.acceptsSettingsInput })
    let before = try #require(prepared.first { $0.id == ids[0] })
    before.picker.onSelect?(.builtIn(.relaxed))
    #expect(engine.excluded == Set(ids))
    try app.setAppChoice(.builtIn(.precise), for: ids[0])
    settings.select(1)
    root.layoutSubtreeIfNeeded()
    let initial = rows(root)
    let first = try #require(initial.first { $0.id == ids[0] })
    let table = try #require(first.enclosingScrollView?.documentView as? NSTableView)
    #expect(first.picker.title == "Precise")
    try app.setAppChoice(.native, for: ids[0])
    #expect(table.numberOfRows == 150)
    #expect(initial.count <= 7)
    let documentHeight: CGFloat = 149 * 52 + 38
    #expect(table.rect(ofRow: 149).maxY == documentHeight)
    func tab(back: Bool = false) throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: back ? [.shift] : [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\t",
            charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
        window.sendEvent(event)
    }
    let late = try #require(first.picker.onSelect)
    let menu = AppScrollMenu.make(for: ids[0], selected: .native, presets: [], includeGlobal: false,
                                  target: first.picker, action: #selector(AppChoiceButton.selectChoice(_:)))
    window.makeFirstResponder(table)
    try tab()
    #expect(window.firstResponder === first.picker)
    try tab()
    #expect(window.firstResponder === first.remove)
    for _ in 0..<13 { try tab() }
    #expect((window.firstResponder as? AppChoiceButton)?.identifier?.rawValue == ids[7])
    try tab(back: true)
    #expect((window.firstResponder as? NSButton)?.identifier?.rawValue == ids[6])
    window.makeFirstResponder(nil)
    table.scrollRowToVisible(0)
    table.layoutSubtreeIfNeeded()
    for index in [40, 80, 149] {
        table.scrollRowToVisible(index)
        table.layoutSubtreeIfNeeded()
        let current = rows(root)
        #expect(current.count <= 7)
        #expect(current.contains { $0.id == ids[index] })
        #expect(Set(current.map(\.id)).count == current.count)
    }
    late(.builtIn(.precise))
    menu.performActionForItem(at: menu.indexOfItem(withTitle: "Relaxed"))
    #expect(engine.excluded == Set(ids))
    #expect(engine.appConfigurations.isEmpty)

    let last = try #require(rows(root).first { $0.id == ids[149] })
    #expect(last.picker.accessibilityLabel() == "Scrolling for \(ids[149])")
    #expect(last.remove.accessibilityLabel() == "Remove scrolling rule for \(ids[149])")
    last.picker.onSelect?(.builtIn(.relaxed))
    #expect(app.appChoices[ids[149]] == .builtIn(.relaxed))
    #expect(window.firstResponder === last.picker)
    last.remove.performClick(nil)
    #expect(app.appChoices[ids[149]] == nil)
    #expect(engine.excluded == Set(ids.dropLast()))

    // Confirming an addition beyond the viewport must mount and focus that picker.
    table.scrollRowToVisible(0)
    table.layoutSubtreeIfNeeded()
    settings.showAppChoice(id: ids[149], name: ids[149])
    let panel = try #require(settings.presetPresentation as? AppChoiceController)
    panel.confirm.performClick(nil)
    let revealed = try #require(window.firstResponder as? AppChoiceButton)
    #expect(revealed.identifier?.rawValue == ids[149])
    #expect(revealed.visibleRect.height == revealed.bounds.height)
    try tab()
    #expect((window.firstResponder as? NSButton)?.title == "Remove")
    try tab()
    #expect((window.firstResponder as? NSView)?.isDescendant(of: table) != true)
    #expect((window.firstResponder as? NSButton)?.title == "Add an application…")
    try tab(back: true)
    #expect((window.firstResponder as? NSButton)?.identifier?.rawValue == ids[149])
    #expect(engine.excluded == Set(ids))
}
