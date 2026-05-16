import Foundation
import AppKit

enum ANSIRenderer {
    static let escape: Character = "\u{001B}"

    static func render(_ raw: String, font: NSFont, baseColor: NSColor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: baseColor]

        var index = raw.startIndex
        var segmentStart = raw.startIndex

        while index < raw.endIndex {
            if raw[index] == escape,
               raw.index(after: index) < raw.endIndex,
               raw[raw.index(after: index)] == "[" {
                if segmentStart < index {
                    result.append(NSAttributedString(string: String(raw[segmentStart..<index]), attributes: attrs))
                }
                var cursor = raw.index(index, offsetBy: 2)
                while cursor < raw.endIndex, raw[cursor] != "m" {
                    cursor = raw.index(after: cursor)
                }
                if cursor < raw.endIndex {
                    let paramsString = String(raw[raw.index(index, offsetBy: 2)..<cursor])
                    let params: [Int] = paramsString
                        .split(separator: ";", omittingEmptySubsequences: false)
                        .map { Int($0) ?? 0 }
                    applyParams(params, to: &attrs, font: font, baseColor: baseColor)
                    index = raw.index(after: cursor)
                } else {
                    index = raw.endIndex
                }
                segmentStart = index
            } else {
                index = raw.index(after: index)
            }
        }

        if segmentStart < raw.endIndex {
            result.append(NSAttributedString(string: String(raw[segmentStart..<raw.endIndex]), attributes: attrs))
        }
        return result
    }

    private static func applyParams(
        _ params: [Int],
        to attrs: inout [NSAttributedString.Key: Any],
        font: NSFont,
        baseColor: NSColor
    ) {
        if params.isEmpty || params == [0] {
            attrs[.foregroundColor] = baseColor
            attrs[.font] = font
            return
        }
        var i = 0
        while i < params.count {
            let p = params[i]
            switch p {
            case 0:
                attrs[.foregroundColor] = baseColor
                attrs[.font] = font
            case 1:
                if let current = attrs[.font] as? NSFont {
                    attrs[.font] = NSFontManager.shared.convert(current, toHaveTrait: .boldFontMask)
                }
            case 2:
                if let color = attrs[.foregroundColor] as? NSColor {
                    attrs[.foregroundColor] = color.withAlphaComponent(0.6)
                }
            case 22:
                attrs[.font] = font
            case 30...37:
                attrs[.foregroundColor] = standardColor(p - 30, bright: false)
            case 90...97:
                attrs[.foregroundColor] = standardColor(p - 90, bright: true)
            case 38:
                if i + 1 < params.count {
                    let mode = params[i + 1]
                    if mode == 5, i + 2 < params.count {
                        attrs[.foregroundColor] = ansi256Color(params[i + 2])
                        i += 2
                    } else if mode == 2, i + 4 < params.count {
                        let r = CGFloat(max(0, min(255, params[i + 2]))) / 255
                        let g = CGFloat(max(0, min(255, params[i + 3]))) / 255
                        let b = CGFloat(max(0, min(255, params[i + 4]))) / 255
                        attrs[.foregroundColor] = NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
                        i += 4
                    }
                }
            case 39:
                attrs[.foregroundColor] = baseColor
            default:
                break
            }
            i += 1
        }
    }

    private static func standardColor(_ i: Int, bright: Bool) -> NSColor {
        let normal: [NSColor] = [
            .labelColor,
            .systemRed,
            .systemGreen,
            .systemYellow,
            .systemBlue,
            .systemPurple,
            .systemTeal,
            .secondaryLabelColor
        ]
        let brightPalette: [NSColor] = [
            .secondaryLabelColor,
            .systemPink,
            .systemMint,
            .systemOrange,
            .systemIndigo,
            .systemPurple,
            .systemCyan,
            .labelColor
        ]
        let palette = bright ? brightPalette : normal
        return palette[i % 8]
    }

    private static func ansi256Color(_ n: Int) -> NSColor {
        if n < 16 {
            return standardColor(n % 8, bright: n >= 8)
        }
        if n < 232 {
            let i = n - 16
            let r = i / 36
            let g = (i / 6) % 6
            let b = i % 6
            let scale: (Int) -> CGFloat = { v in v == 0 ? 0 : CGFloat(55 + 40 * v) / 255 }
            return NSColor(srgbRed: scale(r), green: scale(g), blue: scale(b), alpha: 1)
        }
        let v = 8 + (n - 232) * 10
        let gray = CGFloat(min(v, 255)) / 255
        return NSColor(srgbRed: gray, green: gray, blue: gray, alpha: 1)
    }
}
