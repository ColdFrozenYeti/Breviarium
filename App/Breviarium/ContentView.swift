import Combine
import SwiftUI
import BreviariumKit

/// The app's single screen: one hour of the Roman office for a given date (Beta 2: the
/// day hours, Lauds to Compline). Real content only -- no liturgical logic lives here,
/// every decision already happened inside `OfficeDataStore`'s `BreviariumKit` calls.
struct ContentView: View {
    enum DateSource {
        case now
        /// A specific day/month/year, bypassing `Date`/`Calendar` entirely -- used for
        /// deterministic UI-test snapshots (`BreviariumApp`'s `BREVIARIUM_SNAPSHOT_DATE`).
        case fixed(day: Int, month: Int, year: Int)
    }

    let dateSource: DateSource
    /// A section to open at (UI tests only; see `BreviariumApp`).
    let initialSection: String?
    /// The hour chosen: at launch the hour for the time of day (decided 2026-09-24), or
    /// `BREVIARIUM_SNAPSHOT_HOUR` in UI tests; then the hour picker's. What is shown is
    /// that hour in the chosen office (`OfficeHour.shown(in:)`).
    @State private var selection: OfficeHour

    private let dataStore = OfficeDataStore()
    @StateObject private var settings = SettingsStore()
    @Environment(\.scenePhase) private var scenePhase
    /// The date actually being shown -- starts at `dateSource`'s own date, then moves
    /// independently via the previous/next-day and jump-to-date controls (`VespersView`'s
    /// own doc comment covers why `SimpleDate`, not `Date`, is what those pass back).
    @State private var displayedDate: SimpleDate
    /// The office's settings as they were when Settings opened, until it has closed
    /// (`OfficeChoice`); `nil` the rest of the time.
    @State private var heldChoice: OfficeChoice?

    init(dateSource: DateSource = .now, initialSection: String? = nil, initialHour: OfficeHour? = nil) {
        self.dateSource = dateSource
        self.initialSection = initialSection
        _selection = State(initialValue: initialHour ?? .hour(Self.hourForTimeOfDay(Date())))
        switch dateSource {
        case .now: _displayedDate = State(initialValue: .today())
        case .fixed(let day, let month, let year): _displayedDate = State(initialValue: SimpleDate(day: day, month: month, year: year))
        }
    }

    /// Today, for the Kalendarium's frame: the fixed date under UI tests, so their
    /// captures don't change with the day they run.
    private var today: SimpleDate {
        switch dateSource {
        case .now: .today()
        case .fixed(let day, let month, let year): SimpleDate(day: day, month: month, year: year)
        }
    }

    var body: some View {
        page
            // The chosen theme (1.2) for every view below, sheets included, and the
            // system's own parts light or dark to match it.
            .environment(\.theme, settings.theme.theme)
            .environment(\.gallerySample, dataStore.gallerySample)
            .preferredColorScheme(settings.theme.theme.colorScheme)
            // A tap on a widget (1.5): its hour and date, as a tap on a Kalendarium day
            // opens a date, under the app's own rite and office.
            .onOpenURL { url in open(url) }
            // A tap on a reminder (1.6) takes the same path, through the same link.
            .onReceive(NotificationRouter.shared.$link.compactMap { $0 }) { url in
                open(url)
                NotificationRouter.shared.link = nil
            }
            // The reminders: re-synced at launch and on coming to the foreground, which
            // also notices a permission turned off in iOS Settings.
            .task { await ReminderCenter.shared.refresh(settings) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await ReminderCenter.shared.refresh(settings) } }
                // A votive office of an earlier day gives way to the day's (2.1).
                if phase == .active { settings.endVotiveOfAnotherDay() }
                // Keep screen awake (1.7): set again each time the app comes to the front,
                // as iOS may have reset it while the app was away.
                if phase == .active { ScreenAwake.apply(settings.keepScreenAwake) }
            }
            .onAppear { ScreenAwake.apply(settings.keepScreenAwake) }
    }

    /// Opens a widget's or a reminder's link: its hour and date, under the app's own
    /// *Ritus* and *Officium*; saved settings never change.
    private func open(_ url: URL) {
        guard let link = WidgetData.parse(url), let hour = OfficeHour(key: link.hour) else { return }
        displayedDate = SimpleDate(day: link.day, month: link.month, year: link.year)
        selection = hour
    }

    @ViewBuilder
    private var page: some View {
        if let content = vespersContent {
            VespersView(
                content: content, settings: settings, choice: choice,
                onSettingsShown: { shown in heldChoice = shown ? OfficeChoice(settings) : nil },
                selection: shownHour,
                onSelectHour: { selection = $0 },
                kalendarium: { year, month in dataStore.kalendarium(year: year, month: month, rite: settings.rite, editio: settings.editio) },
                today: today,
                onPreviousDay: { displayedDate = SimpleDate(Computus.addDays(-1, day: displayedDate.day, month: displayedDate.month, year: displayedDate.year)) },
                onNextDay: { displayedDate = SimpleDate(Computus.addDays(1, day: displayedDate.day, month: displayedDate.month, year: displayedDate.year)) },
                onJump: { newDate in displayedDate = newDate },
                initialSection: initialSection
            )
        } else {
            ZStack {
                settings.theme.theme.background.ignoresSafeArea()
                // Includes OfficeDataStore's own diagnostic string -- temporary, while
                // the bundling pipeline is still being shaken out (see its doc comment).
                Text("\(shownHour.title) could not be loaded for this date.\n\(dataStore.loadDiagnostic)")
                    .foregroundStyle(settings.theme.theme.chrome)
                    .padding()
            }
        }
    }

    /// The hour for the time of day (decided 2026-09-24; Matins added in Beta 3): Matins
    /// until 05:00, Lauds until 09:00, Terce until 12:00, Sext until 15:00, None until
    /// 17:00, Vespers until 20:00, then Compline. Prime is reached from the picker.
    static func hourForTimeOfDay(_ date: Date, calendar: Calendar = .current) -> CanonicalHour {
        // The schedule lives in the Kit (1.5), shared with the widgets.
        CanonicalHour.forTimeOfDay(clockHour: calendar.component(.hour, from: date))
    }

    private var choice: OfficeChoice { heldChoice ?? OfficeChoice(settings) }

    private var shownHour: OfficeHour { selection.shown(in: choice.officium, rite: choice.rite) }

    private var vespersContent: VespersContent? {
        switch shownHour {
        case .hour(let hour):
            dataStore.content(
                for: hour, day: displayedDate.day, month: displayedDate.month, year: displayedDate.year, priest: choice.priest,
                psalter: choice.psalter, english: choice.english, officium: choice.officium, rite: choice.rite,
                editio: choice.editio, hymniAntiqui: choice.hymniAntiqui
            )
        case .martyrologium:
            dataStore.martyrologyContent(day: displayedDate.day, month: displayedDate.month, year: displayedDate.year, rite: choice.rite, editio: choice.editio)
        }
    }
}

#Preview {
    ContentView()
}
