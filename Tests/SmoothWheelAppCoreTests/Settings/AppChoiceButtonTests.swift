import AppKit
import Testing
@testable import SmoothWheelAppCore

@Test @MainActor func appChoiceChevronKeepsItsNaturalProportions() throws {
    _ = NSApplication.shared
    let panel = AppChoiceController(id: "test.app", name: "Test", current: nil, presets: [])
    _ = panel.view
    let row = ExclusionRow()
    row.picker.frame = NSRect(x: 0, y: 0, width: 168, height: 38)
    row.picker.configure(.native, presets: [])
    let appearance = try #require(NSAppearance(named: .aqua))
    let reference = PresetFocusButton("")
    reference.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)
    reference.imagePosition = .imageRight
    for button in [row.picker, panel.picker] {
        reference.title = button.title
        #expect(button.frame(forAlignmentRect: button.bounds) == reference.frame(forAlignmentRect: button.bounds))
        let width = Int(button.bounds.width * 2), height = Int(button.bounds.height * 2)
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bitmapFormat: [], bytesPerRow: width * 4, bitsPerPixel: 32))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        context.cgContext.scaleBy(x: 2, y: 2)
        appearance.performAsCurrentDrawingAppearance {
            let previous = NSGraphicsContext.current
            defer { NSGraphicsContext.current = previous }
            NSGraphicsContext.current = context
            button.draw(button.bounds)
        }
        // Inspect ink in the trailing symbol slot, clear of the title and button border.
        let pixels = try #require(bitmap.bitmapData)
        let font = try #require(button.font)
        let textWidth = (button.title as NSString).size(withAttributes: [.font: font]).width
        let centerX = width / 2 + Int(textWidth.rounded()) + 8
        try #require(centerX >= 14 && centerX + 14 <= width && height >= 32)
        var ink = CGRect.null
        for y in (height / 2 - 16)..<(height / 2 + 16) {
            for x in (centerX - 14)..<(centerX + 14) {
                if pixels[y * bitmap.bytesPerRow + x * 4] < 128 {
                    ink = ink.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        try #require(!ink.isNull)
        #expect(ink.width > 1.4 * ink.height)
        #expect(abs(ink.midY - CGFloat(height) / 2) <= 2)
    }
}
