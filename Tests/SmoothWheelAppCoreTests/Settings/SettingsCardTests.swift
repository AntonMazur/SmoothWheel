import AppKit
import Testing
@testable import SmoothWheelAppCore

extension SettingsFrameTests {
    @MainActor func verifySettingsCardLayers(in settings: SettingsWindowController) throws {
        let window = try #require(settings.window)
        let root = try #require(window.contentView)
        let originalAppearance = window.appearance
        defer {
            window.appearance = originalAppearance
            settings.select(0)
            root.layoutSubtreeIfNeeded()
        }

        func surfaces(in view: NSView) -> [DesignSurface] {
            let own = (view as? DesignSurface).map { [$0] } ?? []
            return own + view.subviews.flatMap { surfaces(in: $0) }
        }

        let cards = surfaces(in: root).filter { $0.wantsUpdateLayer }
        try #require(cards.count == 5)
        for index in [0, 1, 0, 2, 0] {
            settings.select(index)
            root.layoutSubtreeIfNeeded()
            let visible = cards.filter { !$0.isHiddenOrHasHiddenAncestor }
            #expect(visible.count == (index == 0 ? 3 : 1))
            var insets: [CGFloat] = []
            for card in visible {
                let body = try #require(card.subviews.first)
                #expect((body is NSScrollView) == (index != 0))
                let inset = body.frame.minX
                #expect(body.frame == card.bounds.insetBy(dx: inset, dy: inset))
                insets.append(inset)
            }
            #expect(insets.sorted() == (index == 0 ? [12, 18, 18] : [18]))
            for name in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua] {
                let appearance = try #require(NSAppearance(named: name))
                window.appearance = appearance
                window.displayIfNeeded()
                CATransaction.flush()
                for card in visible {
                    let layer = try #require(card.layer)
                    #expect(layer.animation(forKey: "backgroundColor") == nil)
                    #expect(layer.animation(forKey: "borderColor") == nil)
                    #expect(layer.cornerRadius == DesignTokens.Radius.panel + 0.5)
                    #expect(layer.borderWidth == 1)
                    appearance.performAsCurrentDrawingAppearance {
                        let border = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? DesignTokens.textMuted : DesignTokens.line
                        #expect(layer.backgroundColor == DesignTokens.surface.cgColor)
                        #expect(layer.borderColor == border.cgColor)
                    }
                }
            }
        }
    }
}
