import AppKit
import Testing
@testable import SmoothWheelAppCore

extension SettingsFrameTests {
    @MainActor func verifyScrollCardLayers(in settings: SettingsWindowController) throws {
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
        #expect(cards.count == 2)
        #expect(cards.allSatisfy { $0.isHiddenOrHasHiddenAncestor })
        for index in [1, 2] {
            settings.select(index)
            root.layoutSubtreeIfNeeded()
            let card = try #require(cards.first { !$0.isHiddenOrHasHiddenAncestor })
            let scroll = try #require(card.subviews.first { $0 is NSScrollView })
            // Keep the entire scroller and focus ring inside the rounded border.
            #expect(scroll.frame == card.bounds.insetBy(dx: 18, dy: 18))
            for name in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua] {
                let appearance = try #require(NSAppearance(named: name))
                window.appearance = appearance
                window.displayIfNeeded()
                CATransaction.flush()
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
