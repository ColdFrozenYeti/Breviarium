import BreviariumKit
import Foundation

/// The date and title block a screen shows (Beta 6: the Ambrosian rite has its own
/// calendar, so this no longer needs the Roman engine's `LiturgicalDay`).
struct ContentDay {
    let day: Int
    let month: Int
    let year: Int
    let titleBlock: TitleBlock

    init(day: Int, month: Int, year: Int, titleBlock: TitleBlock) {
        self.day = day
        self.month = month
        self.year = year
        self.titleBlock = titleBlock
    }

    init(_ liturgicalDay: LiturgicalDay) {
        self.init(day: liturgicalDay.day, month: liturgicalDay.month, year: liturgicalDay.year, titleBlock: liturgicalDay.titleBlock)
    }
}

/// Everything one Vespers screen needs to render, bundled together so the view doesn't
/// have to know how it was assembled.
struct VespersContent {
    let hour: Hour
    let day: ContentDay
    /// "Ad Vesperas" -- fixed, since Vespers is the only hour this project renders so far
    /// (`CLAUDE.md`: "The alpha is Roman Vespers only").
    let hourTitle: String
    /// e.g. "Dies 16 septembris 2026" (`LatinDateLine`).
    let dateLine: String
    /// e.g. "16-Sep-26" -- the footer's short date, in chrome (English), not Latin.
    let shortDate: String
}

/// Loads the bundled data file once and assembles a `VespersContent` for a given date.
/// Every liturgical decision (occurrence, precedence, the `tempore`/`die` conditional
/// context, psalm/antiphon selection, English pairing) happens inside `BreviariumKit`
/// calls; this only wires `Bundle`/`Date` plumbing to them, per `CLAUDE.md`'s "no
/// liturgical logic in the app target".
@MainActor
final class OfficeDataStore {
    private let latinCorpus: OfficeCorpus?
    /// The Latin corpus for each psalter (`DataBundle.makeLatinCorpus(psalter:)`).
    private let latinCorpora: [Psalter: OfficeCorpus]
    private let englishCorpus: OfficeCorpus?
    /// Each rite's calendar (Beta 5): the Dominican one has its own kalendarium and no
    /// Scripture transfers (`DataBundle.makeSanctoralCalendar(rite:)`).
    private let sanctoralCalendars: [Rite: SanctoralCalendar]
    /// The 1954 Roman calendar (2.0 Beta 1): its own transfer tables.
    private let calendar1954: SanctoralCalendar?
    /// Beta 6: Ambrosian Compline, from its own sources (`BreviariumKit.AmbrosianCompline`).
    private var ambrosianCompline: AmbrosianCompline?
    private var kalendariumCache: [String: [KalendariumEntry]] = [:]

    /// What happened while loading the bundle, for the fallback UI to show verbatim --
    /// temporary, diagnostic-only scaffolding while the bundling pipeline is still being
    /// shaken out (`docs/PLAN.md`'s M5 status), not a user-facing error design.
    private(set) var loadDiagnostic = "loaded"


    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        // Fixed locale/timezone: this is chrome text, not something that should drift
        // with the device's region settings (CLAUDE.md's footer example is "16-Sep-26").
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "dd-MMM-yy"
        return formatter
    }()

    init() {
        guard let url = Bundle.main.url(forResource: "breviarium-data", withExtension: "json") else {
            latinCorpus = nil
            latinCorpora = [:]
            englishCorpus = nil
            sanctoralCalendars = [:]
            calendar1954 = nil
            loadDiagnostic = "resource breviarium-data.json not found in Bundle.main"
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            latinCorpus = nil
            latinCorpora = [:]
            englishCorpus = nil
            sanctoralCalendars = [:]
            calendar1954 = nil
            loadDiagnostic = "could not read data at \(url.path)"
            return
        }
        do {
            let bundle = try JSONDecoder().decode(DataBundle.self, from: data)
            let corpora = Dictionary(uniqueKeysWithValues: Psalter.allCases.map { ($0, bundle.makeLatinCorpus(psalter: $0)) })
            latinCorpora = corpora
            latinCorpus = corpora[.vulgate]
            englishCorpus = bundle.makeEnglishCorpus()
            sanctoralCalendars = Dictionary(uniqueKeysWithValues: Rite.allCases.map { ($0, bundle.makeSanctoralCalendar(rite: $0)) })
            calendar1954 = bundle.makeSanctoralCalendar(rite: .romanus, editio: .e1954)
            ambrosianCompline = bundle.ambrosian.map(AmbrosianCompline.init(data:))
        } catch {
            latinCorpus = nil
            latinCorpora = [:]
            englishCorpus = nil
            sanctoralCalendars = [:]
            calendar1954 = nil
            loadDiagnostic = "decode failed: \(error)"
        }
    }

    /// The Theme and Font galleries' fixed preview (1.2): Easter Sunday's *Magnificat*
    /// antiphon and the canticle's first two verses, from the Vulgate data.
    private(set) lazy var gallerySample: [BreviariumKit.Unit] = latinCorpora[.vulgate].map(GallerySample.units(corpus:)) ?? []

    /// Same as `content(for:day:month:year:…)`, for Vespers (kept for existing callers).
    func vespersContent(day: Int, month: Int, year: Int, priest: Bool, psalter: Psalter = .vulgate, english: Bool = false) -> VespersContent? {
        content(for: .vesperae, day: day, month: month, year: year, priest: priest, psalter: psalter, english: english)
    }

    /// One hour of the office for an explicit day/month/year (Beta 2: any day hour).
    /// Explicit integers rather than a `Date`, so a fixed snapshot date can't land on the
    /// wrong day through a timezone (`BreviariumApp`'s `BREVIARIUM_SNAPSHOT_DATE`). `nil`
    /// when the bundled data failed to load, or the date can't be resolved to an office.
    func content(
        for canonicalHour: CanonicalHour, day: Int, month: Int, year: Int, priest: Bool, psalter: Psalter = .vulgate, english: Bool = false,
        officium: Officium = .diei, rite: Rite = .romanus, editio: Editio = .e1962, hymniAntiqui: Bool = false
    ) -> VespersContent? {
        // The screen asks again whenever any setting changes (a theme, a font), and
        // assembling 1954 Matins with English takes a noticeable moment: the last hour
        // assembled is kept until something it depends on changes.
        let key = "\(canonicalHour.rawValue)|\(year)-\(month)-\(day)|\(priest)|\(psalter.rawValue)|\(english)|\(officium.rawValue)|\(rite.rawValue)|\(editio.effective(for: rite).rawValue)|\(hymniAntiqui)"
        if let lastContent, lastContent.key == key { return lastContent.content }
        let content = assembledContent(
            for: canonicalHour, day: day, month: month, year: year, priest: priest, psalter: psalter, english: english,
            officium: officium, rite: rite, editio: editio, hymniAntiqui: hymniAntiqui
        )
        lastContent = (key, content)
        return content
    }

    private var lastContent: (key: String, content: VespersContent?)?

    private func assembledContent(
        for canonicalHour: CanonicalHour, day: Int, month: Int, year: Int, priest: Bool, psalter: Psalter, english: Bool,
        officium: Officium, rite: Rite, editio: Editio, hymniAntiqui: Bool
    ) -> VespersContent? {
        if rite == .ambrosianus { return ambrosianContent(day: day, month: month, year: year, priest: priest) }
        let editio = editio.effective(for: rite)
        guard let latinCorpus = latinCorpora[psalter] ?? latinCorpus, let englishCorpus, let sanctoralCalendar = calendar(rite: rite, editio: editio)
        else { return nil }

        // DO evaluates `(sed ad …)` conditionals against the hour (`$hora`), and every
        // rite's own branch against its version string (`Rite.doVersion`).
        var context = ConditionalContextBuilder.build(
            day: day, month: month, year: year,
            ad: canonicalHour.doName, rubrica: rite.doVersion(editio: editio),
            corpus: latinCorpus, sanctoralCalendar: sanctoralCalendar
        )
        context.hymniAntiqui = hymniAntiqui
        // English is assembled only when it's shown: the English lookups roughly double
        // the assembly's work.
        let assembler = HourAssembler(
            corpus: latinCorpus, context: context, calendar: sanctoralCalendar, englishCorpus: english ? englishCorpus : nil
        )
        guard let hour = assembler.assemble(canonicalHour, day: day, month: month, year: year, priest: priest, officium: officium) else {
            loadDiagnostic = "assemble(\(canonicalHour)) returned nil for \(year)-\(month)-\(day)"
            return nil
        }

        let calendarEngine = LiturgicalCalendarEngine(corpus: latinCorpus, context: context, sanctoralCalendar: sanctoralCalendar)
        guard let liturgicalDay = calendarEngine.day(for: canonicalHour, day: day, month: month, year: year, officium: officium) else {
            loadDiagnostic = "LiturgicalCalendarEngine.day(for:) returned nil for \(year)-\(month)-\(day)"
            return nil
        }

        let displayDate = Self.utcCalendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()

        return VespersContent(
            hour: hour,
            day: ContentDay(liturgicalDay),
            hourTitle: canonicalHour.title,
            dateLine: LatinDateLine.format(day: day, month: month, year: year),
            shortDate: Self.shortDateFormatter.string(from: displayDate)
        )
    }

    /// The Martyrology read on a date (Beta 4): tomorrow's entry, Latin only, the same
    /// under every office. The title block is the day's, as at Prime, where it is read.
    /// Under *Dominicanus* it is the 1960 Roman Martyrology too (decision 4 of
    /// `docs/Beta_5_plan.md`), with the Dominican day's title block.
    func martyrologyContent(day: Int, month: Int, year: Int, rite: Rite = .romanus, editio: Editio = .e1962) -> VespersContent? {
        let editio = editio.effective(for: rite)
        guard let latinCorpus, let romanCalendar = sanctoralCalendars[.romanus], let riteCalendar = calendar(rite: rite, editio: editio) else { return nil }
        let context = ConditionalContextBuilder.build(
            day: day, month: month, year: year, ad: "Prima", rubrica: Rite.romanus.doVersion, corpus: latinCorpus, sanctoralCalendar: romanCalendar
        )
        let riteContext = ConditionalContextBuilder.build(
            day: day, month: month, year: year, ad: "Prima", rubrica: rite.doVersion(editio: editio), corpus: latinCorpus, sanctoralCalendar: riteCalendar
        )
        // The Dominican office reads the 1960 Roman Martyrology (Beta 5, decision 4); under
        // *Editio 1954* it is the 1954 one, DO's plain `Martyrologium` (2.0 Beta 1).
        let martyrology = editio == .e1954
            ? MartyrologyAssembler(corpus: latinCorpus, context: riteContext, calendar: riteCalendar)
            : MartyrologyAssembler(corpus: latinCorpus, context: context, calendar: romanCalendar)
        guard let hour = martyrology.assemble(day: day, month: month, year: year),
            let liturgicalDay = LiturgicalCalendarEngine(corpus: latinCorpus, context: riteContext, sanctoralCalendar: riteCalendar)
            .day(for: .prima, day: day, month: month, year: year)
        else {
            loadDiagnostic = "the Martyrology could not be assembled for \(year)-\(month)-\(day)"
            return nil
        }
        let displayDate = Self.utcCalendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
        return VespersContent(
            hour: hour, day: ContentDay(liturgicalDay), hourTitle: "Martyrologium",
            dateLine: LatinDateLine.format(day: day, month: month, year: year),
            shortDate: Self.shortDateFormatter.string(from: displayDate)
        )
    }

    /// Beta 6: Ambrosian Compline, Latin only, with the day from the *Kalendarium
    /// Ambrosianum*. Nothing here reads the Divinum Officium corpus.
    private func ambrosianContent(day: Int, month: Int, year: Int, priest: Bool) -> VespersContent? {
        guard let compline = ambrosianCompline else {
            loadDiagnostic = "the bundle has no Ambrosian data"
            return nil
        }
        let displayDate = Self.utcCalendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
        return VespersContent(
            hour: compline.assemble(day: day, month: month, year: year, priest: priest),
            day: ContentDay(day: day, month: month, year: year, titleBlock: compline.titleBlock(day: day, month: month, year: year)),
            hourTitle: CanonicalHour.completorium.title,
            dateLine: LatinDateLine.format(day: day, month: month, year: year),
            shortDate: Self.shortDateFormatter.string(from: displayDate)
        )
    }

    /// A month of the *Kalendarium* (1.4, which replaced *Jump to date* and its colour
    /// dots), computed once per month and rite: every row comes from the engine
    /// (`BreviariumKit.Kalendarium`), as the hours' own title does, and its colour from
    /// the same `CalendarColor` the dots had (Ambrosian: `AmbrosianCalendar.color`).
    func kalendarium(year: Int, month: Int, rite: Rite, editio: Editio = .e1962) -> [KalendariumEntry] {
        let editio = editio.effective(for: rite)
        let key = "\(rite.rawValue)|\(editio.rawValue)|\(year * 100 + month)"
        if let cached = kalendariumCache[key] { return cached }
        let entries: [KalendariumEntry]
        if rite.usesDivinumOfficium {
            guard let latinCorpus, let sanctoralCalendar = calendar(rite: rite, editio: editio) else { return [] }
            entries = Kalendarium.month(year: year, month: month, rite: rite, editio: editio, corpus: latinCorpus, sanctoralCalendar: sanctoralCalendar)
        } else {
            guard let calendar = ambrosianCompline?.calendar else { return [] }
            entries = Kalendarium.month(year: year, month: month, ambrosian: calendar)
        }
        kalendariumCache[key] = entries
        return entries
    }

    /// The rite's calendar, the 1954 one for *Editio 1954* under *Romanus*.
    private func calendar(rite: Rite, editio: Editio) -> SanctoralCalendar? {
        rite == .romanus && editio == .e1954 ? calendar1954 : sanctoralCalendars[rite]
    }
}
