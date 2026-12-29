import Foundation

/// The hymns read while an hour is assembled with *Hymni antiqui* on, each older text with
/// the revised one it stands for (`SectionResolver.oldHymns`).
public final class OldHymnTexts: @unchecked Sendable {
    struct Pair {
        var old: [String]
        var revised: [String]
    }

    private var latinPairs: [Pair] = []
    private var englishPairs: [Pair] = []
    private let lock = NSLock()

    public init() {}

    func record(old: String, revised: String, isEnglish: Bool) {
        let pair = Pair(old: Self.stanzas(old), revised: Self.stanzas(revised))
        lock.lock()
        defer { lock.unlock() }
        if isEnglish { englishPairs.append(pair) } else { latinPairs.append(pair) }
    }

    var latin: [Pair] { lock.withLock { latinPairs } }
    var english: [Pair] { lock.withLock { englishPairs } }

    private static func stanzas(_ text: String) -> [String] {
        HourAssembler.hymnStanzas(text.replacingOccurrences(of: #"\*\s*"#, with: "", options: .regularExpression))
    }
}

/// The English beside the older hymns (2.1, decided by the user on 26 December 2026,
/// `docs/hymni-antiqui.md` §4). DO has English of its own for nine of them; the others keep
/// the revised hymn's, followed by a grey note where the Latin's wording differs.
public enum OldHymnEnglish {
    public static let note = "Translation of the revised hymn; the older Latin differs."

    /// A stanza's words, without spelling, punctuation or accents.
    static func key(_ stanza: String) -> String { words(stanza).joined(separator: " ") }

    private static func words(_ stanza: String) -> [String] {
        stanza.replacingOccurrences(of: #"^[vr]\. "#, with: "", options: .regularExpression)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "j", with: "i")
            .replacingOccurrences(of: #"['’`]"#, with: "", options: .regularExpression)
            .split { !$0.isLetter }.map(String.init)
    }

    public static func apply(to hour: Hour, hymns: OldHymnTexts) -> Hour {
        var hour = hour
        let latin = hymns.latin, english = hymns.english
        for index in hour.sections.indices where hour.sections[index].kind == .hymnus {
            hour.sections[index].units = applied(to: hour.sections[index].units, latin: latin, english: english)
        }
        return hour
    }

    private static func applied(to units: [Unit], latin: [OldHymnTexts.Pair], english: [OldHymnTexts.Pair]) -> [Unit] {
        func keys(_ stanzas: [String]) -> Set<String> { Set(stanzas.map(key)) }
        let stanzas = units.compactMap { unit -> String? in
            if case .prose(let text, _) = unit { return key(text) }
            return nil
        }
        // The hymn's stanzas whose wording the revision changed.
        let old = latin.reduce(into: Set<String>()) { $0.formUnion(keys($1.old)) }
        let revised = latin.reduce(into: Set<String>()) { $0.formUnion(keys($1.revised)) }
        guard stanzas.contains(where: { old.contains($0) && !revised.contains($0) }) else { return units }

        var units = units
        if !units.contains(where: hasEnglish) {
            // Another number of stanzas, so no English was paired: *Primo diérum ómnium* has one
            // more than *Primo die*. Each stanza takes the English of the revised stanza it
            // corresponds to; a different hymn (*Lauda mater Ecclésia*) finds none.
            guard let pair = latin.first(where: { !keys($0.old).isDisjoint(with: stanzas) && $0.old.count != $0.revised.count }),
                let translation = english.first(where: { $0.revised.count == pair.revised.count })?.revised
            else { return units }
            let matches = correspondence(of: pair.old, to: pair.revised)
            let byKey = Dictionary(zip(pair.old.map(key), matches), uniquingKeysWith: { first, _ in first })
            units = units.map { unit in
                guard case .prose(let text, _) = unit, let match = byKey[key(text)] ?? nil else { return unit }
                return .prose(text, english: translation[match])
            }
            // A last stanza the day changed (the Nativity's doxology on 21 November 2027, 1954)
            // keeps the English it has with the revised hymn; under another hymn's stanzas it has none.
            if units.contains(where: hasEnglish), let last = units.lastIndex(where: { if case .prose = $0 { true } else { false } }), case .prose(let text, nil) = units[last],
                byKey[key(text)] == nil, let doxology = translation.last
            {
                units[last] = .prose(text, english: doxology)
            }
            guard units.contains(where: hasEnglish) else { return units }
        }

        // English made for the older hymn needs no note.
        let own = english.reduce(into: Set<String>()) { $0.formUnion(keys($1.old).subtracting(keys($1.revised))) }
        let shown = units.compactMap { unit -> String? in
            if case .prose(_, let text?) = unit { return key(text) }
            return nil
        }
        guard !shown.contains(where: own.contains) else { return units }
        let last = units.lastIndex { if case .prose = $0 { true } else { false } } ?? units.count - 1
        units.insert(.englishNote(note), at: last + 1)
        return units
    }

    private static func hasEnglish(_ unit: Unit) -> Bool {
        if case .prose(_, let english?) = unit { return !english.isEmpty }
        return false
    }

    /// For each older stanza the revised one it became, in order: the next one sharing at
    /// least a quarter of its longer words. All or nothing: fewer than half matched is
    /// another hymn.
    static func correspondence(of old: [String], to revised: [String]) -> [Int?] {
        func long(_ stanza: String) -> Set<String> { Set(words(stanza).filter { $0.count > 3 }) }
        var next = 0
        let matches = old.map { stanza -> Int? in
            let own = long(stanza)
            guard let match = (next..<revised.count).first(where: { own.intersection(long(revised[$0])).count * 4 >= max(own.count, 1) }) else { return nil }
            next = match + 1
            return match
        }
        return matches.compactMap { $0 }.count * 2 >= old.count ? matches : old.map { _ in nil }
    }
}
