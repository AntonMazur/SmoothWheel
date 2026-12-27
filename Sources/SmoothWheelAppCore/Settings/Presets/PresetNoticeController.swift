import AppKit

final class PresetNoticeController: NSViewController {
    let notice: PreviousPresetNotice
    let confirm = PresetFocusButton("Got it")
    var onClose: (() -> Void)?

    init(notice: PreviousPresetNotice) {
        self.notice = notice
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Use init(notice:)") }

    override func loadView() {
        let panel = DesignAlertPanel(title: "Your speed is unchanged", symbol: "computermouse", style: .informational)
        let message: String
        switch notice {
        case .saved(let record, let reused):
            let introduction = reused ? "Your settings are already saved as" : "We saved your settings as"
            message = "\(introduction)\n“\(record.name)”."
        case .full:
            message = "Your preset library is full.\nYour settings appear as Custom."
        }
        confirm.target = self
        confirm.action = #selector(dismissNotice)
        confirm.keyEquivalent = "\r"
        PresetFocusButton.setKeyLoop([confirm])
        panel.addMessage(SettingsLayout.text(message, secondary: true), action: confirm)
        view = panel
    }

    @objc private func dismissNotice() { onClose?() }
    override func cancelOperation(_ sender: Any?) { onClose?() }
}
