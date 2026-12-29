import SwiftUI

/// What each release added, newest first, opened from Settings like About. Written into
/// the app rather than read from the repository, which never ships inside the bundle.
struct ReleaseNotesView: View {
    private struct Release: Identifiable {
        var name: String
        var notes: [String]
        var id: String { name }
    }

    private static let releases: [Release] = [
        Release(name: "2.1", notes: [
            "Votive offices, for a church's own dedication, titular or patron: the Dedication, the common of Our Lady and 17 commons of the saints. Choose one under Officium votivum in Settings, below Romanus or Dominicanus. It lasts until the end of the day, then the app returns to the day's office.",
            "Every hour is there, in the 1962 and 1954 editions and the Dominican rite, with both psalters and the English. Each is said as a first class feast, with N. for the saint's name and only the commemorations the rubrics allow.",
            "The Kalendarium and the widgets keep to the day's own office.",
            "Hymni antiqui, in Settings below Sacerdos vel diaconus adest: on, the Roman office, 1962 or 1954, has its hymns as they were before Pope Urban VIII had them rewritten in 1632: Cónditor alme síderum, Ad cenam Agni próvidi, Urbs beáta Ierúsalem. Off by default. The Dominican office always has them.",
            "With English on, a hymn whose older text has no translation of its own keeps the revised hymn's, with a small grey line saying so.",
        ]),
        Release(name: "2.0 Beta 1", notes: [
            "The Roman office of 1954, before the 1955 simplification, under the Divino Afflatu rubrics: choose it under Editio in Settings, below Romanus. 1962 stays the default.",
            "Everything the 1962 office has is there in the 1954 edition: every hour with its octaves, vigils and first Vespers, the Preces, the suffrage of the saints and the Quicumque, the Little Office, the Office of the Dead, the 1954 Martyrology, both psalters and the English.",
            "The widgets, the reminders and the Kalendarium follow the edition you choose.",
            "Under 1954, each day is ranked as the 1954 breviary ranks it (Simplex, Semiduplex, Duplex, Duplex majus, of the II. or I. class), with its commemorations under the title and, at Vespers, whose Vespers are said. The Kalendarium gives the ranks in short: semid., dupl., dupl. maj., II cl., I cl.",
            "Under 1954, Iube, domne, benedícere is said with a priest or deacon present, and Iube, Dómine, benedícere without, at Matins, Prime and Compline, without the rubric that explained it.",
            "Changing Editio in Settings changes the office as soon as Settings closes, without stopping the menu, and switching back and forth is quicker.",
            "At Matins, Dómine, lábia mea apéries has the small cross on the lips, ✙︎, as Convérte nos has at Compline.",
            "In the 1962 office, the Ember days and the Advent ferias from 17 to 23 December are shown as II class, as the 1960 rubrics have them, instead of III class. The days of the Easter and Pentecost octaves read Dies Octavæ I. classis.",
        ]),
        Release(name: "1.7", notes: [
            "The iPhone Duo: Breviarium fills the whole open screen, and follows it as it folds and unfolds. Open on its side, it shows two pages like an open book, with the Latin and the English facing each other. Folded, it is the iPhone app as before.",
            "Keep screen awake, under Reading in Settings: on, the screen never dims or locks while Breviarium is open.",
            "Thea, a tenth app icon: the initial B of the Psalter of Hanuš from Kolovrat, redrawn in pink.",
            "On a Dark Home Screen, the Northumberland Simple and Northumberland icons show Northumberland Inverted.",
            "Reminders no longer wait for good if iOS doesn't answer: a change is still saved, and scheduled as soon as iOS responds.",
        ]),
        Release(name: "1.6.1", notes: [
            "Tapping a reminder opens its hour again, instead of closing the app.",
            "The Kalendarium opens on the day shown, without showing January first.",
            "At Compline, the Glória Patri after Deus in adiutórium is upright, and Sicut erat and the Allelúia in italic, as at the other hours.",
            "Every psalm and canticle now begins with an upright verse, then italic, then upright, and its Glória Patri carries the alternation on.",
        ]),
        Release(name: "1.6", notes: [
            "Reminders to pray the hours, under Notifications in Settings: one for each hour and one for the Martyrology, each with its own time. All are off until you turn one on, and only then does the app ask to send notifications.",
            "A reminder says only the hour's name, Ad Vesperas or Martyrologium, and a tap opens that hour on that day.",
            "They work in every build, the sideloaded one included, and need no connection.",
            "Settings is tidier: Notifications and the app icon sit on their own, without headings, and the description under Menus is gone.",
        ]),
        Release(name: "1.5", notes: [
            "Widgets on the Home Screen: the day, with its colour, class and name, and the hour for the time of day with its antiphon (the Benedictus at Lauds, the Magnificat at Vespers, the Nunc dimittis at Compline). Where an hour has no antiphon, the day's title stands in its place.",
            "On the Lock Screen: the day's name and class, the hour, or the Breviarium B in a ring.",
            "The widgets follow your Ritus, Officium, Psalterium, Theme and Font, and a tap opens that hour on that day. They come with the App Store and TestFlight build.",
        ]),
        Release(name: "1.4", notes: [
            "The iPad, natively: in landscape the hour lies open like a book, two pages at a time, the page curl turning a leaf about the spine. With English on, the Latin is on the left page and the English on the right, level line by line. In portrait, one page, as on the iPhone.",
            "The Kalendarium, in place of Jump to date: the year a day to a row, each with its class, its name and its colour, from the same calendar the hours use. Tap a day to open it. It opens from the new calendar button, the date line or the footer's date.",
            "Menus, under Appearance: Standard (the new default) draws the gear, the hour picker, the calendar and the day arrows in the theme's rubric colour; Prayer keeps the earlier quiet grey; Hidden leaves only the prayer and the page number, and a tap on the number or the top of the page brings the menus back.",
            "At Prime, Terce, Sext, None and Compline, the chapter, short responsory and versicle are each a section of their own, as at Lauds and Vespers.",
            "At Compline, Noctem quiétam is set in italic as a response, and so is the Amen after Misereátur and Indulgéntiam.",
            "The Glória Patri after Deus in adiutórium keeps its upright and italic halves: Glória Patri upright, Sicut erat and the Allelúia in italic.",
            "A little space before every Orémus.",
        ]),
        Release(name: "1.3", notes: [
            "Two more fonts, under Font: Gentium Book Plus, a second serif, and Source Sans 3, a second sans serif.",
            "SF Pro sets antiphons and headings in bold, as the other fonts do.",
            "Settings are regrouped: Sacerdos, Rubricæ, English and Psalterium together, and text size, theme and font under Appearance.",
            "On a light theme, a white day's dot in Jump to date has a fine gold edge.",
            "IBM Plex Mono and Gentium Book Plus keep Hoefler Text's line spacing more closely.",
            "Runs on any version of iOS 26, not only 26.5 and later.",
        ]),
        Release(name: "1.2", notes: [
            "Eight colour themes, chosen in Settings, under Theme: Nox (the black page, still the default), Media nox, Carbo, Lux, Sepia, Vellum, Silva and Rosa. Light themes make the whole app light.",
            "Four fonts, under Font: Hoefler Text (the default), SF Pro, IBM Plex Mono and Comic Neue, each sized to read like Hoefler Text.",
            "Both are chosen from a gallery like the app icon's, each tile showing Easter Sunday's Magnificat antiphon and the canticle's opening as the office sets them.",
            "The page curl is now the default page turn; the slide is still a choice.",
            "Jump to date's colour dots have no outline, and a black day's dot is black on a light theme.",
            "Three new app icons, Northumberland Simple (the new default), Northumberland and Northumberland Inverted; the first default icon is now called Walters.",
        ]),
        Release(name: "1.1", notes: [
            "Ambrosian Compline as prayed: the Pater noster and Ave Maria written out in full, and the whole Pater noster where it is said secretly, as the Credo is.",
            "The Gloria Patri after each psalm keeps the psalm's alternation of upright and italic verses, and Salva nos, Domine, vigilantes is one antiphon.",
            "The rubrics the app carries out for you (the festal form, which Marian antiphon is said when) are no longer shown.",
            "The signs of the cross the Roman Compline has on the texts the two share: Converte nos, Deus in adiutorium, Nunc dimittis, Indulgentiam and Adiutorium nostrum.",
            "Each prayer is its own paragraph, spaced as in the Roman hours.",
        ]),
        Release(name: "1.0", notes: [
            "Ambrosian Compline (Completorium Ambrosianum, 1957): choose Ambrosianus in Settings, under Ritus. It follows the Ambrosian calendar and its four seasons, with its festal and ferial forms and the Marian antiphon of the season, in Latin.",
            "With English on, everything but the Matins lessons is shown side by side, so a response no longer sits under its own translation twice.",
            "More directions are red rubrics: (fit reverentia) and (bow head) in the psalms, the Te Deum's English directions, and the genuflection lines in hymns such as Ave maris stella and Pange lingua, and (hic genuflectitur) in the Dominican Prima's Gospel.",
            "The Ambrosian calendar names every Sunday and day of the season, moves a saint off a Sunday as its rubrics say, and shows its colours in Jump to date.",
            "Two more app icons: ChurchofAmbrose and Weissenau.",
        ]),
        Release(name: "Beta 5", notes: [
            "The Dominican office (Ordo Prædicatorum, 1962): choose Dominicanus in Settings, under Ritus, with the office of the day, the Little Office or the Office of the Dead.",
            "Every hour follows the Order's calendar and books as Divinum Officium has them, checked against it for every day from 2025 to 2040; where its data is in error, the app shows the corrected text.",
            "The English is the Order's own where it exists, else the Roman English of the same text; a Roman text whose Dominican Latin differs carries a small grey note.",
            "Prime reads the Rule of St Augustine, or the day's Gospel on feasts.",
        ]),
        Release(name: "Beta 4", notes: [
            "The Little Office of Our Lady, all eight hours, in its forms for Advent, Christmastide, Septuagesima to Easter and the rest of the year.",
            "The Office of the Dead: Matins, Lauds and Vespers.",
            "Choose the office in Settings, under Ritus, Romanus: the office of the day, the Little Office or the Office of the Dead. The hour picker lists that office's own hours.",
            "The Martyrology, an hour of its own after Prime in the day's office: the next day's entry, as read at Prime on the eve, in Latin.",
            "Jump to date shows a small dot of each day's liturgical colour.",
            "Directions such as (Fit reverentia) in the Te Deum are red rubrics, hidden with the rubrics.",
        ]),
        Release(name: "Beta 3", notes: [
            "Matins: the invitatory, the hymn, the nocturns with their lessons and responsories, and the Te Deum, as the 1960 rubrics order them.",
            "Ad Matutinum is first in the hour picker, and the app opens on it between midnight and five in the morning.",
            "Matins is checked against Divinum Officium for every day from 2025 to 2040, like the other hours.",
            "A new app icon: an illuminated B.",
        ]),
        Release(name: "Beta 2", notes: [
            "The day hours: Lauds, Prime, Terce, Sext, None and Compline, alongside Vespers.",
            "The app opens on the hour for the time of day; tap the hour's name at the top to switch hours.",
            "Every hour is checked against Divinum Officium for every day from 2025 to 2040, in both psalters and with the English.",
            "Chapters and short lessons show their Scripture reference above the text, like a psalm's number.",
            "Responses such as Deo grátias are set as indented italic lines, with no V. and R. marks.",
            "The Marian antiphon at Compline reads as one stanza.",
            "The last page always reaches the end of the hour, and a heading or reference is never left alone at the foot of a page.",
        ]),
        Release(name: "Beta 1", notes: [
            "The Vulgate psalter, now the default, with the Pius XII psalter as an option (Psalterium).",
            "The parallel English translation: Latin and English side by side, with the chapter and collect stacked in portrait.",
            "Hymns set in stanzas, and the table of contents jumps to the chosen section.",
        ]),
        Release(name: "Alpha", notes: [
            "Roman Vespers under the 1960 rubrics, computed for any date, fully offline.",
            "Book-like pages with a slide or page-curl turn, or a continuous vertical scroll.",
            "Settings for the priest's form, rubrics, text size and the reading mode.",
        ]),
    ]

    var body: some View {
        List {
            ForEach(Self.releases) { release in
                Section(release.name) {
                    ForEach(release.notes, id: \.self) { note in
                        Text(note)
                            .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("Release notes")
    }
}

#Preview {
    NavigationStack {
        ReleaseNotesView()
    }
    .preferredColorScheme(.dark)
}
