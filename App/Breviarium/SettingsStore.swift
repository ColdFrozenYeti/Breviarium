import BreviariumKit
import Foundation
import WidgetKit

/// `CLAUDE.md`'s "Settings (Universalis-style toggles)" -- `UserDefaults`-backed, since
/// this is a single-user, fully offline app with no iCloud entitlement a free Apple ID
/// could sign anyway (`CLAUDE.md`'s "No capability a free Apple ID can't sign").
///
/// Defaults picked to match what the rest of the codebase already assumed before this
/// store existed: `priestPresent = false` (every existing `HourAssembler`/`OfficeDataStore`
/// call site defaults `priest: false`), `showRubrics = true` and `showEnglish = false`
/// (`VespersView`'s own previous hardcoded values), `textSize = .standard` (what
/// `design/reference/Format.png` was measured at).
/// How the office moves: book-style horizontal pages (the default, per `CLAUDE.md`'s
/// "swipes horizontally between pages") or one continuous vertical scroll.
enum ReadingMode: String, CaseIterable {
    case horizontal, vertical
}

/// How a horizontal page turns: a book-like page curl (the default since 1.2, decided
/// 2026-10-10) or a sideways slide.
enum PageTurn: String, CaseIterable {
    case slide, curl
}

/// The reader's menus (1.4, `docs/1.4_plan.md`): *Standard* (the default, in the theme's
/// rubric colour, with a picker chevron on the hour title and a calendar button), *Prayer*
/// (the plain grey look before 1.4) or *Hidden* (only the prayer and a bare page number;
/// a tap on the page number or the top strip brings the menus back for a moment).
enum MenuStyle: String, CaseIterable {
    case standard, prayer, hidden

    var label: String {
        switch self {
        case .standard: "Standard"
        case .prayer: "Prayer"
        case .hidden: "Hidden"
        }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    @Published var priestPresent: Bool {
        didSet { defaults.set(priestPresent, forKey: Keys.priestPresent) }
    }
    /// *Hymni antiqui* (2.1, decided 2026-12-26): the Roman hymns as they were before Urban
    /// VIII's revision of 1632; off by default (`docs/hymni-antiqui.md`).
    @Published var hymniAntiqui: Bool {
        didSet { defaults.set(hymniAntiqui, forKey: Keys.hymniAntiqui) }
    }
    @Published var showRubrics: Bool {
        didSet { defaults.set(showRubrics, forKey: Keys.showRubrics) }
    }
    @Published var showEnglish: Bool {
        didSet { defaults.set(showEnglish, forKey: Keys.showEnglish) }
    }
    @Published var textSize: TextSizeSetting {
        didSet { defaults.set(textSize.rawValue, forKey: Keys.textSize) }
    }
    @Published var readingMode: ReadingMode {
        didSet { defaults.set(readingMode.rawValue, forKey: Keys.readingMode) }
    }
    @Published var pageTurn: PageTurn {
        didSet { defaults.set(pageTurn.rawValue, forKey: Keys.pageTurn) }
    }
    /// The Vulgate by default, the Pius XII (Bea) psalter as an option (`CLAUDE.md`).
    @Published var psalter: Psalter {
        didSet {
            defaults.set(psalter.rawValue, forKey: Keys.psalter)
            shareWithWidgets()
        }
    }

    /// The office said under the Roman rite (Beta 4, decided 2026-09-26): the day's by
    /// default, the Little Office of Our Lady, or the Office of the Dead; from 2.1 a
    /// votive office too, which lasts until the end of the day it was chosen on.
    @Published var officium: Officium {
        didSet {
            if officium.isVotive {
                votiveDay = Self.dayKey()
                defaults.set(votiveDay, forKey: Keys.votiveDay)
            }
            defaults.set(officium.rawValue, forKey: Keys.officium)
            shareWithWidgets()
        }
    }

    /// The day the votive office was chosen on, by the phone's clock (`dayKey`).
    private var votiveDay: String?

    /// After the day it was chosen on, a votive office gives way to the day's (decided
    /// 26 December 2026). Called when the app comes to the front, never at midnight itself,
    /// so an office being prayed isn't taken off the screen.
    func endVotiveOfAnotherDay() {
        if officium.isVotive, votiveDay != Self.dayKey() { officium = .diei }
    }

    /// "2026-12-26", in the phone's own time zone.
    static func dayKey(_ date: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    /// The rite (Beta 5): *Romanus* by default, or *Dominicanus*, each with its offices.
    @Published var rite: Rite {
        didSet {
            defaults.set(rite.rawValue, forKey: Keys.rite)
            shareWithWidgets()
        }
    }

    /// The edition of the Roman office (2.0 Beta 1, decided 2026-12-12): *1962* by
    /// default, or *1954*, the *Divino Afflatu* office; only under *Romanus*
    /// (`effectiveEditio`).
    @Published var editio: Editio {
        didSet {
            defaults.set(editio.rawValue, forKey: Keys.editio)
            shareWithWidgets()
        }
    }

    /// The edition the office is said in: the chosen one under *Romanus*, else 1962.
    var effectiveEditio: Editio { editio.effective(for: rite) }

    /// The colour theme (1.2): *Nox*, the look since the alpha, by default.
    @Published var theme: ThemeChoice {
        didSet {
            defaults.set(theme.rawValue, forKey: Keys.theme)
            shareWithWidgets()
        }
    }

    /// The office's typeface (1.2): Hoefler Text, the font since the alpha, by default.
    @Published var font: FontChoice {
        didSet {
            defaults.set(font.rawValue, forKey: Keys.font)
            shareWithWidgets()
        }
    }

    /// The reader's menus (1.4): *Standard* by default.
    @Published var menus: MenuStyle {
        didSet { defaults.set(menus.rawValue, forKey: Keys.menus) }
    }

    /// Keep screen awake (1.7, decided 2026-11-17): off by default; on, the screen never
    /// dims or locks while the app is open (`ScreenAwake`).
    @Published var keepScreenAwake: Bool {
        didSet {
            defaults.set(keepScreenAwake, forKey: Keys.keepScreenAwake)
            ScreenAwake.apply(keepScreenAwake)
        }
    }

    /// The reminders (1.6), by `OfficeHour.key`: all off when nothing is saved. Every
    /// change re-syncs what the system has scheduled.
    @Published var reminders: [String: HourReminder] {
        didSet {
            if let data = try? JSONEncoder().encode(reminders) { defaults.set(data, forKey: Keys.reminders) }
            ReminderCenter.shared.sync(reminders)
        }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let priestPresent = "settings.priestPresent"
        static let hymniAntiqui = "settings.hymniAntiqui"
        static let showRubrics = "settings.showRubrics"
        static let showEnglish = "settings.showEnglish"
        static let textSize = "settings.textSize"
        static let readingMode = "settings.readingMode"
        static let pageTurn = "settings.pageTurn"
        static let psalter = "settings.psalter"
        static let officium = "settings.officium"
        static let votiveDay = "settings.votiveDay"
        static let rite = "settings.rite"
        static let editio = "settings.editio"
        static let theme = "settings.theme"
        static let font = "settings.font"
        static let menus = "settings.menus"
        static let reminders = "settings.reminders"
        static let keepScreenAwake = "settings.keepScreenAwake"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // `bool(forKey:)` rather than `as? Bool`: a UI test's `-key YES` launch argument
        // arrives as the string "YES", which only `bool(forKey:)` reads as true.
        func bool(_ key: String, default value: Bool) -> Bool {
            defaults.object(forKey: key) == nil ? value : defaults.bool(forKey: key)
        }
        priestPresent = bool(Keys.priestPresent, default: false)
        hymniAntiqui = bool(Keys.hymniAntiqui, default: false)
        showRubrics = bool(Keys.showRubrics, default: true)
        showEnglish = bool(Keys.showEnglish, default: false)
        let storedRaw = defaults.string(forKey: Keys.textSize)
        textSize = storedRaw.flatMap { raw in TextSizeSetting.allCases.first { $0.rawValue == raw } } ?? .standard
        readingMode = defaults.string(forKey: Keys.readingMode).flatMap(ReadingMode.init(rawValue:)) ?? .horizontal
        pageTurn = defaults.string(forKey: Keys.pageTurn).flatMap(PageTurn.init(rawValue:)) ?? .curl
        psalter = defaults.string(forKey: Keys.psalter).flatMap(Psalter.init(rawValue:)) ?? .vulgate
        officium = defaults.string(forKey: Keys.officium).flatMap(Officium.init(rawValue:)) ?? .diei
        votiveDay = defaults.string(forKey: Keys.votiveDay)
        rite = defaults.string(forKey: Keys.rite).flatMap(Rite.init(rawValue:)) ?? .romanus
        editio = defaults.string(forKey: Keys.editio).flatMap(Editio.init(rawValue:)) ?? .e1962
        theme = defaults.string(forKey: Keys.theme).flatMap(ThemeChoice.init(rawValue:)) ?? .classicDark
        font = defaults.string(forKey: Keys.font).flatMap(FontChoice.init(rawValue:)) ?? .serif
        menus = defaults.string(forKey: Keys.menus).flatMap(MenuStyle.init(rawValue:)) ?? .standard
        keepScreenAwake = bool(Keys.keepScreenAwake, default: false)
        // Saved as JSON data. A UI test pins them with `-settings.reminders {}` (all off),
        // or sets some through `BREVIARIUM_SNAPSHOT_REMINDERS` (JSON, debug builds only).
        var remindersJSON = defaults.data(forKey: Keys.reminders)
        #if DEBUG
        if let preset = ProcessInfo.processInfo.environment["BREVIARIUM_SNAPSHOT_REMINDERS"] { remindersJSON = Data(preset.utf8) }
        #endif
        reminders = remindersJSON.flatMap { try? JSONDecoder().decode([String: HourReminder].self, from: $0) } ?? [:]
        endVotiveOfAnotherDay()
        // The widgets follow these (1.5): a fresh install, or a build from before 1.5,
        // shares them once at launch.
        shareWithWidgets()
    }

    /// Copies the six settings the widgets follow into the App Group (`WidgetSettings`),
    /// and has every widget redraw when they changed (decided 2026-11-14).
    private func shareWithWidgets() {
        // Under a votive office the widgets keep the day's own (decided 26 December 2026).
        let widgetOfficium = officium.isVotive ? .diei : officium
        let shared = WidgetSettings(rite: rite, editio: editio, officium: widgetOfficium, psalter: psalter, theme: theme, font: font)
        if shared.save() { WidgetCenter.shared.reloadAllTimelines() }
    }
}

/// The settings that decide which office is assembled: the rite, its edition and office,
/// the psalter, the hymns, the English and the priest. While Settings is open the screen behind it
/// keeps the choice it had (`ContentView.heldChoice`), and the office is assembled and
/// paginated again once, after the sheet has closed: changing *Editio* on 1954 Matins
/// with English froze the Settings menu for a moment (found on the phone, 14 December 2026).
struct OfficeChoice: Equatable {
    var priest: Bool
    var psalter: Psalter
    var english: Bool
    var officium: Officium
    var rite: Rite
    var editio: Editio
    var hymniAntiqui: Bool

    @MainActor init(_ settings: SettingsStore) {
        priest = settings.priestPresent
        psalter = settings.psalter
        english = settings.showEnglish
        officium = settings.officium
        rite = settings.rite
        editio = settings.effectiveEditio
        hymniAntiqui = settings.hymniAntiqui && settings.rite == .romanus
    }
}
