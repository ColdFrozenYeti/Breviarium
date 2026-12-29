import BreviariumKit
import SwiftUI

/// `CLAUDE.md`'s "Settings (Universalis-style toggles)" screen, light or dark as the
/// chosen theme is (1.2), rather than following the system's own appearance.
struct SettingsView: View {
    @Environment(\.theme) private var theme
    @ObservedObject var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Ritus") {
                    // The office is chosen under the rite (Beta 4, decided 2026-09-26; the
                    // Dominican office, Beta 5; Ambrosian Compline, Beta 6).
                    ForEach([Rite.romanus, .dominicanus, .ambrosianus], id: \.self) { rite in
                        NavigationLink {
                            OfficiumView(settings: settings, rite: rite)
                        } label: {
                            HStack {
                                Text(OfficiumView.name(of: rite))
                                    .foregroundStyle(theme.liturgicalText)
                                Spacer()
                                if settings.rite == rite {
                                    Text(OfficiumView.label(for: settings.officium, rite: rite))
                                        .font(.footnote)
                                        .foregroundStyle(theme.chrome)
                                }
                            }
                        }
                        .accessibilityIdentifier("ritus\(OfficiumView.name(of: rite))")
                    }
                    // 2.0 Beta 1 (decided 2026-12-12): the Roman office's edition, *1962* or
                    // the 1954 *Divino Afflatu* office; hidden under the other rites.
                    if settings.rite == .romanus {
                        Picker("Editio", selection: $settings.editio) {
                            Text("1962").tag(Editio.e1962)
                            Text("1954").tag(Editio.e1954)
                        }
                        .accessibilityIdentifier("editioPicker")
                    }
                }

                // What the office says: one block since 1.2.1 (the user, 11 October 2026).
                Section {
                    Toggle("Sacerdos vel diaconus adest", isOn: $settings.priestPresent)
                    // 2.1: the hymns from before Urban VIII's revision of 1632. The Dominican
                    // office always has them, and Ambrosian Compline has its own.
                    Toggle("Hymni antiqui", isOn: $settings.hymniAntiqui)
                        .accessibilityIdentifier("hymniAntiquiToggle")
                        .disabled(settings.rite != .romanus)
                    Toggle("Rubricæ", isOn: $settings.showRubrics)
                    Toggle("English translation", isOn: $settings.showEnglish)
                        .accessibilityIdentifier("englishToggle")
                        .disabled(settings.rite == .ambrosianus)
                    // Latin labels, like the other toggles (Beta 1 open question 1).
                    Picker("Psalterium", selection: $settings.psalter) {
                        Text("Vulgata").tag(Psalter.vulgate)
                        Text("Pii XII").tag(Psalter.pius12)
                    }
                    .accessibilityIdentifier("psalterPicker")
                    .disabled(settings.rite == .ambrosianus)
                } footer: {
                    // Beta 6: Ambrosian Compline is Latin only, in its own psalter.
                    if settings.rite == .ambrosianus {
                        Text("Completorium Ambrosianum is in Latin only, with the Ambrosian psalter.")
                            .foregroundStyle(theme.chrome)
                    }
                }

                Section {
                    Picker("Scrolling", selection: $settings.readingMode) {
                        Text("Horizontal").tag(ReadingMode.horizontal)
                        Text("Vertical").tag(ReadingMode.vertical)
                    }
                    .accessibilityIdentifier("readingModePicker")
                    Picker("Page turn", selection: $settings.pageTurn) {
                        Text("Page curl").tag(PageTurn.curl)
                        Text("Slide").tag(PageTurn.slide)
                    }
                    .disabled(settings.readingMode == .vertical)
                    .accessibilityIdentifier("pageTurnPicker")
                    // 1.4: the reader's menus, visible by default.
                    Picker("Menus", selection: $settings.menus) {
                        ForEach(MenuStyle.allCases, id: \.self) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    .accessibilityIdentifier("menusPicker")
                    // 1.7: the screen never dims or locks while the app is open.
                    Toggle("Keep screen awake", isOn: $settings.keepScreenAwake)
                        .accessibilityIdentifier("keepScreenAwakeToggle")
                } header: {
                    Text("Reading")
                }

                // How the page looks: the text size, then the theme and the font, each
                // chosen from a gallery like the app icon's (`StyleGalleries.swift`); one
                // block since 1.2.1 (the user, 11 October 2026).
                Section("Appearance") {
                    Picker("Text size", selection: $settings.textSize) {
                        ForEach(TextSizeSetting.allCases, id: \.self) { size in
                            Text(Self.label(for: size)).tag(size)
                        }
                    }
                    .pickerStyle(.segmented)
                    StyleRow(title: "Theme", value: settings.theme.name, identifier: "themePicker") {
                        ThemeGallery(settings: settings)
                    }
                    StyleRow(title: "Font", value: settings.font.name, identifier: "fontPicker") {
                        FontGallery(settings: settings)
                    }
                }

                // 1.6: a reminder for each hour, on its own page. It and the app icon
                // sit as boxes of their own, without headers (the user, 15 November 2026).
                Section {
                    StyleRow(title: "Notifications", value: Reminders.summary(settings.reminders), identifier: "notificationsRow") {
                        NotificationsView(settings: settings)
                    }
                }

                Section {
                    AppIconRow()
                }

                Section {
                    NavigationLink("Release notes") {
                        ReleaseNotesView()
                    }
                    NavigationLink("About") {
                        AboutView()
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(theme.colorScheme)
    }

    private static func label(for size: TextSizeSetting) -> String {
        switch size {
        case .small: "S"
        case .standard: "M"
        case .large: "L"
        case .extraLarge: "XL"
        case .largest: "XXL"
        }
    }
}

/// A rite's offices (Beta 4; Beta 5 for *Dominicanus*): the day's office is the default;
/// the other two are the votive offices the breviary provides. Choosing one chooses the
/// rite too.
struct OfficiumView: View {
    @Environment(\.theme) private var theme
    @ObservedObject var settings: SettingsStore
    let rite: Rite

    static func name(of rite: Rite) -> String {
        switch rite {
        case .romanus: "Romanus"
        case .dominicanus: "Dominicanus"
        case .ambrosianus: "Ambrosianus"
        }
    }

    /// The offices under a rite. *Ambrosianus* names only the one that exists
    /// (`CLAUDE.md`, decided 2026-10-01): Compline, under the day's office.
    static func offices(of rite: Rite) -> [Officium] {
        rite == .ambrosianus ? [.diei] : Officium.ordinary
    }

    static func label(for officium: Officium, rite: Rite = .romanus) -> String {
        if rite == .ambrosianus { return "Completorium Ambrosianum" }
        return switch officium {
        case .diei: "Officium diei"
        case .parvumBMV: "Officium parvum B.M.V."
        case .defunctorum: "Officium defunctorum"
        default: "Officium votivum"
        }
    }

    private var chosenVotive: Bool { settings.rite == rite && settings.officium.isVotive }

    var body: some View {
        List {
            Section("Officium") {
                ForEach(Self.offices(of: rite), id: \.self) { officium in
                    Button {
                        settings.rite = rite
                        settings.officium = officium
                    } label: {
                        HStack {
                            Text(Self.label(for: officium, rite: rite))
                                .foregroundStyle(theme.liturgicalText)
                            Spacer()
                            if settings.rite == rite, settings.officium == officium {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(theme.icon)
                            }
                        }
                    }
                    .accessibilityIdentifier("officium-\(officium.rawValue)")
                }
                // 2.1: the votive offices, on a page of their own. Not under *Ambrosianus*.
                if rite.usesDivinumOfficium {
                    NavigationLink {
                        OfficiumVotivumView(settings: settings, rite: rite)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Officium votivum")
                                    .foregroundStyle(theme.liturgicalText)
                                if chosenVotive, let title = settings.officium.votiveTitle {
                                    Text(title)
                                        .font(.footnote)
                                        .foregroundStyle(theme.chrome)
                                }
                            }
                            Spacer()
                            if chosenVotive {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(theme.icon)
                            }
                        }
                    }
                    .accessibilityIdentifier("officium-votivum")
                }
            }
        }
        .navigationTitle(Self.name(of: rite))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The votive offices of 2.1 (`docs/2.1_votives_plan.md`): the Dedication of a church, the
/// common of Our Lady and the commons of the saints. Choosing one chooses the rite too.
struct OfficiumVotivumView: View {
    @Environment(\.theme) private var theme
    @ObservedObject var settings: SettingsStore
    let rite: Rite

    var body: some View {
        List {
            Section {
                ForEach(Officium.votives, id: \.self) { officium in
                    Button {
                        settings.rite = rite
                        settings.officium = officium
                    } label: {
                        HStack {
                            Text(Self.label(for: officium))
                                .foregroundStyle(theme.liturgicalText)
                            Spacer()
                            if settings.rite == rite, settings.officium == officium {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(theme.icon)
                            }
                        }
                    }
                    .accessibilityIdentifier("officium-\(officium.rawValue)")
                }
            } header: {
                Text("Commune")
            } footer: {
                Text("Lasts until the end of the day, then the app returns to Officium diei.")
                    .foregroundStyle(theme.chrome)
            }
        }
        .navigationTitle("Officium votivum")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// "Unius Martyris Pontificis", under the heading *Commune*.
    static func label(for officium: Officium) -> String {
        let heading = officium.communeHeading ?? ""
        return heading.prefix(1).uppercased() + heading.dropFirst()
    }
}

#Preview {
    SettingsView(settings: SettingsStore())
}
