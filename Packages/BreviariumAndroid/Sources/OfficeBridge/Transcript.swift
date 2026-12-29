import BreviariumKit

/// An office as plain lines holding every word of it, Latin and English, so that two
/// builds of the engine can be compared.
public enum Transcript {
    public static func text(_ office: (title: TitleBlock, hour: Hour)) -> String {
        var lines = ["title|\(office.title.classisLine ?? "")|\(office.title.nameLine)|\(office.title.commemorationLine ?? "")"]
        lines += office.hour.prelude.map(line)
        for section in office.hour.sections {
            lines.append("# \(section.kind.rawValue)")
            lines += section.units.map(line)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func line(_ unit: Unit) -> String {
        // `Unit.description` gives an English psalm as a count only; every other case whole.
        if case .englishPsalm(let verses) = unit {
            return "englishPsalm|" + verses.map { "\($0.reference)|\($0.firstHalf)|\($0.secondHalf)" }.joined(separator: "|")
        }
        return unit.description
    }

    /// FNV-1a, 64 bits, over the UTF-8 bytes: a fingerprint short enough to ship one per
    /// hour. It guards against accidents, not against forgery.
    public static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        let digits = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - digits.count) + digits
    }
}
