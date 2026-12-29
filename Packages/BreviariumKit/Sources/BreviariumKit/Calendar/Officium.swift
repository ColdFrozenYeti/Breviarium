/// Which office of the Roman rite is said (Beta 4, a setting under *Ritus Romanus*): the
/// day's own, or one of DO's votive offices, which take the day's place (`officium.pl`'s
/// `votive`, `horascommon.pl:1770-1830`).
public enum Officium: String, Sendable, Codable {
    /// The day's office, as since the alpha.
    case diei
    /// *Officium parvum Beatæ Mariæ Virginis*, DO's `C12`.
    case parvumBMV
    /// *Officium defunctorum*, DO's `C9`.
    case defunctorum

    // The votive offices of 2.1 (`docs/2.1_votives_plan.md`), each a Commune said as the
    // feast of a church's own dedication, titular or patron
    // (`docs/rubrics-votive-commons.md`).
    case dedicatio, beataMaria
    case martyrPontifex, martyr, martyresPontifices, martyres
    case confessorPontifex, doctorPontifex, confessoresPontifices, confessor, doctor, abbas, confessores
    case virgoMartyr, virgo, virginesMartyres, martyrNonVirgo, nonVirgo, martyresNonVirgines

    /// The offices that stay on until they are changed.
    public static let ordinary: [Officium] = [.diei, .parvumBMV, .defunctorum]

    /// The offices listed under *Officium votivum*, in the breviary's order after the
    /// Dedication and Our Lady. Not the Commons of the Apostles and the Evangelists (`C1`,
    /// `C1a`), which have no collect (decided 26 December 2026).
    public static let votives: [Officium] = [
        .dedicatio, .beataMaria,
        .martyrPontifex, .martyr, .martyresPontifices, .martyres,
        .confessorPontifex, .doctorPontifex, .confessoresPontifices, .confessor, .doctor, .abbas, .confessores,
        .virgoMartyr, .virgo, .virginesMartyres, .martyrNonVirgo, .nonVirgo, .martyresNonVirgines,
    ]

    /// The Commune a votive office is said from, as DO names it (`votive=C2`); `nil` for the
    /// day's office, the Little Office and the Office of the Dead.
    public var communeCode: String? {
        switch self {
        case .diei, .parvumBMV, .defunctorum: nil
        case .dedicatio: "C8"
        case .beataMaria: "C11"
        case .martyrPontifex: "C2"
        case .martyr: "C2a"
        case .martyresPontifices: "C3"
        case .martyres: "C3a"
        case .confessorPontifex: "C4"
        case .doctorPontifex: "C4a"
        case .confessoresPontifices: "C4c"
        case .confessor: "C5"
        case .doctor: "C5a"
        case .abbas: "C5b"
        case .confessores: "C5c"
        case .virgoMartyr: "C6"
        case .virgo: "C6a"
        case .virginesMartyres: "C6b"
        case .martyrNonVirgo: "C7"
        case .nonVirgo: "C7a"
        case .martyresNonVirgines: "C7b"
        }
    }

    /// One of 2.1's votive offices, which last a day.
    public var isVotive: Bool { communeCode != nil }

    /// A votive office's title, as the breviary heads its Commune (DO's own titles mix
    /// capitals and leave out ligatures: "Commune Dedicationis Ecclesiae").
    public var votiveTitle: String? { communeHeading.map { "Commune " + $0 } }

    /// The title without *Commune*, for the list, which has it as its heading.
    public var communeHeading: String? {
        switch self {
        case .diei, .parvumBMV, .defunctorum: nil
        case .dedicatio: "Dedicationis ecclesiæ"
        case .beataMaria: "festorum beatæ Mariæ Virginis"
        case .martyrPontifex: "unius Martyris Pontificis"
        case .martyr: "unius Martyris"
        case .martyresPontifices: "plurimorum Martyrum Pontificum"
        case .martyres: "plurimorum Martyrum"
        case .confessorPontifex: "Confessoris Pontificis"
        case .doctorPontifex: "Doctoris Pontificis"
        case .confessoresPontifices: "plurium Confessorum Pontificum"
        case .confessor: "Confessoris non Pontificis"
        case .doctor: "Doctoris non Pontificis"
        case .abbas: "Abbatis"
        case .confessores: "plurium Confessorum non Pontificum"
        case .virgoMartyr: "Virginis et Martyris"
        case .virgo: "Virginis"
        case .virginesMartyres: "plurium Virginum et Martyrum"
        case .martyrNonVirgo: "Martyris non Virginis"
        case .nonVirgo: "nec Virginis nec Martyris"
        case .martyresNonVirgines: "plurium Martyrum non Virginum"
        }
    }

    /// The hours the office has, in order (`dialogcommon.pl:54-60`: the Dead has only
    /// Matins, Lauds and Vespers).
    public var hours: [CanonicalHour] {
        switch self {
        case .defunctorum: [.matutinum, .laudes, .vesperae]
        default: CanonicalHour.allCases
        }
    }

    /// `hour`, or the nearest earlier hour the office has (decided 2026-09-26): the Dead's
    /// Terce, Sext and None open Lauds, its Compline Vespers.
    public func availableHour(for hour: CanonicalHour) -> CanonicalHour {
        let order = CanonicalHour.allCases
        guard let index = order.firstIndex(of: hour) else { return hours[0] }
        for candidate in order[...index].reversed() where hours.contains(candidate) { return candidate }
        return hours[0]
    }

    /// The votive's Commune file for a date and hour (`horascommon.pl:1774-1785`); `nil`
    /// for the day's office. The Little Office has four seasonal forms: `C12N` from Christmas
    /// Eve's Vespers to 2 February, `C12A` in Advent and on the Annunciation, `C12Q` from
    /// Septuagesima to Easter, `C12` otherwise.
    /// In the Dominican rite (`:1781-1783`) the Annunciation doesn't take the Advent form
    /// and there is no Lenten form (`C12Q`); the path is the rite's own Commune where it
    /// has one (`:1810`, `subdirname`).
    func votivePath(
        hour: CanonicalHour, day: Int, month: Int, year: Int, weekName: String, dayWinnerPath: String,
        rite: Rite = .romanus, latin: OfficeCorpus? = nil
    ) -> String? {
        let roman = romanVotivePath(hour: hour, day: day, month: month, year: year, weekName: weekName, dayWinnerPath: dayWinnerPath, rite: rite)
        guard let roman, let latin else { return roman }
        return rite.adjusted(roman, latin: latin)
    }

    private func romanVotivePath(hour: CanonicalHour, day: Int, month: Int, year: Int, weekName: String, dayWinnerPath: String, rite: Rite) -> String? {
        let dominican = rite == .dominicanus
        switch self {
        case .diei:
            return nil
        case .defunctorum:
            return "Commune/C9"
        case .parvumBMV:
            if (month == 12 && ((day == 24 && (hour == .vesperae || hour == .completorium)) || day > 24)) || month == 1 || (month == 2 && day < 3) {
                return "Commune/C12N"
            }
            if weekName.range(of: "adv", options: .caseInsensitive) != nil || (dayWinnerPath.contains("03-25") && !dominican) {
                return "Commune/C12A"
            }
            if weekName.range(of: "(Quadp|Quad)", options: .regularExpression) != nil, !dominican {
                return "Commune/C12Q"
            }
            return "Commune/C12"
        default:
            // The Martyrs' Commons have a Paschal form (`horascommon.pl:1793`).
            guard let code = communeCode else { return nil }
            let paschal = weekName.contains("Pasc") && code.range(of: #"^C[1-3](?!\d)"#, options: .regularExpression) != nil
            return "Commune/\(code)\(paschal ? "p" : "")"
        }
    }

    /// The votive's rank as DO sets it (`horascommon.pl:1812-1847`). The Little Office has
    /// its own `[Rank]`, and takes Our Lady's Commune, `C11`, as `ex` in every form (even
    /// `C12N`, whose `[Rank]` names none). The Office of the Dead has no `[Rank]`: it keeps
    /// the day's rank, raised to 6 below 3 (I. classis, so that the whole Commune is read),
    /// and is its own Commune. `dayRank` `nil` gives the title's rank, which DO always shows
    /// as I. classis.
    ///
    /// A Commune is said as a feast of the I class. The Dedication has that rank of its own; to
    /// the others DO gives it under 1960 and the Order's rite (`:1834-1841`), but makes them a
    /// greater double under *Divino Afflatu*, where the app has a double of the I class
    /// (`docs/rubrics-votive-commons.md` §4).
    static func votiveRank(path: String, resolver: SectionResolver, dayRank: Double?) -> OfficeRank? {
        if isVotiveCommune(path) {
            let title = resolver.resolve(path: path, section: "Officium").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            return OfficeRank(title: title, degreeLabel: "Duplex I classis", numericPrecedence: 6, communeReference: "ex " + communeName(path))
        }
        if var rank = OfficeRank(rankFieldValue: resolver.resolveRank(path: path)) {
            if path.contains("C12") { rank.communeReference = "ex C11" }
            return rank
        }
        let title = resolver.resolve(path: path, section: "Officium").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let rank = dayRank.map { $0 >= 3 ? $0 : 6 } ?? 6
        return OfficeRank(title: title, degreeLabel: "", numericPrecedence: rank, communeReference: "ex " + communeName(path))
    }

    private static func communeName(_ path: String) -> String {
        path.replacingOccurrences(of: #"^Commune(OP)?/"#, with: "", options: .regularExpression)
    }

    /// Whether an office is a Commune said as a votive: not Our Lady on Saturday (`C10`), the
    /// Little Office (`C12`) or the Office of the Dead (`C9`).
    static func isVotiveCommune(_ path: String) -> Bool {
        path.range(of: #"^Commune(OP)?/C([1-8](?!\d)|11)"#, options: .regularExpression) != nil
    }
}
