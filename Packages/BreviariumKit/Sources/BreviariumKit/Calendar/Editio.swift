/// Which edition of the Roman office is said (2.0 Beta 1, the *Editio* setting under
/// *Ritus Romanus*, `docs/2.0_Beta_1_plan.md`): the 1960 rubrics of the 1962 typical
/// edition, as since the alpha, or the office of *Divino Afflatu* as it stood in 1954,
/// before the 1955 simplification. Only the Roman rite has a choice: DO has no pre-1955
/// Dominican office, and the Ambrosian office is its own.
///
/// The edition reaches the engine as the context's DO version string
/// (`ConditionalContext.rubrica`), which every `$version` test and every data-file
/// conditional reads (`docs/rubrics-da1954.md` §§4-5), and as the calendar and transfer
/// tables (`DataBundle.makeSanctoralCalendar(rite:editio:)`).
public enum Editio: String, CaseIterable, Codable, Sendable {
    /// The 1960 rubrics (1962 typical edition): DO's `Rubrics 1960 - 1960`.
    case e1962 = "1962"
    /// The *Divino Afflatu* office as in 1954: DO's `Divino Afflatu - 1954`.
    case e1954 = "1954"

    /// DO's version string for the Roman office in this edition (`Tabulae/data.txt`).
    public static let divinoAfflatu1954 = "Divino Afflatu - 1954"

    /// The edition a rite actually uses: only the Roman rite has the 1954 edition.
    public func effective(for rite: Rite) -> Editio {
        rite == .romanus ? self : .e1962
    }

    /// The DO version-table keys (`Tabulae/data.txt`'s `transfer` column) whose tagged
    /// transfer lines apply, in lookup order: the version's own, then its `transferbase`'s
    /// (`Directorium.pm:204-230`, `get_from_directorium`, and `:235-289`, `transfered`).
    /// 1960 has no transferbase; 1954's is *Divino Afflatu - 1939*, whose key is `DA`
    /// (`docs/rubrics-da1954.md` §2).
    public var transferKeys: [String] {
        switch self {
        case .e1962: ["1960"]
        case .e1954: ["1954", "DA"]
        }
    }

    /// The `Kalendaria` files the version's calendar is flattened from, oldest first: the
    /// `base` column of `Tabulae/data.txt`, walked down from the version.
    public var calendarChainOldestFirst: [String] {
        switch self {
        case .e1962: ["1570", "1888", "1906", "1939", "1954", "1955", "1960"]
        case .e1954: ["1570", "1888", "1906", "1939", "1954"]
        }
    }

    /// The Martyrology's folder (`specials/specprima.pl:145-149`: `Martyrologium`, with
    /// `1960` appended for the 1960 versions; nothing for 1954).
    public var martyrologyFolder: String {
        switch self {
        case .e1962: "Martyrologium1960"
        case .e1954: "Martyrologium"
        }
    }
}

extension Rite {
    /// DO's version string for this rite in an edition (`Rite.doVersion` is the 1962 one).
    public func doVersion(editio: Editio) -> String {
        editio.effective(for: self) == .e1954 ? Editio.divinoAfflatu1954 : doVersion
    }
}

extension ConditionalContext {
    /// The edition this context's version string names: 1954 for `Divino Afflatu - 1954`,
    /// 1962 for any other. (`rite` reads `Divino Afflatu - 1954` as the Roman rite.)
    public var editio: Editio {
        rubrica == Editio.divinoAfflatu1954 ? .e1954 : .e1962
    }
}
