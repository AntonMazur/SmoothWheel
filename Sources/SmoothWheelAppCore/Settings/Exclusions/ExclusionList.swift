import AppKit

@MainActor final class ExclusionList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private static let viewportHeight: CGFloat = 280
    let scrollView = NSScrollView()
    private var initialRows: [ExclusionRow] = []
    private let table = NSTableView()
    private let placeholder = SettingsLayout.stack([
        SettingsLayout.text("No apps added.", weight: .semibold),
        SettingsLayout.text("All apps use your global scrolling settings.", size: 13, secondary: true)
    ], spacing: ExclusionRow.spacing)
    private var ids: [String] = []
    private var choices: [String: AppScrollChoice] = [:]
    private var names: [String: String] = [:]
    private var presets: [SavedScrollPreset] = []
    private var editable = false
    private var change: ((String, AppScrollChoice) -> Void)?

    override init() {
        super.init()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.heightAnchor.constraint(equalToConstant: Self.viewportHeight).isActive = true
        let column = NSTableColumn(identifier: .init("rule"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.style = .plain
        table.headerView = nil
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.autoresizingMask = [.width]
        table.delegate = self
        table.dataSource = self
        scrollView.documentView = table
    }

    // Build at most one viewport of unbound controls with the other settings
    // controls. NSTableView owns all subsequent reuse, including during scrolling.
    func prepareControls(ruleCount: Int) {
        let capacity = Int(ceil(Self.viewportHeight / (ExclusionRow.height + ExclusionRow.spacing)))
        initialRows = (0..<min(ruleCount, capacity)).map { _ in ExclusionRow() }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { ids.count }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        ExclusionRow.height + (row == ids.count - 1 ? 0 : ExclusionRow.spacing)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
        guard let key = tableColumn?.identifier else { return nil }
        let cell = table.makeView(withIdentifier: key, owner: self) ?? NSView(frame: table.frameOfCell(atColumn: 0, row: index))
        cell.identifier = key
        let row = cell.subviews.first as? ExclusionRow ?? initialRows.popLast() ?? ExclusionRow()
        if row.superview == nil {
            cell.addSubview(row)
        }
        row.frame = NSRect(x: 0, y: cell.bounds.height - ExclusionRow.height,
                           width: cell.bounds.width, height: ExclusionRow.height)
        let id = ids[index]
        let name = names[id] ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?
            .deletingPathExtension().lastPathComponent ?? id
        names[id] = name
        row.bind(id: id, name: name)
        row.picker.onSelect = { [weak self, weak row] choice in
            guard let row, row.picker.identifier?.rawValue == id else { return }
            self?.apply(choice, from: row.picker)
        }
        row.remove.target = self
        row.remove.action = #selector(remove(_:))
        update(row, id: id)
        return cell
    }

    @objc private func remove(_ sender: NSButton) { apply(.global, from: sender) }

    private func apply(_ choice: AppScrollChoice, from sender: NSButton) {
        let index = table.row(for: sender)
        guard editable, sender.acceptsSettingsInput, ids.indices.contains(index),
              ids[index] == sender.identifier?.rawValue else { return }
        change?(ids[index], choice)
    }

    private func update(_ row: ExclusionRow, id: String) {
        row.picker.configure(choices[id] ?? .global, presets: presets)
        row.picker.isEnabled = editable
        row.remove.isEnabled = editable
    }

    private func row(at index: Int) -> ExclusionRow? {
        table.view(atColumn: 0, row: index, makeIfNecessary: false)?.subviews.first as? ExclusionRow
    }

    // The native table treats its contents as a single Tab stop. Include buttons
    // beyond the viewport without creating those controls until they are needed.
    func moveFocus(from view: NSView, backwards: Bool, add: NSButton) -> Bool {
        guard editable, view.acceptsSettingsInput, let window = table.window, !ids.isEmpty else { return false }
        var index = table.row(for: view)
        let toPicker: Bool
        if view === table || (backwards && view === add) {
            index = backwards ? ids.count - 1 : 0
            toPicker = !backwards
        } else {
            guard ids.indices.contains(index), let current = row(at: index),
                  view === current.picker || view === current.remove else { return false }
            toPicker = view === current.remove
            if backwards && !toPicker { index -= 1 }
            if !backwards && toPicker { index += 1 }
        }
        guard ids.indices.contains(index) else {
            if backwards { window.selectKeyView(preceding: table) }
            else { return window.makeFirstResponder(add) }
            return true
        }
        guard let destination = revealRow(at: index) else { return false }
        return window.makeFirstResponder(toPicker ? destination.picker : destination.remove)
    }

    func revealPicker(for id: String) -> AppChoiceButton? {
        guard let index = ids.firstIndex(of: id) else { return nil }
        return revealRow(at: index)?.picker
    }

    private func revealRow(at index: Int) -> ExclusionRow? {
        table.scrollRowToVisible(index)
        table.layoutSubtreeIfNeeded()
        return row(at: index)
    }

    private var visibleRows: [ExclusionRow] {
        guard scrollView.documentView === table else { return [] }
        let range = table.rows(in: table.visibleRect)
        return (range.location..<NSMaxRange(range)).compactMap { row(at: $0) }
    }

    func reload(choices: [String: AppScrollChoice], presets: [SavedScrollPreset], editable: Bool,
                animated: Bool, motion: SettingsMotion, change: @escaping (String, AppScrollChoice) -> Void) {
        self.change = change
        let refreshAll = self.presets != presets || self.editable != editable
        self.presets = presets
        self.editable = editable
        let old = self.choices
        self.choices = choices
        let removed = IndexSet(ids.indices.filter { choices[ids[$0]] == nil })
        let structural = !removed.isEmpty || choices.count != ids.count
        table.enumerateAvailableRowViews { [self] _, index in
            if let row = row(at: index), choices[row.id] != nil, refreshAll || old[row.id] != choices[row.id] {
                update(row, id: row.id)
            }
        }
        guard structural || (ids.isEmpty && scrollView.documentView === table) else { return }
        let visible = visibleRows

        let animate = animated && motion.allowsMotion(in: scrollView)
        let survivors = visible.filter { choices[$0.id] != nil }
        let anchor = SettingsListAnchor(in: scrollView, rows: survivors)
        let positions = Dictionary(uniqueKeysWithValues: survivors.map {
            ($0.id, $0.convert($0.bounds, to: nil).minY)
        })
        if animate, let row = visible.first(where: { choices[$0.id] == nil }) {
            motion.retireRow(row, in: scrollView)
        }
        for index in removed { names.removeValue(forKey: ids[index]) }
        let oldLast = ids.last
        ids = choices.keys.sorted()
        if ids.isEmpty {
            table.reloadData()
            let document = TopAlignedDocumentView()
            placeholder.frame = NSRect(origin: .zero, size: placeholder.fittingSize)
            document.frame = placeholder.frame
            document.addSubview(placeholder)
            scrollView.documentView = document
            return
        }
        if old.isEmpty {
            if scrollView.documentView !== table {
                table.frame = scrollView.contentView.bounds
                scrollView.documentView = table
            }
            table.reloadData()
        } else {
            let added = IndexSet(ids.indices.filter { old[ids[$0]] == nil })
            table.beginUpdates()
            table.removeRows(at: removed, withAnimation: [])
            table.insertRows(at: added, withAnimation: [])
            table.endUpdates()
            if oldLast != ids.last {
                var changed = IndexSet(integer: ids.count - 1)
                if let oldLast, let index = ids.firstIndex(of: oldLast) { changed.insert(index) }
                table.noteHeightOfRows(withIndexesChanged: changed)
            }
        }
        scrollView.layoutSubtreeIfNeeded()
        anchor?.restore(in: scrollView)
        table.layoutSubtreeIfNeeded()
        guard animate else { return }
        for row in visibleRows {
            let id = row.id
            if let y = positions[id] {
                motion.settle(row, verticalOffset: y - row.convert(row.bounds, to: nil).minY)
            } else if old[id] == nil {
                motion.fadeIn(row)
            }
        }
    }
}
