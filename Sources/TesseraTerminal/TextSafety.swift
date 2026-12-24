import Foundation

/// Finds the characters a reader cannot see: bidirectional controls, which make a terminal show text in another order than it
/// has (CVE-2021-42574), and zero-width, tag and other characters that draw nothing. Both renderers and the screen kit use
/// these rules, so they agree on what is replaced.
///
/// A character that is part of how its neighbours look is not hidden: a joiner inside an emoji or after a letter of a
/// joining script, one variation selector after its base, the tags of a flag, jamo, and combining marks up to a limit.
package enum TextSafety {
    /// What a hidden or control character is drawn as.
    package static let substitute = "\u{FFFD}"
    /// More marks than any script stacks on one letter. A longer pile is cut, or it could cover the rows around it.
    static let markLimit = 8
    /// The most scalars drawn in one character, which bounds chains of joined emoji or jamo.
    static let scalarLimit = 32

    /// Whether `scalar` draws nothing by itself. `firstStray` decides whether it is legitimate where it stands.
    package static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        if value < 0xAD { return false }
        if value == 0xAD || value == 0x2028 || value == 0x2029 { return true }
        // Common blocks without such characters, decided without a property lookup.
        if (0x2070...0x3163).contains(value) || (0x3165...0xD7FF).contains(value) { return false }
        let properties = scalar.properties
        if properties.isDefaultIgnorableCodePoint { return true }
        return properties.generalCategory == .format && !isVisibleFormat(value)
    }

    /// The signs of Arabic, Syriac and Kaithi numbers and text that Unicode files under format characters but that are drawn.
    private static func isVisibleFormat(_ value: UInt32) -> Bool {
        switch value {
        case 0x600...0x605, 0x6DD, 0x70F, 0x890...0x891, 0x8E2, 0x110BD, 0x110CD: return true
        default: return false
        }
    }

    package static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value < 0x20 || (0x7F...0x9F).contains(scalar.value)
    }

    package static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        let category = scalar.properties.generalCategory
        return category == .nonspacingMark || category == .enclosingMark
    }

    /// A Hangul vowel or final consonant, which has no column of its own: it joins the consonant before it.
    package static func isTrailingJamo(_ scalar: Unicode.Scalar) -> Bool {
        (0x1160...0x11FF).contains(scalar.value) || (0xD7B0...0xD7FB).contains(scalar.value)
    }

    /// The parts of one character: what may be drawn, and the index of its first scalar that may not.
    package struct Parts {
        package var drawn: String
        package var firstStray: Int
    }

    /// The parts of `character`, or `nil` when all of it may be drawn. Control characters are left to the caller.
    package static func parts(of character: String.UnicodeScalarView) -> Parts? {
        var iterator = character.makeIterator()
        guard let first = iterator.next() else { return nil }
        guard iterator.next() != nil else { return isHidden(first) && !isJamoFiller(first) ? Parts(drawn: "", firstStray: 0) : nil }

        let scalars = Array(character)
        let flagTags = isTagFlag(scalars)
        var firstStray: Int?
        var drawn = String.UnicodeScalarView()
        var marks = 0
        for (index, scalar) in scalars.enumerated() {
            let isMark = isMark(scalar)
            marks = isMark ? marks + 1 : 0
            let isStray = index >= scalarLimit || marks > markLimit
                || (!flagTags && isHidden(scalar) && !isPart(scalars, index))
            if isStray {
                firstStray = firstStray ?? index
            } else {
                drawn.append(scalar)
            }
        }
        return firstStray.map { Parts(drawn: String(drawn), firstStray: $0) }
    }

    private static func isJamoFiller(_ scalar: Unicode.Scalar) -> Bool { scalar.value == 0x115F || scalar.value == 0x1160 }

    /// Whether the hidden scalar at `index` changes how the scalars around it look.
    private static func isPart(_ scalars: [Unicode.Scalar], _ index: Int) -> Bool {
        let scalar = scalars[index]
        if isJamoFiller(scalar) { return true }
        guard index > 0 else { return false }
        // A mark with no letter is drawn on a dotted circle. It is still the mark's script that decides.
        let base = scalars[0].value == 0x25CC ? scalars[1] : scalars[0]
        let previous = scalars[index - 1]
        switch scalar.value {
        case 0x200D where index + 1 < scalars.count && isEmoji(scalars[index + 1]):
            return isEmoji(previous) || previous.value == 0xFE0F || previous.properties.isEmojiModifier
        case 0x200C, 0x200D:
            return isJoiningScript(base.value) && !isHidden(previous)
        case 0xFE00...0xFE0F, 0xE0100...0xE01EF:
            // One selector for each base. More of them can spell out a hidden message.
            if previous.isASCII { return previous.properties.isEmoji }
            return !isHidden(previous) || (previous.value == 0x200D && isJoiningScript(base.value))
        case 0x180B...0x180D, 0x180F:
            return (0x1820...0x18AA).contains(previous.value)
        case 0x034F, 0x17B4, 0x17B5:
            return !base.isASCII && !isHidden(previous)
        default:
            return false
        }
    }

    private static func isEmoji(_ scalar: Unicode.Scalar) -> Bool { !scalar.isASCII && scalar.properties.isEmoji }

    /// Arabic, Syriac, N'Ko, the Indic scripts and their neighbours, Mongolian, and the later blocks of the same kinds.
    private static func isJoiningScript(_ value: UInt32) -> Bool {
        switch value {
        case 0x0600...0x109F, 0x1700...0x18AF, 0x1900...0x1CFF, 0xA800...0xABFF, 0xFB50...0xFDFF, 0xFE70...0xFEFC,
             0x10A00...0x11FFF, 0x1E900...0x1E95F:
            return true
        default:
            return false
        }
    }

    /// The flags of England, Scotland and Wales, the only ones Unicode recommends that are spelled with tags. Other tags
    /// after a flag show nothing, so they count as hidden.
    private static func isTagFlag(_ scalars: [Unicode.Scalar]) -> Bool {
        guard scalars.count == 7, scalars[0].value == 0x1F3F4, scalars[6].value == 0xE007F else { return false }
        let tags = scalars[1...5].map { $0.value &- 0xE0000 }
        return ["gbeng", "gbsct", "gbwls"].contains { $0.unicodeScalars.map(\.value) == tags }
    }

    // MARK: Text for the renderers

    /// The text of one cell. A canvas has already given hidden characters a cell of their own; in a frame made otherwise, a
    /// cell with one shows only the substitute, which keeps the cell's width.
    static func cell(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 0x80 }) || parts(of: text.unicodeScalars) == nil { return text }
        return substitute
    }

    /// A line of text outside the grid, such as a title, with a substitute for each hidden character.
    static func line(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 0x80 }) { return text }
        var out = ""
        for character in text {
            if let parts = parts(of: character.unicodeScalars) {
                out += parts.drawn + substitute
            } else {
                out.append(character)
            }
        }
        return out
    }

    /// A link target with its hidden characters percent-encoded, which names the same target visibly.
    static func link(_ target: String) -> String {
        guard target.unicodeScalars.contains(where: isHidden) else { return target }
        var out = ""
        for scalar in target.unicodeScalars {
            if isHidden(scalar) {
                for byte in String(scalar).utf8 { out += "%" + String(byte, radix: 16, uppercase: true) }
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}
