import AppKit

@MainActor final class ExclusionList {
    private let exclusionList = NSStackView()
    let scrollView = NSScrollView()
    private var exclusionRows: [String: NSView] = [:]
    private var exclusionPlaceholder: [NSView] = []

    init() {
        exclusionList.orientation = .vertical; exclusionList.alignment = .leading; exclusionList.spacing = 14
        let scroll = scrollView; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.drawsBackground = false; scroll.heightAnchor.constraint(equalToConstant: 280).isActive = true
        let document = TopAlignedDocumentView(); document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document; exclusionList.translatesAutoresizingMaskIntoConstraints = false; document.addSubview(exclusionList)
        NSLayoutConstraint.activate([document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            exclusionList.topAnchor.constraint(equalTo: document.topAnchor), exclusionList.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            exclusionList.leadingAnchor.constraint(equalTo: document.leadingAnchor), exclusionList.trailingAnchor.constraint(equalTo: document.trailingAnchor)])
    }

    func identifier(for sender: NSButton) -> String? {
        guard sender.acceptsSettingsInput, let id = sender.identifier?.rawValue,
              let row = exclusionRows[id], sender.isDescendant(of: row) else { return nil }
        return id
    }

    func reload(ids: [String], animated: Bool, motion: SettingsMotion, target: AnyObject, action: Selector) {
        let shouldAnimate = animated && motion.allowsMotion(in: exclusionList)
        let removed = Set(exclusionRows.keys).subtracting(ids)
        let added = ids.filter { exclusionRows[$0] == nil }
        guard !removed.isEmpty || !added.isEmpty || (ids.isEmpty && exclusionPlaceholder.isEmpty) else { return }
        let survivors = ids.compactMap { exclusionRows[$0] }
        let hasVisibleList = exclusionList.window?.isVisible == true && !exclusionList.isHiddenOrHasHiddenAncestor
        let anchor = hasVisibleList ? SettingsListAnchor(in: scrollView, rows: survivors) : nil
        let oldViewport = exclusionList.convert(scrollView.contentView.bounds, from: scrollView.contentView)
        let oldPositions = survivors.map { $0.frame.minY }
        let departingID = shouldAnimate ? removed.sorted().first { id in
            exclusionRows[id].map { oldViewport.intersects($0.frame) } ?? false
        } : nil
        for id in removed {
            if let row = exclusionRows.removeValue(forKey: id) {
                exclusionList.removeArrangedSubview(row)
                if id == departingID { motion.retireRow(row, in: scrollView) }
                else { row.removeFromSuperview() }
            }
        }
        if !ids.isEmpty {
            for view in exclusionPlaceholder {
                exclusionList.removeArrangedSubview(view)
                view.removeFromSuperview()
            }
            exclusionPlaceholder.removeAll()
        } else if exclusionPlaceholder.isEmpty {
            exclusionPlaceholder = [SettingsLayout.text("No exceptions yet.", weight: .semibold),
                SettingsLayout.text("Smoothing is available in every app unless you add it here.", size: 13, secondary: true)]
            for view in exclusionPlaceholder { exclusionList.addArrangedSubview(view) }
        }
        for (index, id) in ids.enumerated() where exclusionRows[id] == nil {
            let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id
            let remove = DesignButton("Remove", target: target, action: action)
            remove.identifier = NSUserInterfaceItemIdentifier(id); remove.setAccessibilityLabel("Remove \(name) from exclusions")
            let labels = SettingsLayout.stack([SettingsLayout.text(name, weight: .semibold), SettingsLayout.text(id, size: 11, secondary: true)], spacing: 4)
            let line = SettingsLayout.stack([labels, NSView(), remove], spacing: 10, horizontal: true)
            exclusionList.insertArrangedSubview(line, at: index)
            exclusionRows[id] = line
            SettingsLayout.fullWidth(line, in: exclusionList)
        }
        guard hasVisibleList, let root = exclusionList.window?.contentView else { return }
        root.layoutSubtreeIfNeeded()
        anchor?.restore(in: scrollView)
        guard shouldAnimate else { return }
        let viewport = exclusionList.convert(scrollView.contentView.bounds, from: scrollView.contentView)
        for (row, oldY) in zip(survivors, oldPositions) where viewport.intersects(row.frame) {
            motion.settle(row, verticalOffset: oldY - oldViewport.minY - (row.frame.minY - viewport.minY))
        }
        for id in added {
            if let row = exclusionRows[id], viewport.intersects(row.frame) {
                motion.fadeIn(row)
            }
        }
    }
}
