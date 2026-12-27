import AppKit
import ApplicationServices
import UniformTypeIdentifiers

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private unowned let coordinator: SettingsCoordinating
    private let content = SettingsContentView()
    private let motion: SettingsMotion
    private let settingsScene = SettingsSurface()
    private let settingsBody = SettingsSurface()
    private var managerScene: SettingsSurface?
    private let controls = SettingsPages()
    private var pages: [SettingsSurface] = []
    private var selectedPage: Int?
    private let navigation = PresetControl(labels: ["Scrolling", "Per app", "Playground"], raisedSelection: true)
    private(set) var presetPresentation: NSViewController?
    private(set) var presetManager: PresetManagerController?
    private var presetOverlay: PresetOverlay?
    private var presetPanel: SettingsSurface?
    private let aura = NSImageView()

    private let canPresentNotice: (NSWindow) -> Bool
    private let permissionGranted: () -> Bool
    private let resourceURL: (String) -> URL?
    private let allowsDecorativeBackground: () -> Bool
    init(coordinator: SettingsCoordinating, permissionGranted: @escaping () -> Bool = { AXIsProcessTrusted() },
         canPresentNotice: @escaping (NSWindow) -> Bool = { $0.isKeyWindow && $0.occlusionState.contains(.visible) },
         resourceURL: @escaping (String) -> URL? = { Bundle.main.url(forResource: $0, withExtension: "png") },
         allowsDecorativeBackground: @escaping () -> Bool = {
             !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency && !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
         }, reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        motion = SettingsMotion(reduceMotion: reduceMotion)
        self.permissionGranted = permissionGranted
        self.canPresentNotice = canPresentNotice
        self.resourceURL = resourceURL
        self.allowsDecorativeBackground = allowsDecorativeBackground
        self.coordinator = coordinator
        let window = SettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660),
            styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "SmoothWheel"; window.titleVisibility = .hidden
        // Reserve the real AppKit titlebar so native window controls remain visible
        // above the custom settings content.
        window.titlebarAppearsTransparent = false; window.isReleasedWhenClosed = false
        window.backgroundColor = DesignTokens.paper
        window.isMovableByWindowBackground = true
        // Explicit preview flags affect only this process, never system appearance or saved preferences.
        if CommandLine.arguments.contains("--preview-light") { window.appearance = NSAppearance(named: .aqua) }
        if CommandLine.arguments.contains("--preview-dark") { window.appearance = NSAppearance(named: .darkAqua) }
        window.center()
        super.init(window: window)
        window.delegate = self
        // Prepare only the first viewport with the window. The controller also
        // exists during menu-only sessions, where no list work is needed.
        window.onFirstShow = { [weak self] in
            guard let self, self.selectedPage != 1 else { return }
            self.loadAppRules(animated: false)
            self.controls.exclusions.prepareFirstViewport()
        }
        window.onTab = { [weak self] view, backwards in
            guard let self, self.selectedPage == 1, self.presetPresentation == nil else { return false }
            return self.controls.exclusions.moveFocus(from: view, backwards: backwards, add: self.controls.addApp)
        }
        content.onAppearanceChange = { [weak self] in self?.finishMotion() }
        build()
        window.setContentSize(NSSize(width: 560, height: 660))
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError("Use init(coordinator:)") }

    func windowWillClose(_ notification: Notification) {
        finishMotion()
        dismissPresetPresentation(animated: false, checkNotice: false)
    }

    func windowDidBecomeKey(_ notification: Notification) { presentNoticeIfNeeded() }
    func windowDidChangeOcclusionState(_ notification: Notification) { presentNoticeIfNeeded() }
    func windowDidEndSheet(_ notification: Notification) { presentNoticeIfNeeded() }

    private func presentNoticeIfNeeded() {
        guard selectedPage == 0, presetManager == nil, presetPresentation == nil,
              let window, window.isVisible, window.attachedSheet == nil, canPresentNotice(window),
              let result = coordinator.pendingPresetNotice else { return }
        switch result {
        case .failure(let error):
            coordinator.acknowledgePresetNotice()
            showPresetError(error)
        case .success(let notice):
            guard notice.matches(coordinator.presetSelection) else {
                coordinator.acknowledgePresetNotice()
                return
            }
            let alert = PresetNoticeController(notice: notice)
            alert.onClose = { [weak self, weak alert] in
                guard let self, let alert, self.presetPresentation === alert else { return }
                self.dismissPresetPresentation()
            }
            presentPreset(alert)
            window.makeFirstResponder(alert.confirm)
            coordinator.acknowledgePresetNotice()
        }
    }

    @objc private func displayOptionsChanged() {
        finishMotion()
        refresh()
    }

    private func finishMotion() {
        motion.finish()
        controls.activeSwitch?.finishTransition()
        controls.reverse?.finishTransition()
    }

    private func build() {
        guard let windowContent = window?.contentView else { return }
        windowContent.setAccessibilityElement(true)
        windowContent.setAccessibilityRole(.group)
        windowContent.setAccessibilityLabel("SmoothWheel settings")
        let paper = DesignSurface(); paper.fill = DesignTokens.paper; paper.radius = 0; paper.outlined = false
        SettingsLayout.pin(paper, to: windowContent)
        SettingsLayout.pin(settingsScene, to: windowContent)
        SettingsLayout.pin(settingsBody, to: settingsScene)
        let root = settingsBody
        if let url = resourceURL("heading-aura") { aura.image = NSImage(contentsOf: url) }
        aura.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        aura.setContentCompressionResistancePriority(.init(1), for: .vertical)
        aura.setContentHuggingPriority(.init(1), for: .horizontal)
        aura.setContentHuggingPriority(.init(1), for: .vertical)
        aura.imageScaling = .scaleAxesIndependently; aura.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(aura)
        NSLayoutConstraint.activate([aura.leadingAnchor.constraint(equalTo: root.leadingAnchor), aura.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            aura.topAnchor.constraint(equalTo: root.topAnchor, constant: 112), aura.heightAnchor.constraint(equalToConstant: 122)])
        let mark = NSImageView()
        if let url = resourceURL("brand-mark") { mark.image = NSImage(contentsOf: url) }
        mark.imageScaling = .scaleProportionallyUpOrDown
        mark.widthAnchor.constraint(equalToConstant: 44).isActive = true; mark.heightAnchor.constraint(equalToConstant: 28).isActive = true
        let brand = SettingsLayout.stack([mark, SettingsLayout.text("SmoothWheel", size: 25, weight: .bold)], spacing: 8, horizontal: true)
        brand.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(brand)
        NSLayoutConstraint.activate([brand.centerXAnchor.constraint(equalTo: root.centerXAnchor), brand.topAnchor.constraint(equalTo: root.topAnchor, constant: 27)])
        navigation.target = self; navigation.action = #selector(navigate)
        navigation.setAccessibilityElement(true)
        navigation.setAccessibilityRole(.group)
        navigation.setAccessibilityLabel("Settings sections")
        navigation.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(navigation)
        NSLayoutConstraint.activate([navigation.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            navigation.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24), navigation.topAnchor.constraint(equalTo: root.topAnchor, constant: 76),
            navigation.heightAnchor.constraint(equalToConstant: 42)])
        content.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(content)
        NSLayoutConstraint.activate([content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18), content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: 148), content.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10)])
        pages = controls.build(configuration: coordinator.configuration, actions: coordinator, target: self,
                               change: #selector(changeSettings), showLibrary: #selector(showPresetLibrary),
                               addExclusion: #selector(addExclusion))
        for page in pages {
            SettingsLayout.pin(page, to: content)
            page.isHidden = true
            page.isInteractive = false
        }
        select(0)
    }
    @objc private func navigate() {
        guard !(presetPresentation?.view is DesignAlertPanel) else {
            navigation.selectedIndex = selectedPage ?? 0
            return
        }
        select(navigation.selectedIndex)
    }
    func select(_ index: Int) {
        guard pages.indices.contains(index) else { return }
        let previous = selectedPage.map { pages[$0] }
        let next = pages[index]
        let manager = managerScene
        let changing = manager != nil || previous !== next
        dismissPresetPresentation(animated: !changing, checkNotice: false)
        let sceneOpacity = manager == nil ? nil : restoreSettingsScene()
        navigation.selectedIndex = index
        selectedPage = index
        if changing {
            let opacity = motion.activate(next)
            var crossfade = false
            if let previous, previous !== next {
                releaseFocus(in: previous)
                if manager == nil {
                    crossfade = motion.retire(previous) { previous.isHidden = true }
                } else {
                    previous.isInteractive = false
                    previous.isHidden = true
                }
            }
            if let manager {
                releaseFocus(in: manager)
                motion.retire(manager) { manager.removeFromSuperview() }
            } else if crossfade || opacity != nil {
                motion.fadeIn(next, from: opacity)
            }
            if let sceneOpacity { motion.fadeIn(settingsScene, from: sceneOpacity) }
        }
        if index == 1 { reloadExclusions(animated: false) }
        updateAccessibility()
        presentNoticeIfNeeded()
    }
    func refresh() {
        if let alert = presetPresentation as? PresetNoticeController, !alert.notice.matches(coordinator.presetSelection) {
            dismissPresetPresentation()
        }
        let trusted = permissionGranted()
        let animateSwitches = motion.allowsMotion(in: controls.activeSwitch) && !controls.activeSwitch.isHiddenOrHasHiddenAncestor
        controls.activeSwitch.setConfirmedState(coordinator.smoothingEnabled ? .on : .off, animated: animateSwitches)
        controls.reverse.setConfirmedState(coordinator.configuration.reversed ? .on : .off, animated: animateSwitches)
        controls.permissionTitle.stringValue = trusted ? "Accessibility is ready" : "Accessibility setup"
        controls.permissionDetail.stringValue = trusted ? "SmoothWheel can control scrolling." : "Allow SmoothWheel to control scrolling."
        controls.speedValue.stringValue = String(format: "%.1f×", coordinator.configuration.speed)
        controls.smoothValue.stringValue = String(format: "%.0f%%", coordinator.configuration.smoothing * 100)
        let title = coordinator.presetTitle
        controls.presetButton.title = title
        controls.presetButton.invalidateIntrinsicContentSize()
        controls.presetButton.toolTip = title
        controls.presetButton.setAccessibilityValue(title)
        let dark = window?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        aura.isHidden = dark || !allowsDecorativeBackground()
    }
    func synchronizeControls() {
        controls.speed.doubleValue = coordinator.configuration.speed; controls.smooth.doubleValue = coordinator.configuration.smoothing
        refresh()
    }
    @objc private func changeSettings() {
        coordinator.changeSettings(ScrollConfiguration(speed: controls.speed.doubleValue, smoothing: controls.smooth.doubleValue,
                                                       reversed: controls.reverse.state == .on))
    }
    @objc func showPresetLibrary() {
        let previous = managerScene
        if previous != nil { dismissPresetPresentation(animated: false, checkNotice: false) }
        let opacity = previous == nil ? nil : restoreSettingsScene()
        let library = makePresetLibrary()
        presentPreset(library, animate: previous == nil)
        library.focusSelection()
        if let previous { motion.retire(previous) { previous.removeFromSuperview() } }
        if let opacity { motion.fadeIn(settingsScene, from: opacity) }
    }

    private func makePresetLibrary() -> PresetLibraryController {
        let library = PresetLibraryController(coordinator: coordinator)
        library.onClose = { [weak self] in self?.dismissPresetPresentation() }
        library.onSave = { [weak self] in self?.showPresetName() }
        library.onManage = { [weak self] in self?.showPresetManager() }
        library.onReset = { [weak self] in self?.confirmPresetReset() }
        library.onError = { [weak self] error in self?.showPresetError(error) }
        return library
    }
    func showPresetManager(selecting id: UUID? = nil) {
        guard let root = window?.contentView else { return }
        let previous = managerScene ?? settingsScene
        let overlay = releasePresetPresentation()
        releaseFocus(in: previous)
        let selection = coordinator.presetSelection
        let manager = PresetManagerController(presets: selection.presets, activeID: selection.activeID, selectedID: id)
        manager.onBack = { [weak self] in self?.showPresetLibrary() }
        manager.onRename = { [weak self] id in self?.showPresetName(renaming: id) }
        manager.onDelete = { [weak self] id in self?.confirmPresetDeletion(id) }
        let scene = SettingsSurface()
        SettingsLayout.pin(scene, to: root)
        manager.view.nextResponder = manager
        SettingsLayout.pin(manager.view, to: scene, inset: 18)
        managerScene = scene
        presetManager = manager
        updateAccessibility()
        manager.focusSelection()
        let fading = motion.retire(previous) { [settingsScene] in
            overlay?.removeFromSuperview()
            if previous === settingsScene { previous.isHidden = true }
            else { previous.removeFromSuperview() }
        }
        if fading { motion.fadeIn(scene) }
    }

    private func restoreSettingsScene() -> Float? {
        managerScene = nil
        presetManager = nil
        let opacity = motion.activate(settingsScene)
        for case let overlay as PresetOverlay in settingsScene.subviews { overlay.removeFromSuperview() }
        refresh()
        return opacity
    }

    private func releaseFocus(in surface: NSView) {
        if let first = window?.firstResponder as? NSView, first.isDescendant(of: surface) {
            window?.makeFirstResponder(nil)
        }
    }

    func showPresetName(renaming id: UUID? = nil) {
        let library = presetPresentation as? PresetLibraryController
        let edit = coordinator.editPreset(renaming: id)
        var created: SavedScrollPreset?
        let editor = PresetNameController(renaming: id != nil, name: edit.name, validate: edit.validate,
                                          save: { created = try edit.commit($0) })
        editor.onClose = { [weak self, weak editor] saved in
            guard let self, let editor, self.presetPresentation === editor else { return }
            if saved {
                self.synchronizeControls()
                if let manager = self.presetManager, let id, let renamed = self.coordinator.presetSelection.presets.first(where: { $0.id == id }) {
                    self.dismissPresetPresentation()
                    manager.updateName(renamed)
                } else if library != nil, let created {
                    let updated = self.makePresetLibrary()
                    self.presentPreset(updated)
                    if let row = updated.revealSavedPreset(created.id) {
                        self.motion.fadeIn(row, duration: DesignTokens.Motion.normal)
                    }
                } else {
                    self.dismissPresetPresentation()
                }
            } else if let library {
                self.presentPreset(library)
                library.focusSave()
            } else {
                self.dismissPresetPresentation(restoring: self.presetManager?.rename)
            }
        }
        presentPreset(editor)
        window?.makeFirstResponder(editor.nameField)
    }
    func dismissPresetPresentation(restoring focus: NSView? = nil, animated: Bool = true, checkNotice: Bool = true) {
        guard let overlay = releasePresetPresentation() else { return }
        controls.presetButton.clearPointerHover()
        presetManager?.setPanelPresented(false)
        updateAccessibility()
        if let focus {
            window?.makeFirstResponder(focus)
        } else if let presetManager {
            presetManager.focusSelection()
        } else {
            window?.makeFirstResponder(controls.presetButton)
        }
        motion.retire(overlay, animated: animated) { overlay.removeFromSuperview() }
        if checkNotice { presentNoticeIfNeeded() }
    }

    private func releasePresetPresentation() -> PresetOverlay? {
        guard let overlay = presetOverlay else { return nil }
        releaseFocus(in: overlay)
        overlay.isInteractive = false
        overlay.onClose = nil
        if overlay.superview === settingsScene { settingsBody.isInteractive = true }
        presetOverlay = nil
        presetPanel = nil
        presetPresentation = nil
        return overlay
    }

    private func presentPreset(_ controller: NSViewController, animate: Bool = true) {
        let scene = managerScene ?? settingsScene
        // Freshly mounted scenes may not have their initial geometry yet.
        if scene.bounds.isEmpty { scene.superview?.layoutSubtreeIfNeeded() }
        controls.presetButton.clearPointerHover()
        let previous = presetPanel
        let previousCard = presetPresentation?.view as? PresetCard
        let previousFrame = presetPresentation?.view.frame
        if let previous { releaseFocus(in: previous) }
        let retiringOverlay = motion.departingView() as? PresetOverlay
        let reuseOverlay = retiringOverlay?.superview === scene ? retiringOverlay : nil
        let overlay = presetOverlay ?? reuseOverlay ?? PresetOverlay(frame: scene.bounds)
        let overlayOpacity = reuseOverlay.map { motion.activate($0) } ?? nil
        if reuseOverlay != nil { overlay.subviews.forEach { $0.removeFromSuperview() } }
        let panel = controller.view
        (panel as? PresetCard)?.contentView.isHidden = false
        let wrapper = (panel.superview as? SettingsSurface) ?? SettingsSurface(frame: scene.bounds)
        let panelOpacity = motion.activate(wrapper)
        wrapper.autoresizingMask = [.width, .height]
        switch controller {
        case is PresetNoticeController: overlay.style = .notice
        case is PresetDeleteController: overlay.style = .delete
        default: overlay.style = .standard
        }
        overlay.autoresizingMask = [.width, .height]
        overlay.onClose = { [weak controller] in controller?.cancelOperation(nil) }
        overlay.panel = panel
        panel.nextResponder = controller
        panel.frame.origin = NSPoint(x: (scene.bounds.width - panel.frame.width) / 2,
                                     y: (scene.bounds.height - panel.frame.height) / 2 - 32)
        panel.wantsLayer = true
        panel.layer?.shadowColor = NSColor.black.cgColor; panel.layer?.shadowOpacity = 0.12
        panel.layer?.shadowRadius = 16; panel.layer?.shadowOffset = CGSize(width: 0, height: -4)
        if panel.superview !== wrapper { wrapper.addSubview(panel) }
        if wrapper.superview !== overlay { overlay.addSubview(wrapper) }
        if overlay.superview !== scene { scene.addSubview(overlay) }
        presetOverlay = overlay
        presetPanel = wrapper
        presetPresentation = controller
        if scene === settingsScene { settingsBody.isInteractive = false }
        presetManager?.setPanelPresented(true)
        updateAccessibility()
        if let previous, previous !== wrapper, let previousFrame {
            // Only the outgoing card's background participates in a panel replacement.
            previousCard?.contentView.isHidden = true
            motion.swapPanels(previous, with: wrapper, in: overlay,
                              incomingCoversPrevious: panel.frame.contains(previousFrame),
                              incomingOpacity: panelOpacity, animated: animate)
        } else if previous == nil, animate {
            motion.fadeIn(overlay, from: overlayOpacity)
        }
    }

    private func updateAccessibility() {
        guard let root = window?.contentView else { return }
        if let panel = presetPresentation?.view {
            root.setAccessibilityChildren([panel])
        } else if let manager = presetManager {
            root.setAccessibilityChildren([manager.view])
        } else {
            root.setAccessibilityChildren([navigation] + (selectedPage.map { [pages[$0]] } ?? []))
        }
    }
    private func confirmPresetDeletion(_ id: UUID) {
        guard let window, window.attachedSheet == nil, presetPresentation == nil,
              presetManager != nil,
              let preset = coordinator.presetSelection.presets.first(where: { $0.id == id }) else { return }
        let affected = coordinator.appChoices.values.filter { $0 == .saved(id) }.count
        let confirmation = PresetDeleteController(name: preset.name, affectedApps: affected)
        confirmation.onCancel = { [weak self, weak confirmation] in
            guard let self, let confirmation, self.presetPresentation === confirmation else { return }
            self.dismissPresetPresentation(restoring: self.presetManager?.delete)
        }
        confirmation.onDelete = { [weak self, weak confirmation] in
            guard let self, let confirmation, self.presetPresentation === confirmation else { return }
            do {
                guard self.coordinator.appChoices.values.filter({ $0 == .saved(id) }).count == affected else {
                    throw AppAssignmentError.stale
                }
                try self.coordinator.deletePreset(id)
                self.synchronizeControls()
                if let manager = self.presetManager, manager.rows.count > 1 {
                    self.dismissPresetPresentation(restoring: manager.delete)
                    if !manager.removePreset(id, motion: self.motion) { self.showPresetManager() }
                } else {
                    self.showPresetManager()
                }
            } catch {
                self.showPresetError(error)
            }
        }
        presentPreset(confirmation)
        window.makeFirstResponder(confirmation.cancel)
    }
    private func confirmPresetReset() {
        guard let window else { return }
        dismissPresetPresentation(checkNotice: false)
        let alert = NSAlert(); alert.messageText = "Reset saved presets?"
        alert.informativeText = "This removes the unreadable saved collection. Your current scrolling settings and exclusions stay unchanged."
        alert.addButton(withTitle: "Reset saved presets"); alert.addButton(withTitle: "Cancel")
        alert.buttons[0].hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            if response == .alertFirstButtonReturn {
                do { try self.coordinator.resetPresets(); self.synchronizeControls() }
                catch { self.showPresetError(error); return }
            }
            self.showPresetLibrary()
        }
    }
    func showPresetError(_ error: Error) {
        guard let window else { return }
        dismissPresetPresentation(checkNotice: false)
        let alert = NSAlert(); alert.messageText = "Couldn’t change presets"
        alert.informativeText = error.localizedDescription; alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window)
    }
    @objc private func addExclusion() {
        guard let window, selectedPage == 1, presetPresentation == nil, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose an application"
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, self.selectedPage == 1, self.window?.isVisible == true else { return }
            guard response == .OK, let url = panel.url else {
                self.window?.makeFirstResponder(self.controls.addApp)
                return
            }
            guard let id = Bundle(url: url)?.bundleIdentifier, AppPresetAssignments.validID(id) else {
                self.showPresetError(AppAssignmentError.invalidApp)
                return
            }
            self.showAppChoice(id: id, name: url.deletingPathExtension().lastPathComponent)
        }
    }

    func showAppChoice(id: String, name: String) {
        guard selectedPage == 1, presetPresentation == nil, !coordinator.assignmentsUnreadable else { return }
        let current = coordinator.appChoices[id]
        let editor = AppChoiceController(id: id, name: name, current: current, presets: coordinator.presetSelection.presets)
        editor.onFinish = { [weak self, weak editor] choice in
            guard let self, let editor, self.presetPresentation === editor else { return }
            self.dismissPresetPresentation(restoring: self.controls.addApp)
            guard let choice else { return }
            guard self.coordinator.appChoices[id] == current else {
                self.showPresetError(AppAssignmentError.stale)
                return
            }
            self.changeAppChoice(id, choice)
        }
        presentPreset(editor)
        window?.makeFirstResponder(editor.picker)
    }

    func reloadExclusions(animated: Bool = true) {
        guard selectedPage == 1 else { return }
        loadAppRules(animated: animated)
    }

    private func loadAppRules(animated: Bool) {
        let choices = coordinator.appChoices
        let presets = coordinator.presetSelection.presets
        let editable = !coordinator.assignmentsUnreadable
        controls.addApp.isEnabled = editable
        if !editable {
            controls.appHint.stringValue = "Per-app presets are unreadable. Your settings are preserved."
        } else if choices.values.contains(where: { $0.unavailable(in: presets) }) {
            controls.appHint.stringValue = "Unavailable presets use global settings. Choose a replacement."
        } else {
            controls.appHint.stringValue = "Choose a preset or keep an app’s native scrolling."
        }
        controls.exclusions.reload(choices: choices, presets: presets, editable: editable,
                                   animated: animated, motion: motion) { [weak self] id, choice in
            self?.changeAppChoice(id, choice)
        }
    }

    private func changeAppChoice(_ id: String, _ choice: AppScrollChoice) {
        do {
            try coordinator.setAppChoice(choice, for: id)
            let focus = controls.exclusions.revealPicker(for: id) ?? controls.addApp
            focus.scrollToVisible(focus.bounds)
            window?.makeFirstResponder(focus)
        } catch { showPresetError(error) }
    }
}
