import AppKit

/// One set of controls per window. AppKit keeps the action targets weak.
@MainActor final class SettingsPages {
    let permissionTitle = NSTextField(labelWithString: "Accessibility setup")
    let permissionDetail = NSTextField(wrappingLabelWithString: "Allow SmoothWheel to control scrolling.")
    private(set) var activeSwitch: DesignSwitch!
    private(set) var reverse: DesignSwitch!
    let speed = NSSlider()
    let smooth = NSSlider()
    let speedValue = NSTextField(labelWithString: "")
    let smoothValue = NSTextField(labelWithString: "")
    let presetButton = PresetFocusButton("Balanced")
    let exclusions = ExclusionList()
    let addApp = DesignButton("Add an application…")
    let appHint = SettingsLayout.text("Choose a preset or keep an app’s native scrolling.", secondary: true)

    func build(configuration: ScrollConfiguration, actions: SettingsActions, target: AnyObject,
               change: Selector, showLibrary: Selector, addExclusion: Selector) -> [SettingsSurface] {
        [scrollingPage(configuration: configuration, actions: actions, target: target,
                       change: change, showLibrary: showLibrary),
         exclusionsPage(target: target, addExclusion: addExclusion),
         playgroundPage()]
    }

    private func card(_ body: NSView, inset: CGFloat = 18) -> NSView {
        let box = DesignSurface(layerBackground: body is NSScrollView)
        SettingsLayout.pin(body, to: box, inset: inset)
        return box
    }
    private func separator() -> NSView {
        let line = DesignSurface(); line.fill = DesignTokens.line; line.outlined = false; line.radius = 0
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true; return line
    }
    private func page(_ views: [NSView], spacing: CGFloat = DesignTokens.Space.md) -> SettingsSurface {
        let body = SettingsLayout.stack(views, spacing: spacing)
        for view in views { SettingsLayout.fullWidth(view, in: body) }
        let wrapper = SettingsSurface(); body.translatesAutoresizingMaskIntoConstraints = false; wrapper.addSubview(body)
        wrapper.setAccessibilityElement(true)
        wrapper.setAccessibilityRole(.group)
        NSLayoutConstraint.activate([body.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor), body.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            body.topAnchor.constraint(equalTo: wrapper.topAnchor)])
        return wrapper
    }
    private func sliderRow(_ label: String, slider: NSSlider, value: NSTextField) -> NSView {
        let title = SettingsLayout.text(label, size: 16, weight: .medium)
        title.widthAnchor.constraint(equalToConstant: 122).isActive = true
        value.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium); value.textColor = DesignTokens.text
        value.alignment = .right; value.widthAnchor.constraint(equalToConstant: 48).isActive = true
        slider.heightAnchor.constraint(equalToConstant: DesignTokens.Control.sliderHeight).isActive = true
        return SettingsLayout.stack([title, slider, value], spacing: 10, horizontal: true)
    }
    private func permissionRow(actions: SettingsActions) -> NSView {
        permissionTitle.font = .systemFont(ofSize: 14, weight: .semibold); permissionTitle.textColor = DesignTokens.text
        permissionDetail.font = .systemFont(ofSize: 12); permissionDetail.textColor = DesignTokens.textMuted
        let symbol = NSImageView(image: NSImage(systemSymbolName: "figure.arms.open", accessibilityDescription: nil)!)
        symbol.symbolConfiguration = .init(pointSize: 25, weight: .regular); symbol.contentTintColor = DesignTokens.text
        let disc = DesignSurface(); disc.fill = DesignTokens.accentWash; disc.radius = 23; disc.outlined = false
        SettingsLayout.pin(symbol, to: disc, inset: 10)
        disc.widthAnchor.constraint(equalToConstant: 46).isActive = true; disc.heightAnchor.constraint(equalToConstant: 46).isActive = true
        let permissionButton = DesignButton("Open Settings", target: actions, action: #selector(SettingsActions.openPermissions))
        permissionButton.widthAnchor.constraint(equalToConstant: 124).isActive = true
        let labels = SettingsLayout.stack([permissionTitle, permissionDetail], spacing: 3)
        labels.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return card(SettingsLayout.stack([disc, labels, NSView(), permissionButton], spacing: 12, horizontal: true), inset: 12)
    }
    private func scrollingPage(configuration: ScrollConfiguration, actions: SettingsActions, target: AnyObject,
                               change: Selector, showLibrary: Selector) -> SettingsSurface {
        activeSwitch = DesignSwitch(label: "Enable smooth scrolling", target: actions, action: #selector(SettingsActions.toggle))
        reverse = DesignSwitch(label: "Reverse mouse scroll direction", target: target, action: change)
        let enable = SettingsLayout.stack([SettingsLayout.text("Enable smoothing", size: 20, weight: .medium), NSView(), activeSwitch], horizontal: true)
        let enableCard = card(enable)
        enableCard.heightAnchor.constraint(equalToConstant: 66).isActive = true
        for slider in [speed, smooth] { slider.cell = DesignSliderCell(); slider.target = target; slider.action = change; slider.isContinuous = true }
        speed.minValue = 0.3; speed.maxValue = 3; speed.doubleValue = configuration.speed; speed.setAccessibilityLabel("Scroll speed")
        smooth.minValue = 0; smooth.maxValue = 1; smooth.doubleValue = configuration.smoothing; smooth.setAccessibilityLabel("Smoothing amount")
        presetButton.target = target; presetButton.action = showLibrary
        presetButton.setAccessibilityLabel("Choose a scrolling preset")
        presetButton.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
        presetButton.setContentHuggingPriority(.required, for: .horizontal)
        presetButton.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let presetRow = SettingsLayout.stack([SettingsLayout.text("Preset", size: 16, weight: .medium), NSView(), presetButton], horizontal: true)
        let reverseRow = SettingsLayout.stack([SettingsLayout.text("Reverse direction", size: 16, weight: .medium), NSView(), reverse], horizontal: true)
        let controls = SettingsLayout.stack([presetRow, sliderRow("Scroll speed", slider: speed, value: speedValue),
            sliderRow("Smoothing", slider: smooth, value: smoothValue), separator(), reverseRow], spacing: 19)
        for view in controls.arrangedSubviews { SettingsLayout.fullWidth(view, in: controls) }
        let permission = permissionRow(actions: actions)
        let heading = SettingsLayout.text("Find your flow.", size: DesignTokens.Font.title, weight: .bold)
        let hint = SettingsLayout.text("Hold Option to bypass smoothing.", size: 11, secondary: true)
        return page([heading, enableCard, card(controls), permission, hint])
    }
    private func exclusionsPage(target: AnyObject, addExclusion: Selector) -> SettingsSurface {
        addApp.target = target
        addApp.action = addExclusion
        addApp.primary = true
        return page([SettingsLayout.text("Scrolling by app.", size: 32, weight: .bold), appHint,
                     card(exclusions.scrollView), addApp])
    }
    private func playgroundPage() -> SettingsSurface {
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.drawsBackground = false; scroll.heightAnchor.constraint(equalToConstant: 340).isActive = true
        let copy = NSMutableAttributedString()
        let prompts = ["One small turn.", "A little more momentum.", "Change direction.", "Compare the original feel."]
        let descriptions = ["Try one notch. A small movement should stay controlled.", "Turn the wheel several times. Find a steady rhythm.", "Scroll down, then up. The old direction should stop promptly.", "Hold Option while scrolling to bypass SmoothWheel."]
        for index in 0..<18 {
            let title = NSMutableParagraphStyle(); title.paragraphSpacing = 12
            let body = NSMutableParagraphStyle(); body.lineSpacing = 5; body.paragraphSpacing = 36
            copy.append(NSAttributedString(string: String(format: "%02d", index + 1) + "   " + prompts[index % 4] + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 21, weight: .semibold), .foregroundColor: DesignTokens.text, .paragraphStyle: title]))
            copy.append(NSAttributedString(string: descriptions[index % 4] + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 15), .foregroundColor: DesignTokens.textMuted, .paragraphStyle: body]))
        }
        let document = NSTextView(frame: NSRect(x: 0, y: 0, width: 480, height: 3000))
        document.textStorage?.setAttributedString(copy); document.isEditable = false; document.isSelectable = true
        document.drawsBackground = false; document.textContainerInset = NSSize(width: 12, height: 12)
        document.isVerticallyResizable = true; document.isHorizontallyResizable = false
        document.autoresizingMask = [.width]; document.textContainer?.widthTracksTextView = true
        scroll.documentView = document
        return page([SettingsLayout.text("Get into the flow.", size: 32, weight: .bold), SettingsLayout.text("Enable smoothing, then use this space to find your feel.", secondary: true),
            card(scroll), SettingsLayout.text("Option = original scrolling. Reverse direction to cancel the old movement.", size: 12, secondary: true)])
    }
}
