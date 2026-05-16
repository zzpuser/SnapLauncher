import XCTest
import AppKit

final class ANSIRendererTests: XCTestCase {
    private let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    func testPlainTextHasNoColorChange() {
        let s = ANSIRenderer.render("hello", font: font, baseColor: .labelColor)
        XCTAssertEqual(s.string, "hello")
        let color = s.attributes(at: 0, effectiveRange: nil)[.foregroundColor] as? NSColor
        XCTAssertEqual(color, NSColor.labelColor)
    }

    func testRedThenReset() {
        let raw = "\u{1B}[31merror\u{1B}[0m ok"
        let s = ANSIRenderer.render(raw, font: font, baseColor: .labelColor)
        XCTAssertEqual(s.string, "error ok")
        let redAttrs = s.attributes(at: 0, effectiveRange: nil)
        XCTAssertEqual(redAttrs[.foregroundColor] as? NSColor, NSColor.systemRed)
        let baseAttrs = s.attributes(at: 6, effectiveRange: nil)
        XCTAssertEqual(baseAttrs[.foregroundColor] as? NSColor, NSColor.labelColor)
    }

    func testBrightYellow() {
        let raw = "\u{1B}[93mwarn"
        let s = ANSIRenderer.render(raw, font: font, baseColor: .labelColor)
        XCTAssertEqual(s.string, "warn")
        let color = s.attributes(at: 0, effectiveRange: nil)[.foregroundColor] as? NSColor
        XCTAssertEqual(color, NSColor.systemOrange)
    }

    func testTruecolor() {
        let raw = "\u{1B}[38;2;100;200;50mgrass"
        let s = ANSIRenderer.render(raw, font: font, baseColor: .labelColor)
        XCTAssertEqual(s.string, "grass")
        let color = (s.attributes(at: 0, effectiveRange: nil)[.foregroundColor] as? NSColor)?
            .usingColorSpace(.sRGB)
        XCTAssertNotNil(color)
        XCTAssertEqual(color?.redComponent ?? 0, 100.0 / 255, accuracy: 0.02)
        XCTAssertEqual(color?.greenComponent ?? 0, 200.0 / 255, accuracy: 0.02)
        XCTAssertEqual(color?.blueComponent ?? 0, 50.0 / 255, accuracy: 0.02)
    }

    func test256Color() {
        let raw = "\u{1B}[38;5;82mlime"
        let s = ANSIRenderer.render(raw, font: font, baseColor: .labelColor)
        XCTAssertEqual(s.string, "lime")
        XCTAssertNotNil(s.attributes(at: 0, effectiveRange: nil)[.foregroundColor])
    }

    func testMalformedTrailingEscape() {
        let raw = "good\u{1B}[31"
        let s = ANSIRenderer.render(raw, font: font, baseColor: .labelColor)
        XCTAssertTrue(s.string.hasPrefix("good"))
    }
}
