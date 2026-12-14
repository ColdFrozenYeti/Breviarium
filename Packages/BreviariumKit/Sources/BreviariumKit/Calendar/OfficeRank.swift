import Foundation

/// A parsed `[Rank]` field: `Title;;DegreeLabel;;NumericPrecedence;;CommuneReference`
/// (`do-format.md`). `numericPrecedence` is DO's old (pre-1960) nine-or-so-grade scale,
/// used for every version's precedence comparisons regardless of which rubrics are being
/// rendered; `docs/rubrics-1960-vespers.md` §1 has the full table and how 1960 collapses
/// it into just four display tiers.
public struct OfficeRank: Equatable, Sendable {
    public var title: String
    public var degreeLabel: String
    public var numericPrecedence: Double
    public var communeReference: String

    public init(title: String, degreeLabel: String, numericPrecedence: Double, communeReference: String) {
        self.title = title
        self.degreeLabel = degreeLabel
        self.numericPrecedence = numericPrecedence
        self.communeReference = communeReference
    }

    /// Parses a raw `[Rank]` field value. Returns `nil` if it doesn't look like a rank
    /// field at all (fewer than 3 `;;`-separated parts, or a non-numeric precedence) --
    /// callers should treat that the same way DO treats a missing/empty `%saint`/
    /// `%tempora` hash: there's no real office here.
    public init?(rankFieldValue: String) {
        let parts = rankFieldValue.components(separatedBy: ";;")
        // A resolved [Rank] field's numeric part can carry a trailing newline (the real
        // file's own trailing blank line surviving through ConditionalLineProcessor's
        // join) -- Double(_:) rejects that outright, so this only ever surfaced once
        // Occurrence was actually run against real bundled data end to end, not the
        // synthetic (already-trimmed) fixtures every unit test had used until then.
        guard parts.count >= 3, let precedence = Double(parts[2].trimmingCharacters(in: .whitespacesAndNewlines))
        else { return nil }
        title = parts[0]
        degreeLabel = parts[1]
        numericPrecedence = precedence
        communeReference = parts.count > 3 ? parts[3].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }
}

/// Maps `OfficeRank.numericPrecedence` to the 1960-rubrics display name, per
/// `web/www/horas/Latin/Psalterium/Comment.txt`'s `[Festa] (rubrica 196)` block
/// (`docs/rubrics-1960-vespers.md` §1): five of the eight old grades collapse into just
/// two display tiers (IV./III. classis), which is a real, citable simplification the
/// 1960 rubrics made -- not an approximation this project is introducing.
public enum RankDisplayName1960 {
    private static let table = [
        "Feria",         // 0
        "IV. classis",   // 1 - Simplex
        "III. classis",  // 2 - Semiduplex
        "III. classis",  // 3 - Duplex
        "III. classis",  // 4 - Duplex majus
        "II. classis",   // 5 - Duplex II classis
        "I. classis",    // 6 - Duplex I classis
        "I. classis",    // 7 - above
    ]

    /// Fractional precedence values are fine-grained tie-breaking nudges within the same
    /// conceptual tier (e.g. `4.9`, `6.01`) -- they round down to their integer floor's
    /// display name, never crossing into the next tier.
    public static func name(for numericPrecedence: Double) -> String {
        let index = min(table.count - 1, max(0, Int(numericPrecedence.rounded(.down))))
        return table[index]
    }
}

/// The rank line DO prints under *Divino Afflatu - 1954* (2.0 Beta 1): a port of
/// `rankname` (`horascommon.pl:1928-2031`) for the Roman 1954 version, reading the lists of
/// `Psalterium/Comment.txt` (`[Festa]`, `[Dominicae]`, `[Feriae]`) as they resolve under it
/// (`docs/rubrics-da1954.md` §5.3). Checked on every date by `edition1954TitleAudit`.
public enum RankDisplayName1954 {
    static let festa = [
        "none", "Simplex", "Semiduplex", "Duplex", "Duplex majus", "Duplex II. classis", "Duplex I. classis", "Duplex I. classis",
    ]
    static let dominicae = [
        "Duplex I. classis", "Semiduplex Dominica I. classis", "Semiduplex Dominica II. classis",
        "Semiduplex Dominica anticipata", "Semiduplex Dominica minor",
    ]
    static let feriae = [
        "Feria", "Feria", "Feria major", "Feria major", "Feria major", "Feria privilegiata", "Feria privilegiata", "Feria privilegiata",
    ]

    /// - Parameters:
    ///   - title: the winner's Latin name (`$latname`, its `[Rank]` title).
    ///   - rank: DO's `$rank`, the winner's precedence after occurrence or concurrence.
    ///   - winner: the winner's path (`Tempora/Pasc0-1`, `Sancti/09-16`).
    ///   - hour: `$hora`; Vespers and Compline on a Saturday take the next week's Sunday.
    public static func name(title: String, rank: Double, winner: String, communeIsC10: Bool, hour: CanonicalHour, day: Int, month: Int, year: Int) -> String {
        func has(_ text: String, _ pattern: String) -> Bool {
            text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        func at(_ table: [String], _ value: Double) -> String { table[min(table.count - 1, max(0, Int(value)))] }
        let dayOfWeek = Computus.dayOfWeek(day: day, month: month, year: year)
        let evening = dayOfWeek == 6 && (hour == .vesperae || hour == .completorium)
        let paschalOctave = has(winner, #"Pasc[07]-[1-6]"#)

        if !has(title, "(?:Die|Feria|Sabbato|^In Octava)"), !paschalOctave || dayOfWeek == 0 {
            var i = rank
            if has(title, "Sanctæ Fami") { i = 4 }    // Duplex majus
            if has(title, "Defunctorum") { i = 3 }    // Duplex
            var name = at(festa, i)
            if has(title, "Vigilia Epi") {
                name = festa[2] + " Vigilia II. classis"
            } else if has(title, "^In Vigilia"), rank <= 2.5 {
                name = festa[1]
            }
            if has(title, "Dominica") {
                let week = TemporalCycle.weekName(day: day, month: month, year: year, tomorrow: evening)
                let index = (has(week, "Pasc[017]") || has(week, "Pent01")) ? 0
                    : has(week, "Adv1|Quad[1-6]") ? 1
                    : has(week, "Adv[2-4]|Quadp") ? 2
                    : (has(week, "Epi[1-6]|Pent[23]") && dayOfWeek != 0 && !evening) ? 3
                    : 4
                name = dominicae[index]
            }
            return name
        }
        if communeIsC10 { return festa[1] }    // Simplex: Our Lady on Saturday
        if paschalOctave { return "\(rank)".contains("7") ? festa[7] : festa[2] }    // Perl's `$rank =~ 7`
        if has(title, "^In Octava|infra Octavam|post Octavam Asc|Vigilia Pent") {
            let lesser = !has(title, "Asc|Nat|Cord") || has(title, "post|[JI]oan")
            if rank < 2 { return festa[1] }
            if rank < 3 { return lesser ? festa[2] : "\(festa[2]) III. ordinis" }
            if rank < 5 { return !has(title, "Asc|Nat|Cord") ? festa[4] : "\(festa[4]) III. ordinis" }
            if rank < 5.61 { return "\(festa[2]) II. ordinis" }
            if rank < 6.5 { return "\(festa[4]) II. ordinis" }
            return "\(festa[2]) Vigilia I. classis"
        }
        if has(winner, "07-04"), dayOfWeek > 0 { return "\(rank)".contains("7") ? "Duplex I. classis" : "Semiduplex" }
        return rank == 1.15 ? feriae[2] : at(feriae, rank)
    }
}
