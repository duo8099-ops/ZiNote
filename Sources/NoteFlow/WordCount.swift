import Foundation

/// Counts the way a Chinese note is usually measured: one CJK ideograph is one 字,
/// while Latin runs count as words so "AUM" is 1 rather than 3. Spaces and
/// punctuation are ignored.
enum WordCount {
    static func count(_ text: String) -> Int {
        var total = 0
        var insideWord = false
        for scalar in text.unicodeScalars {
            switch kind(of: scalar) {
            case .ideograph:
                total += 1
                insideWord = false
            case .space, .punctuation:
                insideWord = false
            case .word:
                if !insideWord {
                    total += 1
                    insideWord = true
                }
            }
        }
        return total
    }

    private enum Kind { case ideograph, word, space, punctuation }

    private static func kind(of scalar: Unicode.Scalar) -> Kind {
        switch scalar.value {
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F:
            return .ideograph
        case 0x3000, 0x00A0, 0x2000...0x200B, 0x202F, 0x205F:
            return .space
        case 0x3001...0x303F, 0xFF01...0xFF20, 0xFF3B...0xFF40, 0xFF5B...0xFF65,
             0x2010...0x2027, 0x0021...0x002F, 0x003A...0x0040, 0x005B...0x0060, 0x007B...0x007E:
            return .punctuation
        default:
            return scalar.properties.isWhitespace ? .space : .word
        }
    }
}
