import Foundation

/// *Hymni antiqui* as printed (2.1, `docs/hymni-antiqui.md` §3): the places where DO's older
/// hymns still have words or doxologies of the 1632 revision, put right from *Hymni Officii
/// Romani ad Laudes et Horas diei secundum antiquum usum*, the appendix of the Vatican
/// *Antiphonale* of 1912. The book has no Matins hymns of its own; Matins has only the
/// doxologies and the hymns it shares with another hour.
///
/// Read by `SectionResolver` in the Roman office alone, and not when the audit asks for DO's
/// own text (`correctsDOErrors`). The Dominican office shares some of these sections of DO's
/// and keeps them as they are.
enum OldHymnBook {
    private struct Correction: @unchecked Sendable {
        var pattern: NSRegularExpression
        var replacement: String

        init(_ pattern: String, _ replacement: String) {
            // Force-try: the patterns are the literals below, all compiled by the tests.
            self.pattern = try! NSRegularExpression(pattern: pattern)
            self.replacement = replacement
        }
    }

    /// In the book's order, with its page.
    private static let corrections = [
        // Lauds and Vespers through the week, pages 2-8.
        Correction("Et vota solvámus tibi", "Et ora solvámus tibi"),
        Correction("Confírmet actus strénuos", "Infórmet actus strénuos"),
        Correction("Pallens facéssat cǽcitas", "Pallens fatíscat cǽcitas"),
        Correction("Qua maior exstat cáritas", "Quo maior exstet cáritas"),
        Correction("Ut vana cuncta próterat", "Ut vana cuncta térreat"),
        Correction("Qui lúcidas centrum poli", "Qui lúcidum centrum poli"),
        Correction("Ut stirpe ab una pródita", "Ut stirpe una pródita"),
        // Lent's Lauds, 16; Pentecost's, 22; St John the Baptist's, 25.
        Correction("Mentis diéscant ténebræ", "Mentis dehíscant ténebræ"),
        Correction("Dimítte nostra crímina,\nEt da quiéta", "Dimítte nunc peccámina,\nEt da quiéta"),
        Correction("Prǽpotens Martyr, nemorúmque cultor", "Prǽpotens Martyr, eremíque cultor"),
        // The Confessors, 39 and 43.
        Correction("Ob sacrum cuius túmulum", "Ad sacrum cuius túmulum"),
        Correction("Et luculénta prǽdia", "Et lutulénta prǽdia"),
        // The doxologies: 4, 28 and 45; 21-22; 24; 15, 23, 30 and 48. Christ the King's (*Qui
        // sceptra mundi témperas*) is later than the book and stays.
        Correction(#"(Deo Patri sit glória,\nEiúsque soli Fílio,\nCum Spíritu Paráclito,\n)Nunc,? et per omne sǽculum"#, "$1Et nunc et in perpétuum"),
        Correction(#"Deo Patri sit glória,\nEt Fílio, qui a mórtuis"#, "Glória Patri Dómino,\nNatóque, qui a mórtuis"),
        Correction(
            #"Sit decus Patri, genitǽque Proli,\nEt tibi, compar utriúsque virtus,?\nSpíritus semper, Deus unus omni\nTémporis ævo"#,
            "Glória Patri, genitǽque Proli,\nEt tibi, compar utriúsque semper,\nSpíritus alme, Deus unus omni\nTémpore sæcli"
        ),
        Correction(
            #"Iesu,? tibi sit glória,?\nQui (natus es de Vírgine|passus es pro sérvulis),\nCum Patre,? et almo Spíritu"#,
            "Glória tibi, Dómine,\nQui $1,\nCum Patre, et Sancto Spíritu"
        ),
        Correction(
            #"Iesu,? tibi sit glória,?\nQui (?:apparuísti [Gg]éntibus|te revélas párvulis),\nCum Patre,? et almo Spíritu"#,
            "Glória tibi, Dómine,\nQui apparuísti hódie,\nCum Patre, et Sancto Spíritu"
        ),
        Correction(#"(Glória tibi,? Dómine,\nQui natus es de Vírgine,\nCum Patre,? et) almo Spíritu"#, "$1 Sancto Spíritu"),
    ]

    static func corrected(_ text: String) -> String {
        corrections.reduce(text) { text, correction in
            correction.pattern.stringByReplacingMatches(
                in: text, range: NSRange(text.startIndex..., in: text), withTemplate: correction.replacement
            )
        }
    }

    /// Whether a section holds a hymn or a hymn's last stanza.
    static func covers(path: String, section: String) -> Bool {
        section.contains("Hymnus") || section.contains("Doxology") || path.hasSuffix("Psalterium/Doxologies") || path.hasSuffix("Commune/C12")
    }

    /// The hymn the book names for a feast where DO's option keeps the revised one: the
    /// section it is read from, and the words that are the feast's own.
    static func hymn(path: String, section: String) -> (path: String, section: String, replacing: [(String, String)])? {
        switch (path, section) {
        case ("Sancti/09-17", "Hymnus Vespera"), ("Sancti/09-17", "Hymnus Matutinum"):
            // The Stigmata of St Francis (1954), page 30.
            ("Commune/C4", "HymnusM Vespera", [("Hódie lætus méruit secréta\nScándere cæli", "Hac die lætus méruit beáta\nVúlnera Christi")])
        case ("Sancti/09-17", "Hymnus Laudes"):
            ("Commune/C5", "HymnusM Laudes", [("Polum migrávit prǽpotens", "Christi recépit stígmata")])
        case ("Sancti/03-24", "Hymnus Vespera"), ("Sancti/03-24", "Hymnus Matutinum"):
            // St Gabriel (1954), page 48: St Michael's older *Christe sanctórum decus*.
            ("Sancti/05-08", "HymnusM Laudes", [])
        case ("Sancti/07-22", "Hymnus Vespera"):
            // St Mary Magdalene, page 28: her hymn with the common doxology.
            (path, section, [(
                "Patri simúlque Fílio,\nTibíque, Sancte Spíritus,\nSicut fuit, sit iúgiter\nSæclum per omne glória",
                "Deo Patri sit glória,\nEiúsque soli Fílio,\nCum Spíritu Paráclito,\nEt nunc et in perpétuum"
            )])
        default: nil
        }
    }

    /// St Mary Magdalene's Vespers keeps *Pater supérni lúminis* (page 28), written before
    /// 1632, where DO's option goes back to *Lauda mater Ecclésia*.
    static func keepsPresentHymn(path: String, section: String) -> Bool {
        path == "Sancti/07-22" && section.hasPrefix("Hymnus Vespera")
    }
}
