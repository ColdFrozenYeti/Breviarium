import XCTest

/// The shared helpers of the UI tests. The tests themselves are in five classes, by
/// area, so App CI can run them on cloned simulators in parallel (B5-M0: as one class
/// they ran one after another for about 32 minutes).
// On the main actor (1.7): the iOS 27 SDK marks XCTest's UI calls as main-actor only, and
// every UI test class descends from this one, so they all run there (about 1,900 warnings
// before).
@MainActor
class BreviariumUITestCase: XCTestCase {
    /// Scrolls the Settings form until `element` is loaded: its lower rows (text size,
    /// About) exist only once scrolled into view, and the form outgrew the screen when
    /// Psalterium was added.
    func scrollSettings(to element: XCUIElement, in app: XCUIApplication) {
        var swipes = 0
        while !element.exists, swipes < 5 {
            app.collectionViews.firstMatch.swipeUp()
            swipes += 1
        }
    }
    /// Launches on a fixed date with an explicit reading mode and the default text size,
    /// passed through the `UserDefaults` argument domain (`-key value`) so no test inherits
    /// another's Settings choice from the same simulator (a snapshot once came out at XXL
    /// because an earlier test had chosen it). A test can still change the text size
    /// through Settings; the choice holds for that launch.
    @discardableResult
    func launchApp(
        date: String, readingMode: String = "horizontal", pageTurn: String = "slide", textSize: String = "standard",
        section: String? = nil, english: Bool = false, psalter: String = "vulgate", hour: String = "Vespera",
        officium: String = "diei", rubrics: Bool = true, rite: String = "romanus", expectedTitle: String? = nil,
        priest: Bool? = nil, theme: String = "classicDark", font: String = "serif", menus: String = "standard",
        reminders: String = "{}", editio: String = "1962", votiveDay: String = BreviariumUITestCase.dayKey(),
        hymniAntiqui: Bool = false, environment: [String: String] = [:]
    ) -> XCUIApplication {
        // Every launch starts in portrait: a failed step ends a test at once, so a rotation
        // undone at the end of a test could leak into the next ones (it did, B1-M5: a
        // landscape capture failed and every later Settings tap missed).
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["BREVIARIUM_SNAPSHOT_DATE"] = date
        if let section { app.launchEnvironment["BREVIARIUM_SNAPSHOT_SECTION"] = section }
        // Pinned, as the app otherwise opens the hour for the time of day (Beta 2).
        app.launchEnvironment["BREVIARIUM_SNAPSHOT_HOUR"] = hour
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launchArguments += [
            "-settings.readingMode", readingMode, "-settings.pageTurn", pageTurn, "-settings.textSize", textSize,
            "-settings.showEnglish", english ? "YES" : "NO", "-settings.psalter", psalter,
            "-settings.officium", officium, "-settings.showRubrics", rubrics ? "YES" : "NO",
            "-settings.rite", rite, "-settings.theme", theme, "-settings.font", font, "-settings.menus", menus,
            // The reminders (1.6), all off unless a test says otherwise.
            "-settings.reminders", reminders,
            // The edition of the Roman office (2.0 Beta 1), 1962 unless a test says otherwise.
            "-settings.editio", editio,
            // The day a votive office was chosen on (2.1), today unless a test says otherwise.
            "-settings.votiveDay", votiveDay,
            // The older hymns (2.1), off unless a test says otherwise.
            "-settings.hymniAntiqui", hymniAntiqui ? "YES" : "NO",
        ]
        if let priest { app.launchArguments += ["-settings.priestPresent", priest ? "YES" : "NO"] }
        app.launch()
        // The hour title is the hour picker's button (1.4); under *Menus: Hidden* only the
        // page number is left.
        if menus == "hidden" {
            XCTAssertTrue(app.staticTexts["pageNumber"].waitForExistence(timeout: 5))
        } else {
            XCTAssertTrue(app.buttons[expectedTitle ?? Self.titles[hour] ?? "Ad Vesperas"].waitForExistence(timeout: 5))
        }
        return app
    }
    /// A day of the simulator's own clock, as `SettingsStore.dayKey` writes it.
    static func dayKey(daysAgo: Int = 0) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }
    func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "label == %@", label)
        return XCTWaiter().wait(for: [expectation(for: predicate, evaluatedWith: element)], timeout: timeout) == .completed
    }
    /// The footer's "Page N of M", parsed.
    func pageCounter(_ app: XCUIApplication) -> (page: Int, count: Int)? {
        let parts = app.staticTexts["pageCounter"].label.split(separator: " ")
        guard parts.count == 4, let page = Int(parts[1]), let count = Int(parts[3]) else { return nil }
        return (page, count)
    }
    /// Captures a full walkthrough of Vespers for a given date, turning page after page
    /// (horizontal mode, the default) or scrolling screen after screen (vertical), and
    /// screenshotting each, stopping once a turn produces the exact same screenshot as the
    /// last one -- i.e. the end of the office has been reached.
    func captureWholeScroll(dateString: String, namePrefix: String, readingMode: String = "horizontal") {
        let app = launchApp(date: dateString, readingMode: readingMode)

        var previousImageData: Data?
        let maxScreens = 40
        for index in 1...maxScreens {
            // Let the turn's own animation settle before capturing.
            Thread.sleep(forTimeInterval: 0.4)
            let screenshot = app.screenshot()
            let imageData = screenshot.pngRepresentation
            if let previousImageData, previousImageData == imageData {
                break
            }
            previousImageData = imageData

            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = "\(namePrefix)-screen-\(index)"
            attachment.lifetime = .keepAlways
            add(attachment)

            if readingMode == "vertical" { app.swipeUp() } else { app.swipeLeft() }
        }
    }
    /// Sets text size via the real Settings UI (not a launch-environment shortcut) --
    /// `sizeLabel` is one of the segmented control's own visible labels ("M", "XXL").
    /// Explicit every time rather than relying on whatever's already selected: the
    /// setting persists in UserDefaults across app launches on the same simulator, so a
    /// later test in the same CI run could otherwise inherit an earlier test's choice.
    func setTextSize(_ sizeLabel: String, in app: XCUIApplication) {
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        scrollSettings(to: app.buttons[sizeLabel], in: app)
        app.buttons[sizeLabel].tap()
        app.buttons["Done"].tap()
    }
    /// `CLAUDE.md`'s own snapshot matrix. "Page 1" is the first page and "a psalmody
    /// page" the second, in the default horizontal reading mode. One fresh launch per
    /// text size, so each starts on page 1. English off by default; the English-on
    /// captures are `captureEnglishMatrix`'s (Beta 1, B1-M5).
    func captureSnapshotMatrix(
        dateString: String, namePrefix: String, sizeLabel: String, sizeName: String, english: Bool = false,
        psalter: String = "vulgate", landscape: Bool = false
    ) {
        let app = launchApp(date: dateString, english: english, psalter: psalter)
        // The text size is set in portrait, where Settings has room; then the phone turns.
        setTextSize(sizeLabel, in: app)
        if landscape { XCUIDevice.shared.orientation = .landscapeLeft }
        Thread.sleep(forTimeInterval: landscape ? 1.0 : 0.4)

        // In landscape the screen's own capture came back in the portrait buffer, cropped
        // (B1-M5); the window's capture follows the app's orientation.
        func capture() -> XCUIScreenshot { landscape ? app.windows.firstMatch.screenshot() : app.screenshot() }
        let page1 = XCTAttachment(screenshot: capture())
        page1.name = "\(namePrefix)-\(sizeName)-page1"
        page1.lifetime = .keepAlways
        add(page1)

        app.swipeLeft()
        Thread.sleep(forTimeInterval: 0.4)
        let psalmodyPage = XCTAttachment(screenshot: capture())
        psalmodyPage.name = "\(namePrefix)-\(sizeName)-psalmody"
        psalmodyPage.lifetime = .keepAlways
        add(psalmodyPage)
    }
    /// `CLAUDE.md`'s matrix with English on: each day in portrait at both sizes, plus
    /// landscape at the default size, and the ferial day in the Pius XII psalter too
    /// (its psalms are paired whole, `docs/psalters-and-english.md`).
    func captureEnglishMatrix(dateString: String, namePrefix: String) {
        captureSnapshotMatrix(dateString: dateString, namePrefix: "\(namePrefix)-en", sizeLabel: "M", sizeName: "default", english: true)
        captureSnapshotMatrix(dateString: dateString, namePrefix: "\(namePrefix)-en", sizeLabel: "XXL", sizeName: "largest", english: true)
        captureSnapshotMatrix(
            dateString: dateString, namePrefix: "\(namePrefix)-en-landscape", sizeLabel: "M", sizeName: "default", english: true, landscape: true
        )
    }
    static let titles = [
        "Matutinum": "Ad Matutinum", "Laudes": "Ad Laudes", "Prima": "Ad Primam", "Tertia": "Ad Tertiam", "Sexta": "Ad Sextam", "Nona": "Ad Nonam",
        "Vespera": "Ad Vesperas", "Completorium": "Ad Completorium", "martyrologium": "Martyrologium",
    ]
    func captureChapterAndLastPage(date: String, hour: String, english: Bool, name: String) {
        let chapterSection = hour == "Completorium" ? "lectioBrevis" : hour == "Matutinum" ? "teDeum" : "capitulum"
        var app = launchApp(date: date, section: chapterSection, english: english, hour: hour)
        Thread.sleep(forTimeInterval: 0.6)
        let chapter = XCTAttachment(screenshot: app.screenshot())
        chapter.name = "\(name)-chapter"
        chapter.lifetime = .keepAlways
        add(chapter)
        app.terminate()

        app = launchApp(date: date, english: english, hour: hour)
        Thread.sleep(forTimeInterval: 0.4)
        var swipes = 0
        while let counter = pageCounter(app), counter.page < counter.count, swipes < 40 {
            app.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
            swipes += 1
        }
        let last = XCTAttachment(screenshot: app.screenshot())
        last.name = "\(name)-last"
        last.lifetime = .keepAlways
        add(last)
        app.terminate()
    }
    func captureTwoPages(date: String, hour: String, name: String) {
        let app = launchApp(date: date, hour: hour)
        Thread.sleep(forTimeInterval: 0.4)
        let page1 = XCTAttachment(screenshot: app.screenshot())
        page1.name = "\(name)-page1"
        page1.lifetime = .keepAlways
        add(page1)
        app.swipeLeft()
        Thread.sleep(forTimeInterval: 0.4)
        let page2 = XCTAttachment(screenshot: app.screenshot())
        page2.name = "\(name)-page2"
        page2.lifetime = .keepAlways
        add(page2)
        app.terminate()
    }
    func capture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

/// Launch, Vespers page by page, Settings, date navigation and About.
final class LaunchAndNavigationUITests: BreviariumUITestCase {
    func testAppLaunches() {
        // Pinned rather than "today", so a CI run's date never changes what is tested.
        let app = launchApp(date: "2026-09-16")
        XCTAssertTrue(app.textViews["officeText"].firstMatch.waitForExistence(timeout: 5))
    }
    /// Captures the Vespers screen for 16 September 2026 -- the martyrs'-feast date this
    /// session's oracle tests already verify in full (`docs/PLAN.md`), and the exact
    /// date `CLAUDE.md`'s visual spec gives worked title-block text for. English off,
    /// default text size, portrait -- the first snapshot in `CLAUDE.md`'s matrix; the
    /// rest (commemoration day, I class feast, Holy Week day; English on; landscape;
    /// largest text size) land once this one is confirmed against
    /// `design/reference/Format.png`.
    func testVespersSnapshot16September2026() {
        let app = launchApp(date: "2026-09-16")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "vespers-2026-09-16-latin-off-portrait-default"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    func testVespersAllPages19November2026() {
        captureWholeScroll(dateString: "2026-11-19", namePrefix: "vespers-2026-11-19")
    }
    /// Requested test date: 14 August 2028 -- the Vigil of the Assumption.
    func testVespersAllPages14August2028() {
        captureWholeScroll(dateString: "2028-08-14", namePrefix: "vespers-2028-08-14")
    }
    /// 24 February 2026 -- S. Matthiae Apostoli commemorating the Lenten feria at
    /// Vespers. A full walkthrough to see `assembleCommemorations`'s own rendered
    /// output directly in the real app UI, not just via the oracle-fixture unit test
    /// it was built and verified against.
    func testVespersAllPages24February2026() {
        captureWholeScroll(dateString: "2026-02-24", namePrefix: "vespers-2026-02-24")
    }
    // A handful of otherwise-unremarkable, arbitrarily-chosen dates (not edge cases --
    // those already have their own named tests and fixtures) spread across different
    // years and seasons, for a final visual spot-check of ordinary-looking days
    // alongside `OracleTests`' own full-range structural sweep, before moving past this
    // milestone's aesthetic pass.
    func testVespersAllPagesRandomSample1() {
        captureWholeScroll(dateString: "2027-04-09", namePrefix: "vespers-2027-04-09")
    }
    func testVespersAllPagesRandomSample2() {
        captureWholeScroll(dateString: "2032-10-22", namePrefix: "vespers-2032-10-22")
    }
    func testVespersAllPagesRandomSample3() {
        captureWholeScroll(dateString: "2038-07-05", namePrefix: "vespers-2038-07-05")
    }
    /// Confirms the Settings sheet actually opens from the gear icon and shows every
    /// `CLAUDE.md`-required toggle -- M5's own Settings screen.
    func testSettingsSheetOpensAndShowsEveryToggle() {
        let app = launchApp(date: "2026-09-16")

        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Romanus"].exists)
        XCTAssertTrue(app.staticTexts["Ambrosianus"].exists)
        XCTAssertTrue(app.staticTexts["Dominicanus"].exists)
        XCTAssertTrue(app.switches["Sacerdos vel diaconus adest"].exists)
        XCTAssertTrue(app.switches["hymniAntiquiToggle"].exists)
        XCTAssertTrue(app.switches["Rubricæ"].exists)
        XCTAssertTrue(app.switches["English translation"].exists)
        XCTAssertTrue(app.buttons["psalterPicker"].exists || app.otherElements["psalterPicker"].exists || app.staticTexts["Psalterium"].exists)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "settings-screen"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Release notes, beside About at the foot of the list.
        let releaseNotes = app.buttons["Release notes"]
        scrollSettings(to: releaseNotes, in: app)
        XCTAssertTrue(releaseNotes.waitForExistence(timeout: 5))
        releaseNotes.tap()
        XCTAssertTrue(app.navigationBars["Release notes"].waitForExistence(timeout: 5))
        // The newest release heads the list.
        XCTAssertTrue(app.staticTexts["2.1"].waitForExistence(timeout: 5))
        let notes = XCTAttachment(screenshot: app.screenshot())
        notes.name = "settings-release-notes"
        notes.lifetime = .keepAlways
        add(notes)
    }
    /// Keep screen awake (1.7): under *Reading*, off by default, and remembered across a
    /// relaunch. The idle timer itself can't be seen in the simulator; the phone checks
    /// that the screen stays lit. Turned off again at the end, so no later test inherits it.
    func testKeepScreenAwake() {
        func openSettings(_ app: XCUIApplication) -> XCUIElement {
            app.buttons["settingsButton"].tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
            let toggle = app.switches["keepScreenAwakeToggle"]
            scrollSettings(to: toggle, in: app)
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            return toggle
        }
        func isOn(_ toggle: XCUIElement) -> Bool { (toggle.value as? String) == "1" }
        func flip(_ toggle: XCUIElement) {
            let before = isOn(toggle)
            toggle.tap()
            Thread.sleep(forTimeInterval: 0.5)
            if isOn(toggle) == before { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap() }
        }

        let app = launchApp(date: "2026-09-16")
        var toggle = openSettings(app)
        XCTAssertEqual(toggle.label, "Keep screen awake")
        XCTAssertFalse(isOn(toggle), "Keep screen awake is off by default")
        flip(toggle)
        XCTAssertTrue(isOn(toggle))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "settings-keep-screen-awake-on"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()

        let again = launchApp(date: "2026-09-16")
        toggle = openSettings(again)
        XCTAssertTrue(isOn(toggle), "the choice is remembered")
        flip(toggle)
        XCTAssertFalse(isOn(toggle))
        again.terminate()
    }

    /// Beta 3's icon on the simulator's Home Screen: the app is installed and launched
    /// once, then the Home button shows SpringBoard. A freshly installed app lands on the
    /// last Home Screen page, so the capture swipes left until it shows.
    func testHomeScreenIcon() {
        _ = launchApp(date: "2026-09-16")
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // The app switcher can still hold an icon of the same name just after Home, which
        // made `icon.frame` fail on two matches (CI, 21 October 2026): look only among the
        // Home Screen's icons, and take the first.
        let homeScreen = springboard.otherElements["Home screen icons"]
        let icon = (homeScreen.exists ? homeScreen.icons : springboard.icons).matching(identifier: "Breviarium").firstMatch
        // Whether the icon's centre is on the screen, from its frame: `isHittable` can
        // fail the test outright on an icon whose page is still sliding in ("Activation
        // point invalid", seen on CI on 10 October 2026) instead of answering false.
        func onScreen() -> Bool {
            guard icon.exists else { return false }
            let frame = icon.frame
            return !frame.isEmpty && springboard.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
        }
        for _ in 0..<4 where !onScreen() {
            springboard.swipeLeft()
            Thread.sleep(forTimeInterval: 0.5)
        }
        let attachment = XCTAttachment(screenshot: springboard.screenshot())
        attachment.name = "home-screen-icon"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    /// M6's own manual checklist names "previous/next day" -- confirms the nav header's
    /// chevrons actually move the displayed date, checking the footer's short date.
    func testPreviousAndNextDayNavigationChangeTheDate() {
        let app = launchApp(date: "2026-09-16")
        let date = app.buttons["jumpToDateButton"]
        XCTAssertTrue(waitForLabel(date, "16-Sep-26"))

        app.buttons["nextDayButton"].tap()
        XCTAssertTrue(waitForLabel(date, "17-Sep-26"))

        app.buttons["previousDayButton"].tap()
        app.buttons["previousDayButton"].tap()
        XCTAssertTrue(waitForLabel(date, "15-Sep-26"))
    }
    /// The footer date and the calendar button open the Kalendarium (1.4, which
    /// replaced *Jump to date*).
    func testFooterDateAndCalendarButtonOpenKalendarium() {
        let app = launchApp(date: "2026-09-16")
        app.buttons["jumpToDateButton"].tap()
        XCTAssertTrue(app.navigationBars["Kalendarium"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        app.buttons["calendarButton"].tap()
        XCTAssertTrue(app.navigationBars["Kalendarium"].waitForExistence(timeout: 5))
    }
    /// The date line on page 1 is an in-text link to the same sheet. Skipped, not failed,
    /// if the system doesn't expose UITextView links to UI tests.
    func testPageOneDateLineLinkOpensJumpToDate() throws {
        let app = launchApp(date: "2026-09-16")
        let dateLink = app.links["Dies 16 septembris 2026"]
        try XCTSkipUnless(dateLink.waitForExistence(timeout: 5), "UITextView link not exposed to accessibility")
        dateLink.tap()
        XCTAssertTrue(app.navigationBars["Kalendarium"].waitForExistence(timeout: 5))
    }
    /// Book-style pagination: several pages at the default size, the counter advancing on
    /// a swipe, and more pages at the largest text size (the text re-flows; nothing is
    /// cut off, it moves to later pages).
    func testHorizontalPagesFlowAndCountUp() {
        let app = launchApp(date: "2026-09-16")
        Thread.sleep(forTimeInterval: 0.5)
        guard let first = pageCounter(app) else { return XCTFail("no page counter: \(app.staticTexts["pageCounter"].label)") }
        XCTAssertEqual(first.page, 1)
        XCTAssertGreaterThan(first.count, 3)

        app.swipeLeft()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(pageCounter(app)?.page, 2)

        setTextSize("XXL", in: app)
        Thread.sleep(forTimeInterval: 0.5)
        let largest = pageCounter(app)
        XCTAssertGreaterThan(largest?.count ?? 0, first.count)
        setTextSize("M", in: app)
    }
    /// Confirms the About screen (CLAUDE.md: "Include the MIT notice on the About
    /// screen") is reachable from Settings and actually shows the licence text.
    func testAboutScreenShowsTheDivinumOfficiumLicense() {
        let app = launchApp(date: "2026-09-16")

        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        scrollSettings(to: app.staticTexts["About"], in: app)
        app.staticTexts["About"].tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Breviarium"].exists)
        // Beta 6's Ambrosian section sits above the licence, so it may be below the fold.
        let mit = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'MIT License'")).firstMatch
        for _ in 0..<4 where !mit.exists { app.swipeUp() }
        XCTAssertTrue(mit.exists)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "about-screen"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The app icon choice in Settings (added 1 October 2026; a gallery of four since
    /// 6 October, six since 10 October, ten since 1.7). The switch itself raises a system alert outside the app, so the test
    /// checks the row and the gallery of choices only.
    func testAppIconPicker() {
        let app = launchApp(date: "2026-09-16")
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let picker = app.buttons["appIconPicker"]
        scrollSettings(to: picker, in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.isEnabled, "alternate icons should be supported")
        XCTAssertTrue(picker.label.contains("Northumberland Simple"), "the row names the current icon: \(picker.label)")
        picker.tap()
        XCTAssertTrue(app.navigationBars["App icon"].waitForExistence(timeout: 5))
        for (icon, label) in [("standard", "Northumberland Simple"), ("northumberland", "Northumberland"), ("northumberlandInverted", "Northumberland Inverted"), ("walters", "Walters"), ("benedictus", "Benedictus"), ("gutenbergMono", "Gutenberg (mono)"), ("gutenberg", "Gutenberg"), ("churchOfAmbrose", "ChurchofAmbrose"), ("weissenau", "Weissenau"), ("thea", "Thea")] {
            let tile = app.buttons["appIcon-\(icon)"]
            // Ten icons (1.7) are taller than the screen, and the grid is lazy.
            var swipes = 0
            while !tile.exists, swipes < 4 {
                app.swipeUp()
                swipes += 1
            }
            XCTAssertTrue(tile.exists, "missing icon \(icon)")
            XCTAssertEqual(tile.label, label)
        }
        // The end of the gallery, Thea's tile included: the tiles can all be found
        // without scrolling (1.7), so the capture scrolls there itself.
        app.swipeUp()
        app.swipeUp()
        Thread.sleep(forTimeInterval: 0.4)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "app-icon-gallery-end"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.swipeDown()
        app.swipeDown()
        Thread.sleep(forTimeInterval: 0.4)
        let top = XCTAttachment(screenshot: app.screenshot())
        top.name = "app-icon-gallery"
        top.lifetime = .keepAlways
        add(top)
    }
}

/// Vespers' snapshot matrix (`CLAUDE.md`), English off and on, and the reading modes.
final class VespersMatrixUITests: BreviariumUITestCase {
    /// The other two reading modes, for comparison: vertical scroll and the page curl
    /// (captured mid-turn is not reliable, so after the turn completes).
    func testReadingModesSnapshots() {
        let vertical = launchApp(date: "2026-09-16", readingMode: "vertical")
        let verticalTop = XCTAttachment(screenshot: vertical.screenshot())
        verticalTop.name = "mode-vertical-top"
        verticalTop.lifetime = .keepAlways
        add(verticalTop)
        vertical.swipeUp()
        Thread.sleep(forTimeInterval: 0.4)
        let verticalNext = XCTAttachment(screenshot: vertical.screenshot())
        verticalNext.name = "mode-vertical-scrolled"
        verticalNext.lifetime = .keepAlways
        add(verticalNext)
        vertical.terminate()

        let curl = launchApp(date: "2026-09-16", pageTurn: "curl")
        curl.swipeLeft()
        Thread.sleep(forTimeInterval: 0.8)
        let curlPage = XCTAttachment(screenshot: curl.screenshot())
        curlPage.name = "mode-curl-page2"
        curlPage.lifetime = .keepAlways
        add(curlPage)
    }
    /// B1-M0: hymns must show as stanzas (normal pitch within a stanza, a gap between
    /// stanzas), not as evenly spaced single lines. 19 November 2026's hymn, "Fortem virili
    /// pectore", opened at the HYMNUS section, in both reading modes at M and XXL.
    /// Measured with `scripts/measure-snapshot.py --pitch`.
    func testHymnStanzasSnapshots() {
        for readingMode in ["horizontal", "vertical"] {
            for (textSize, sizeName) in [("standard", "default"), ("largest", "largest")] {
                let app = launchApp(date: "2026-11-19", readingMode: readingMode, textSize: textSize, section: "hymnus")
                Thread.sleep(forTimeInterval: 0.6)
                let attachment = XCTAttachment(screenshot: app.screenshot())
                attachment.name = "hymn-\(readingMode)-\(sizeName)"
                attachment.lifetime = .keepAlways
                add(attachment)
                app.terminate()
            }
        }
    }
    func testSnapshotMatrixFerialDay() {
        captureSnapshotMatrix(dateString: "2027-04-09", namePrefix: "matrix-ferial", sizeLabel: "M", sizeName: "default")
        captureSnapshotMatrix(dateString: "2027-04-09", namePrefix: "matrix-ferial", sizeLabel: "XXL", sizeName: "largest")
    }
    /// 24 February 2026: S. Matthiæ Apostoli (II. classis) commemorating the Lenten
    /// feria at Vespers -- the exact date `HourAssembler.assembleCommemorations` was
    /// built and verified against this session.
    func testSnapshotMatrixCommemorationDay() {
        captureSnapshotMatrix(dateString: "2026-02-24", namePrefix: "matrix-commemoration", sizeLabel: "M", sizeName: "default")
        captureSnapshotMatrix(dateString: "2026-02-24", namePrefix: "matrix-commemoration", sizeLabel: "XXL", sizeName: "largest")
    }
    /// 1 November 2026: All Saints, I. classis.
    func testSnapshotMatrixIClassFeast() {
        captureSnapshotMatrix(dateString: "2026-11-01", namePrefix: "matrix-feast", sizeLabel: "M", sizeName: "default")
        captureSnapshotMatrix(dateString: "2026-11-01", namePrefix: "matrix-feast", sizeLabel: "XXL", sizeName: "largest")
    }
    /// 29 March 2026: Palm Sunday (Easter 2026 falls on 5 April).
    func testSnapshotMatrixHolyWeekDay() {
        captureSnapshotMatrix(dateString: "2026-03-29", namePrefix: "matrix-holyweek", sizeLabel: "M", sizeName: "default")
        captureSnapshotMatrix(dateString: "2026-03-29", namePrefix: "matrix-holyweek", sizeLabel: "XXL", sizeName: "largest")
    }
    func testEnglishSnapshotMatrixFerialDay() {
        captureEnglishMatrix(dateString: "2027-04-09", namePrefix: "matrix-ferial")
        captureSnapshotMatrix(
            dateString: "2027-04-09", namePrefix: "matrix-ferial-en-pius12", sizeLabel: "M", sizeName: "default", english: true, psalter: "pius12"
        )
        captureSnapshotMatrix(dateString: "2027-04-09", namePrefix: "matrix-ferial-pius12", sizeLabel: "M", sizeName: "default", psalter: "pius12")
    }
    func testEnglishSnapshotMatrixCommemorationDay() {
        captureEnglishMatrix(dateString: "2026-02-24", namePrefix: "matrix-commemoration")
    }
    func testEnglishSnapshotMatrixIClassFeast() {
        captureEnglishMatrix(dateString: "2026-11-01", namePrefix: "matrix-feast")
    }
    func testEnglishSnapshotMatrixHolyWeekDay() {
        captureEnglishMatrix(dateString: "2026-03-29", namePrefix: "matrix-holyweek")
    }
    /// English on, horizontal and vertical: the pages flow (the counter counts up on a
    /// swipe) and the table of contents jumps to a later page.
    func testEnglishPagesFlowAndTableOfContentsJumps() {
        let app = launchApp(date: "2026-09-16", english: true)
        Thread.sleep(forTimeInterval: 0.5)
        guard let first = pageCounter(app) else { return XCTFail("no page counter") }
        XCTAssertEqual(first.page, 1)
        XCTAssertGreaterThan(first.count, 3)
        app.swipeLeft()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(pageCounter(app)?.page, 2)
        app.terminate()

        let hymn = launchApp(date: "2026-11-19", section: "hymnus", english: true)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertGreaterThan(pageCounter(hymn)?.page ?? 0, 1)
        let attachment = XCTAttachment(screenshot: hymn.screenshot())
        attachment.name = "hymn-en-horizontal-default"
        attachment.lifetime = .keepAlways
        add(attachment)
        hymn.terminate()

        let vertical = launchApp(date: "2026-11-19", readingMode: "vertical", section: "hymnus", english: true)
        Thread.sleep(forTimeInterval: 0.6)
        let verticalShot = XCTAttachment(screenshot: vertical.screenshot())
        verticalShot.name = "hymn-en-vertical-default"
        verticalShot.lifetime = .keepAlways
        add(verticalShot)
    }
}

/// The day hours, Lauds to Compline (Beta 2), and the hour picker.
final class DayHoursUITests: BreviariumUITestCase {
    /// The hour picker opens from the title and switches the hour.
    func testHourPickerSwitchesTheHour() {
        let app = launchApp(date: "2026-09-16")
        app.buttons["hourPickerButton"].tap()
        let lauds = app.buttons["hour-Laudes"]
        XCTAssertTrue(lauds.waitForExistence(timeout: 5))
        let picker = XCTAttachment(screenshot: app.screenshot())
        picker.name = "hour-picker"
        picker.lifetime = .keepAlways
        add(picker)
        lauds.tap()
        XCTAssertTrue(app.buttons["Ad Laudes"].waitForExistence(timeout: 5))
    }
    /// Page 1 and page 2 of every day hour, for a ferial day and a I class feast, plus
    /// Lauds of 16 September 2026 (the title block's commemoration example) and Compline
    /// of Holy Saturday.
    func testDayHoursSnapshots() {
        for (date, name) in [("2027-04-09", "ferial"), ("2026-11-01", "feast")] {
            for hour in ["Laudes", "Prima", "Tertia", "Sexta", "Nona", "Completorium"] {
                captureTwoPages(date: date, hour: hour, name: "hours-\(name)-\(hour)")
            }
        }
        captureTwoPages(date: "2026-09-16", hour: "Laudes", name: "hours-0916-Laudes")
        captureTwoPages(date: "2026-04-04", hour: "Completorium", name: "hours-holysaturday-Completorium")
    }
    /// 1.6.1, from the phone (19 November 2026): at Compline the *Glória Patri* after
    /// *Deus in adiutórium*, which closes the short lesson's section, is upright and the
    /// *Sicut erat* and *Allelúia* italic, as in the other hours' Introductio. Captured
    /// on the page where the psalmody starts, and the page before it.
    func testComplineOpeningGloria() {
        let app = launchApp(date: "2026-11-19", section: "psalmodia", hour: "Completorium")
        Thread.sleep(forTimeInterval: 0.6)
        capture(app, "compline-1119-gloria")
        app.swipeRight()
        Thread.sleep(forTimeInterval: 0.6)
        capture(app, "compline-1119-gloria-previous")
    }
    /// 25 September 2026, as reported from the phone: each little hour's chapter page and
    /// last page (None's end was cut off), Compline's Marian antiphon, and None with
    /// English on.
    func testDayHoursChapterAndLastPages() {
        for hour in ["Prima", "Tertia", "Sexta", "Nona", "Completorium"] {
            captureChapterAndLastPage(date: "2026-09-25", hour: hour, english: false, name: "0925-\(hour)")
        }
        captureChapterAndLastPage(date: "2026-09-25", hour: "Nona", english: true, name: "0925-Nona-en")
    }
}

/// Matins (Beta 3): each nocturn, the *Te Deum* and the last page.
final class MatinsUITests: BreviariumUITestCase {
    /// Matins (Beta 3): page 1 and 2, the first lesson, the second nocturn and the last
    /// page, for a three-lesson feria, a nine-lesson feast and Maundy Thursday; the lesson
    /// page with English on in portrait and landscape; the hour picker's first row.
    func testMatinsSnapshots() {
        for (date, name) in [("2027-04-12", "feria"), ("2026-11-01", "feast"), ("2026-04-02", "holythursday")] {
            captureTwoPages(date: date, hour: "Matutinum", name: "matins-\(name)")
            for section in ["adNocturnum", "nocturnusI", "nocturnusII"] {
                let app = launchApp(date: date, section: section, hour: "Matutinum")
                Thread.sleep(forTimeInterval: 0.6)
                // The section's first page, then the one after (the first lesson).
                for step in 0..<2 {
                    let shot = XCTAttachment(screenshot: app.screenshot())
                    shot.name = "matins-\(name)-\(section)-\(step)"
                    shot.lifetime = .keepAlways
                    add(shot)
                    app.swipeLeft()
                    Thread.sleep(forTimeInterval: 0.4)
                }
                app.terminate()
            }
            captureChapterAndLastPage(date: date, hour: "Matutinum", english: false, name: "matins-\(name)")
        }
        let app = launchApp(date: "2026-11-01", section: "nocturnusII", english: true, hour: "Matutinum")
        Thread.sleep(forTimeInterval: 0.6)
        app.swipeLeft()
        Thread.sleep(forTimeInterval: 0.4)
        let portrait = XCTAttachment(screenshot: app.screenshot())
        portrait.name = "matins-feast-english-portrait"
        portrait.lifetime = .keepAlways
        add(portrait)
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1.0)
        let landscape = XCTAttachment(screenshot: app.screenshot())
        landscape.name = "matins-feast-english-landscape"
        landscape.lifetime = .keepAlways
        add(landscape)
        XCUIDevice.shared.orientation = .portrait
        app.terminate()
    }
}

/// Beta 4: the office setting, the Little Office, the Office of the Dead, the Martyrology, the calendar colours and inline rubrics.
final class VotiveOfficesUITests: BreviariumUITestCase {
    /// Settings -> Romanus chooses the office; the hour picker then lists that office's
    /// hours (decided 2026-09-26). The Martyrology follows Prime, in the day's office only.
    func testOfficiumSettingAndHourPicker() {
        let app = launchApp(date: "2026-09-16", hour: "Laudes")
        app.buttons["hourPickerButton"].tap()
        let prima = app.buttons["hour-Prima"]
        XCTAssertTrue(prima.waitForExistence(timeout: 5))
        let martyrology = app.buttons["hour-martyrologium"]
        XCTAssertTrue(martyrology.exists)
        XCTAssertLessThan(prima.frame.minY, martyrology.frame.minY)
        XCTAssertLessThan(martyrology.frame.minY, app.buttons["hour-Tertia"].frame.minY)
        capture(app, "b4-hour-picker-diei")
        app.buttons["hour-Laudes"].tap()

        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.buttons["ritusRomanus"].tap()
        let dead = app.buttons["officium-defunctorum"]
        XCTAssertTrue(dead.waitForExistence(timeout: 5))
        capture(app, "b4-officium-setting")
        dead.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Done"].tap()

        app.buttons["hourPickerButton"].tap()
        XCTAssertTrue(app.buttons["hour-Matutinum"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["hour-Laudes"].exists)
        XCTAssertTrue(app.buttons["hour-Vespera"].exists)
        XCTAssertFalse(app.buttons["hour-martyrologium"].exists)
        XCTAssertFalse(app.buttons["hour-Tertia"].exists)
        capture(app, "b4-hour-picker-defunctorum")
    }
    /// 2.1: Settings -> Romanus -> *Officium votivum* lists the commons, and the chosen one is
    /// said at once.
    func testOfficiumVotivum() {
        let app = launchApp(date: "2026-09-16", hour: "Laudes")
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.buttons["ritusRomanus"].tap()
        let votive = app.buttons["officium-votivum"]
        XCTAssertTrue(votive.waitForExistence(timeout: 5))
        votive.tap()
        let bishop = app.buttons["officium-martyrPontifex"]
        XCTAssertTrue(bishop.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["officium-dedicatio"].exists)
        bishop.tap()
        Thread.sleep(forTimeInterval: 0.4)
        capture(app, "v21-votivum-list")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(votive.waitForExistence(timeout: 5))
        capture(app, "v21-votivum-row")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Ad Laudes"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        capture(app, "v21-votivum-chosen-Laudes")
        // The Martyrology belongs to the day's office only.
        app.buttons["hourPickerButton"].tap()
        XCTAssertTrue(app.buttons["hour-Prima"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["hour-martyrologium"].exists)
        app.terminate()
    }
    /// A votive office lasts until the end of the day it was chosen on.
    func testOfficiumVotivumEndsWithTheDay() {
        for (daysAgo, expected) in [(0, "Officium votivum"), (1, "Officium diei")] {
            let app = launchApp(date: "2026-09-16", hour: "Laudes", officium: "virgo", votiveDay: Self.dayKey(daysAgo: daysAgo))
            app.buttons["settingsButton"].tap()
            let row = app.buttons["ritusRomanus"]
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertTrue(row.label.contains(expected), "chosen \(daysAgo) days ago: \(row.label)")
            app.terminate()
        }
    }
    /// The votive offices in each edition and rite: a martyr's Vespers, a church's
    /// Dedication on a Sunday of Advent (1954), Our Lady's Lauds with English, and a
    /// Dominican virgin's Matins.
    func testOfficiumVotivumSnapshots() {
        for (officium, date, hour, rite, editio, english) in [
            ("martyrPontifex", "2026-09-16", "Vespera", "romanus", "1962", false),
            ("dedicatio", "2026-12-06", "Laudes", "romanus", "1954", false),
            ("beataMaria", "2026-09-16", "Laudes", "romanus", "1962", true),
            ("virgo", "2026-09-16", "Matutinum", "dominicanus", "1962", false),
        ] {
            let app = launchApp(date: date, english: english, hour: hour, officium: officium, rite: rite, editio: editio)
            for page in 1...2 {
                Thread.sleep(forTimeInterval: 0.4)
                capture(app, "v21-\(officium)-\(hour)-page\(page)")
                app.swipeLeft()
            }
            app.terminate()
        }
    }
    /// The Little Office: page 1 of every hour (16 September 2026), and Lauds in Advent.
    func testLittleOfficeSnapshots() {
        for hour in ["Matutinum", "Laudes", "Prima", "Tertia", "Sexta", "Nona", "Vespera", "Completorium"] {
            let app = launchApp(date: "2026-09-16", hour: hour, officium: "parvumBMV")
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b4-parvum-\(hour)-page1")
            app.terminate()
        }
        captureTwoPages(date: "2026-12-02", hour: "Laudes", name: "b4-parvum-advent-Laudes")
    }
    /// The Office of the Dead: its three hours, and Terce opening Lauds (decided 2026-09-26).
    func testOfficeOfTheDeadSnapshots() {
        for hour in ["Matutinum", "Laudes", "Vespera"] {
            let app = launchApp(date: "2026-09-16", hour: hour, officium: "defunctorum")
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b4-defunctorum-\(hour)-page1")
            app.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b4-defunctorum-\(hour)-page2")
            app.terminate()
        }
        let app = launchApp(date: "2026-09-16", hour: "Tertia", officium: "defunctorum", expectedTitle: "Ad Laudes")
        app.terminate()
    }
    /// The Martyrology: an ordinary day, Easter Sunday, Christmas Eve (its inline rubric,
    /// on and off) and Holy Saturday (omitted).
    func testMartyrologySnapshots() {
        for (date, name) in [("2026-09-16", "ordinary"), ("2026-04-05", "easter"), ("2026-04-04", "holysaturday")] {
            let app = launchApp(date: date, hour: "martyrologium")
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b4-martyrology-\(name)")
            app.terminate()
        }
        for rubrics in [true, false] {
            let app = launchApp(date: "2026-12-24", hour: "martyrologium", rubrics: rubrics)
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b4-martyrology-christmas-page1-rubrics\(rubrics ? "On" : "Off")")
            app.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b4-martyrology-christmas-page2-rubrics\(rubrics ? "On" : "Off")")
            app.terminate()
        }
    }
    /// The Kalendarium (1.4): November 2026 opens on the day shown, framed as today, with
    /// its colour (St Elizabeth white); December's Gaudete rose; the year and Today move
    /// it; a tap opens the day.
    ///
    /// 1.6.1: its first frame is already on the day shown. It used to open at January and
    /// then cut to the day (TestFlight, 14 November 2026), which a capture taken after a
    /// pause never saw: the first capture now comes at once.
    func testKalendarium() {
        let app = launchApp(date: "2026-11-19")
        app.buttons["calendarButton"].tap()
        XCTAssertTrue(app.navigationBars["Kalendarium"].waitForExistence(timeout: 5))
        capture(app, "m14-kalendarium-first-frame")
        let elizabeth = app.buttons["kalendariumDay-11-19"]
        XCTAssertTrue(elizabeth.exists && elizabeth.isHittable, "the first frame should show 19 November")
        let november = app.descendants(matching: .any)["kalendariumMonth-11"]
        XCTAssertTrue(november.exists && november.isHittable, "November's band should be on screen")
        let newYear = app.buttons["kalendariumDay-1-1"]
        XCTAssertFalse(newYear.exists && newYear.isHittable, "January should not be on screen")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(elizabeth.value as? String, "white")
        capture(app, "m14-kalendarium-2026-11")
        let gaudete = app.buttons["kalendariumDay-12-13"]
        for _ in 0..<12 where !(gaudete.exists && gaudete.isHittable) {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertEqual(gaudete.value as? String, "rose")
        capture(app, "m14-kalendarium-2026-12")
        app.buttons["nextYearButton"].tap()
        XCTAssertTrue(waitForLabel(app.staticTexts["kalendariumYear"], "2027"))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(app.buttons["kalendariumDay-1-1"].isHittable, "the year arrows should go to 1 January")
        capture(app, "m14-kalendarium-2027-01")
        app.buttons["kalendariumTodayButton"].tap()
        XCTAssertTrue(waitForLabel(app.staticTexts["kalendariumYear"], "2026"))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(elizabeth.isHittable, "Today should go back to 19 November")
        let martin = app.buttons["kalendariumDay-11-11"]
        XCTAssertTrue(martin.waitForExistence(timeout: 5))
        if !martin.isHittable { app.swipeDown(); Thread.sleep(forTimeInterval: 0.6) }
        martin.tap()
        XCTAssertTrue(waitForLabel(app.buttons["jumpToDateButton"], "11-Nov-26"))
    }
    /// The Te Deum's inline directions, red with rubrics on and gone with them off.
    func testTeDeumInlineRubrics() {
        for rubrics in [true, false] {
            let app = launchApp(date: "2026-11-01", section: "teDeum", hour: "Matutinum", rubrics: rubrics)
            Thread.sleep(forTimeInterval: 0.6)
            capture(app, "b4-tedeum-rubrics\(rubrics ? "On" : "Off")")
            app.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b4-tedeum-rubrics\(rubrics ? "On" : "Off")-page2")
            app.terminate()
        }
    }
}

/// Beta 5: the Dominican rite, chosen in Settings, its hours, its votive offices and the
/// grey note under a borrowed Roman English text.
final class DominicanUITests: BreviariumUITestCase {
    /// Settings -> Dominicanus chooses the rite and its office.
    func testDominicanusSetting() {
        let app = launchApp(date: "2026-10-07", hour: "Laudes")
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        capture(app, "b5-settings")
        app.buttons["ritusDominicanus"].tap()
        let diei = app.buttons["officium-diei"]
        XCTAssertTrue(diei.waitForExistence(timeout: 5))
        capture(app, "b5-officium-setting")
        diei.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Ad Laudes"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.4)
        capture(app, "b5-rosary-Laudes-after-setting")
        app.terminate()
    }
    /// Every hour of the Holy Rosary (7 October 2026), Latin only, page 1 and 2.
    func testDominicanHoursSnapshots() {
        for hour in ["Matutinum", "Laudes", "Prima", "Tertia", "Sexta", "Nona", "Vespera", "Completorium"] {
            let app = launchApp(date: "2026-10-07", hour: hour, rite: "dominicanus")
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b5-rosary-\(hour)-page1")
            app.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b5-rosary-\(hour)-page2")
            app.terminate()
        }
    }
    /// English on: St Dominic (4 August, Dominican English where DO has it), St Thomas
    /// Aquinas (7 March) and a ferial day, with the grey note where the Roman English
    /// stands for a Dominican Latin that differs (the hymn at St Thomas's Lauds).
    func testDominicanEnglishSnapshots() {
        for (date, hour, name) in [
            ("2026-08-04", "Vespera", "dominic-Vespera"), ("2026-03-07", "Laudes", "thomas-Laudes"),
            ("2026-03-07", "Matutinum", "thomas-Matutinum"), ("2026-09-22", "Vespera", "ferial-Vespera"),
        ] {
            let app = launchApp(date: date, english: true, hour: hour, rite: "dominicanus")
            for page in 1...3 {
                Thread.sleep(forTimeInterval: 0.4)
                capture(app, "b5-en-\(name)-page\(page)")
                app.swipeLeft()
            }
            app.terminate()
        }
    }
    /// The Dominican Little Office and Office of the Dead, and the Pius XII psalter.
    func testDominicanVotivesAndPsalter() {
        for (officium, hour) in [("parvumBMV", "Laudes"), ("defunctorum", "Vespera")] {
            let app = launchApp(date: "2026-09-16", hour: hour, officium: officium, rite: "dominicanus")
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b5-\(officium)-\(hour)-page1")
            app.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "b5-\(officium)-\(hour)-page2")
            app.terminate()
        }
        let app = launchApp(date: "2026-09-16", psalter: "pius12", hour: "Vespera", rite: "dominicanus")
        app.swipeLeft()
        Thread.sleep(forTimeInterval: 0.4)
        capture(app, "b5-pius12-Vespera-page2")
        app.terminate()
    }
}

/// 2.1: *Hymni antiqui* (`docs/hymni-antiqui.md`). 1 December 2026, a feria of Advent, whose
/// Vespers hymn is *Creátor alme síderum*, or *Cónditor alme síderum* with the switch on.
final class HymniAntiquiUITests: BreviariumUITestCase {
    /// The page's text, whichever of its text views it is in.
    private func shows(_ app: XCUIApplication, _ text: String) -> Bool {
        let predicate = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", text, text)
        return app.textViews.matching(identifier: "officeText").matching(predicate).firstMatch.waitForExistence(timeout: 5)
    }

    /// The switch redraws the office once Settings closes, and is off under *Dominicanus*,
    /// which always has the older hymns.
    func testSwitchRedrawsTheHymn() {
        let app = launchApp(date: "2026-12-01", section: "hymnus")
        XCTAssertTrue(shows(app, "Creátor alme"), "the revised hymn by default")
        app.buttons["settingsButton"].tap()
        let toggle = app.switches["hymniAntiquiToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(toggle.isEnabled)
        toggle.tap()
        Thread.sleep(forTimeInterval: 0.5)
        // A tap on the row's middle can miss the knob (as in `testKeepScreenAwake`).
        if toggle.value as? String != "1" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap() }
        XCTAssertEqual(toggle.value as? String, "1")
        capture(app, "hymni-antiqui-settings")
        app.buttons["Done"].tap()
        XCTAssertTrue(shows(app, "Cónditor alme"), "the older hymn once Settings closes")
        app.terminate()

        let dominican = launchApp(date: "2026-12-01", rite: "dominicanus")
        dominican.buttons["settingsButton"].tap()
        let disabled = dominican.switches["hymniAntiquiToggle"]
        XCTAssertTrue(disabled.waitForExistence(timeout: 5))
        XCTAssertFalse(disabled.isEnabled)
        capture(dominican, "hymni-antiqui-settings-dominicanus")
        dominican.terminate()
    }

    /// The hymn alone and with English, where the grey line follows the revised hymn's
    /// translation, in both editions.
    func testHymnSnapshots() {
        for editio in ["1962", "1954"] {
            for english in [false, true] {
                let app = launchApp(date: "2026-12-06", section: "hymnus", english: english, editio: editio, hymniAntiqui: true)
                Thread.sleep(forTimeInterval: 0.4)
                capture(app, "hymni-antiqui-\(editio)\(english ? "-en" : "")-Vespera-1")
                app.swipeLeft()
                Thread.sleep(forTimeInterval: 0.4)
                capture(app, "hymni-antiqui-\(editio)\(english ? "-en" : "")-Vespera-2")
                app.terminate()
            }
        }
    }
}

/// 2.0 Beta 1 (M8): the 1954 office, *Editio 1954* under *Ritus Romanus*: the Settings row
/// (and its absence under *Dominicanus*), every hour of 16 September 2026 (Ss. Cornelius
/// and Cyprian, whose 1954 title block differs from 1962's), English on, the Little Office,
/// the Office of the Dead, the Martyrology, the Kalendarium, and one page at the largest
/// text size (open question 2 of `docs/2.0_Beta_1_plan.md`).
final class Edition1954UITests: BreviariumUITestCase {
    func testEditioSetting() {
        let app = launchApp(date: "2026-09-16", hour: "Laudes", editio: "1954")
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let editio = app.buttons["editioPicker"].exists ? app.buttons["editioPicker"] : app.otherElements["editioPicker"]
        XCTAssertTrue(editio.waitForExistence(timeout: 5))
        capture(app, "da1954-settings")
        // Hidden under the Order's rite, which has no 1954 office.
        app.buttons["ritusDominicanus"].tap()
        let diei = app.buttons["officium-diei"]
        XCTAssertTrue(diei.waitForExistence(timeout: 5))
        diei.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertFalse(app.buttons["editioPicker"].exists || app.otherElements["editioPicker"].exists)
        capture(app, "da1954-settings-dominicanus")
        app.terminate()
    }
    /// Changing *Editio* in Settings redraws the office at once (found on the phone,
    /// 14 December 2026: the old edition stayed on screen until another setting changed,
    /// and turning English on brought back the other edition's earlier page). 16 December
    /// 2026: 1962 keeps the Ember Wednesday, 1954 has St Eusebius, a page count apart.
    func testEditioChangeRedrawsOffice() {
        let app = launchApp(date: "2026-12-16", english: true, hour: "Vespera")
        Thread.sleep(forTimeInterval: 0.4)
        guard let first = pageCounter(app) else { return XCTFail("no page counter: \(app.staticTexts["pageCounter"].label)") }
        func choose(_ editio: String) {
            app.buttons["settingsButton"].tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
            let picker = app.buttons["editioPicker"].exists ? app.buttons["editioPicker"] : app.otherElements["editioPicker"]
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            picker.tap()
            let option = app.buttons[editio]
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            option.tap()
            Thread.sleep(forTimeInterval: 0.4)
            app.buttons["Done"].tap()
            XCTAssertTrue(app.buttons["Ad Vesperas"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.6)
        }
        // The office is assembled again once Settings has closed (`OfficeChoice`).
        func pageCount(becomes expected: (Int) -> Bool) -> Int? {
            for _ in 0..<20 {
                if let count = pageCounter(app)?.count, expected(count) { return count }
                Thread.sleep(forTimeInterval: 0.25)
            }
            return pageCounter(app)?.count
        }
        choose("1954")
        let changed = pageCount { $0 != first.count }
        capture(app, "da1954-editio-changed-Vespera")
        XCTAssertNotEqual(changed, first.count, "the office stayed 1962's after choosing 1954")
        choose("1962")
        XCTAssertEqual(pageCount { $0 == first.count }, first.count, "the office stayed 1954's after choosing 1962")
        app.terminate()
    }
    func testHoursSnapshots() {
        for hour in ["Matutinum", "Laudes", "Prima", "Tertia", "Sexta", "Nona", "Vespera", "Completorium"] {
            let app = launchApp(date: "2026-09-16", hour: hour, editio: "1954")
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "da1954-\(hour)-page1")
            app.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "da1954-\(hour)-page2")
            app.terminate()
        }
    }
    func testEnglishAndLargestText() {
        var app = launchApp(date: "2026-09-16", english: true, hour: "Vespera", editio: "1954")
        for page in 1...2 {
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "da1954-en-Vespera-page\(page)")
            app.swipeLeft()
        }
        app.terminate()
        app = launchApp(date: "2026-09-16", textSize: "largest", hour: "Vespera", editio: "1954")
        Thread.sleep(forTimeInterval: 0.4)
        capture(app, "da1954-largest-Vespera-page1")
        app.terminate()
    }
    func testVotivesMartyrologyAndKalendarium() {
        for (officium, hour) in [("parvumBMV", "Laudes"), ("parvumBMV", "Prima"), ("defunctorum", "Vespera")] {
            let app = launchApp(date: "2026-09-16", hour: hour, officium: officium, editio: "1954")
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "da1954-\(officium)-\(hour)-page1")
            app.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "da1954-\(officium)-\(hour)-page2")
            app.terminate()
        }
        var app = launchApp(date: "2026-09-16", hour: "martyrologium", editio: "1954")
        Thread.sleep(forTimeInterval: 0.4)
        capture(app, "da1954-Martyrologium-page1")
        app.terminate()
        app = launchApp(date: "2026-09-16", hour: "Laudes", editio: "1954")
        app.buttons["calendarButton"].tap()
        Thread.sleep(forTimeInterval: 1.0)
        capture(app, "da1954-kalendarium")
        app.terminate()
    }
}

/// Beta 6: Ambrosian Compline (`docs/Beta_6_plan.md` §8, check 6): every page of each
/// form, for the user's check against the source PDFs: the four parts, festal and
/// ferial, priest on and off, the five Marian antiphons and Good Friday.
final class AmbrosianUITests: BreviariumUITestCase {
    /// Settings -> Ambrosianus names its one office.
    func testAmbrosianusSetting() {
        let app = launchApp(date: "2026-06-02", hour: "Completorium")
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.buttons["ritusAmbrosianus"].tap()
        let office = app.buttons["officium-diei"]
        XCTAssertTrue(office.waitForExistence(timeout: 5))
        // The row's text is merged into its button's label.
        XCTAssertTrue(office.label.contains("Completorium Ambrosianum"), office.label)
        XCTAssertFalse(app.buttons["officium-parvumBMV"].exists)
        capture(app, "b6-ambrosianus-setting")
        office.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        capture(app, "b6-settings-ambrosianus")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Ad Completorium"].waitForExistence(timeout: 5))
        app.terminate()
    }

    /// Every page of one form, until a turn shows the same page again.
    private func captureAllPages(date: String, priest: Bool, name: String) {
        let app = launchApp(date: date, hour: "Completorium", rite: "ambrosianus", priest: priest)
        var previous: Data?
        for page in 1...30 {
            Thread.sleep(forTimeInterval: 0.4)
            let shot = app.screenshot()
            if shot.pngRepresentation == previous { break }
            previous = shot.pngRepresentation
            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = "b6-\(name)-page\(page)"
            attachment.lifetime = .keepAlways
            add(attachment)
            app.swipeLeft()
        }
        app.terminate()
    }

    func testAmbrosianComplineForms() {
        captureAllPages(date: "2026-06-02", priest: true, name: "aestiva2-ferial")      // Inviolata, the preces
        captureAllPages(date: "2026-06-07", priest: true, name: "aestiva2-sunday")      // festal
        captureAllPages(date: "2026-02-24", priest: true, name: "hiemalis2-lent")       // two hymns, Laus tibi, Salve
        captureAllPages(date: "2026-04-03", priest: true, name: "hiemalis2-goodfriday") // no Salve
        captureAllPages(date: "2026-04-07", priest: true, name: "aestiva1-easter")      // Regina caeli, festal
        captureAllPages(date: "2026-01-15", priest: false, name: "hiemalis1-nopriest")  // Alma; Domine, exaudi; one Confiteor
        captureAllPages(date: "2026-11-21", priest: true, name: "hiemalis1-bvm")        // Ave Regina, Our Lady's feast
    }
}

/// 1.2-M1: the eight colour themes (`docs/1.2_plan.md` §3), chosen in Settings, each on a
/// Compline page 1 and its psalmody page at the default and the largest text size; the
/// Settings sheet and the calendar in a light theme.
/// 1.2-M2: a Compline page in each typeface, in *Nox* (`docs/1.2_plan.md` §5).
final class FontUITests: BreviariumUITestCase {
    static let fonts = ["serif", "gentium", "sans", "sourceSans", "typewriter", "comic"]

    func testComplineInEveryFont() {
        for font in Self.fonts {
            for (size, sizeName) in [("standard", "default"), ("largest", "largest")] {
                let app = launchApp(date: "2026-09-16", textSize: size, hour: "Completorium", font: font)
                Thread.sleep(forTimeInterval: 0.4)
                capture(app, "m2-font-\(font)-\(sizeName)-page1")
                app.swipeLeft()
                Thread.sleep(forTimeInterval: 0.4)
                capture(app, "m2-font-\(font)-\(sizeName)-page2")
                app.terminate()
            }
        }
    }

    /// Settings -> Font chooses a typeface, and the office takes it at once; and English
    /// on, side by side, in the two bundled fonts.
    func testFontSettingAndParallelEnglish() {
        let app = launchApp(date: "2026-09-16", hour: "Completorium")
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.swipeUp()
        let picker = app.buttons["fontPicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        let comic = app.buttons["Comic Neue"]
        XCTAssertTrue(comic.waitForExistence(timeout: 5))
        comic.tap()
        Thread.sleep(forTimeInterval: 0.6)
        capture(app, "m3-gallery-font-chosen-comic")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        capture(app, "m2-font-settings-comic")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Ad Completorium"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        capture(app, "m2-font-chosen-comic")
        app.terminate()
        for font in ["typewriter", "comic"] {
            let app = launchApp(date: "2026-09-16", english: true, hour: "Completorium", font: font)
            Thread.sleep(forTimeInterval: 0.4)
            app.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "m2-font-\(font)-en-page2")
            app.terminate()
        }
    }
}

/// 1.2-M3: the Theme and Font galleries, each tile the fixed Easter *Magnificat* sample
/// (`docs/1.2_plan.md` §4) -- the Theme page in the current font, the Font page in the
/// current theme.
final class GalleryUITests: BreviariumUITestCase {
    private func openGallery(_ app: XCUIApplication, _ row: String, title: String) {
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.swipeUp()
        let picker = app.buttons[row]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
    }

    func testGalleries() {
        for (theme, font) in [("classicDark", "serif"), ("light", "comic"), ("sepia", "typewriter")] {
            var app = launchApp(date: "2026-09-16", hour: "Completorium", theme: theme, font: font)
            openGallery(app, "themePicker", title: "Theme")
            XCTAssertTrue(app.buttons["theme-\(theme)"].isSelected)
            capture(app, "m3-gallery-theme-\(theme)-\(font)")
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.6)
            capture(app, "m3-gallery-theme-\(theme)-\(font)-end")
            app.terminate()
            app = launchApp(date: "2026-09-16", hour: "Completorium", theme: theme, font: font)
            openGallery(app, "fontPicker", title: "Font")
            XCTAssertTrue(app.buttons["font-\(font)"].isSelected)
            capture(app, "m3-gallery-font-\(theme)-\(font)")
            app.terminate()
        }
    }
}

final class ThemeUITests: BreviariumUITestCase {
    static let themes = ["classicDark", "midnightBlue", "charcoal", "light", "sepia", "vellum", "forest", "rose"]

    func testComplineInEveryTheme() {
        for theme in Self.themes {
            for (size, sizeName) in [("standard", "default"), ("largest", "largest")] {
                let app = launchApp(date: "2026-09-16", textSize: size, hour: "Completorium", theme: theme)
                Thread.sleep(forTimeInterval: 0.4)
                capture(app, "m1-theme-\(theme)-\(sizeName)-page1")
                app.swipeLeft()
                Thread.sleep(forTimeInterval: 0.4)
                capture(app, "m1-theme-\(theme)-\(sizeName)-page2")
                app.terminate()
            }
        }
    }

    /// Settings -> Theme chooses a theme, and the office takes it at once.
    func testThemeSettingAndLightSheets() {
        let app = launchApp(date: "2026-11-02", hour: "Completorium")
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        // Below the text size, out of view at first.
        app.swipeUp()
        let picker = app.buttons["themePicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        let lux = app.buttons["Lux"]
        XCTAssertTrue(lux.waitForExistence(timeout: 5))
        lux.tap()
        Thread.sleep(forTimeInterval: 0.6)
        capture(app, "m3-gallery-theme-chosen-lux")
        // Back from the gallery to Settings (1.2-M3: the theme is chosen on a page of its own).
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        capture(app, "m1-theme-settings-lux")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Ad Completorium"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        capture(app, "m1-theme-chosen-lux")
        // The Kalendarium's dots, ringed on a light page.
        app.buttons["calendarButton"].tap()
        XCTAssertTrue(app.navigationBars["Kalendarium"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["kalendariumDay-11-2"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 2.0)
        capture(app, "m1-theme-calendar-lux")
        app.buttons["Close"].tap()
        // The hour picker.
        app.buttons["hourPickerButton"].tap()
        Thread.sleep(forTimeInterval: 0.8)
        capture(app, "m1-theme-hours-lux")
        app.terminate()
    }

    /// *Menus* (1.4): Standard in the rubric colour, Prayer in grey, and Hidden with only
    /// the page number, which a tap turns back into the menus until the next page turn.
    func testMenuStyles() {
        for theme in ["classicDark", "light"] {
            for menus in ["standard", "prayer", "hidden"] {
                let app = launchApp(date: "2026-09-16", theme: theme, menus: menus)
                Thread.sleep(forTimeInterval: 0.4)
                capture(app, "m14-menus-\(menus)-\(theme)-page1")
                if menus == "standard" { XCTAssertTrue(app.buttons["calendarButton"].exists) }
                if menus == "prayer" { XCTAssertFalse(app.buttons["calendarButton"].exists) }
                if menus == "hidden" {
                    XCTAssertFalse(app.staticTexts["pageCounter"].exists)
                    XCTAssertEqual(app.staticTexts["pageNumber"].label, "1")
                    app.staticTexts["pageNumber"].tap()
                    XCTAssertTrue(app.staticTexts["pageCounter"].waitForExistence(timeout: 3))
                    capture(app, "m14-menus-hidden-\(theme)-revealed")
                    app.swipeLeft()
                    XCTAssertTrue(app.staticTexts["pageNumber"].waitForExistence(timeout: 3))
                    XCTAssertTrue(waitForLabel(app.staticTexts["pageNumber"], "2"))
                    capture(app, "m14-menus-hidden-\(theme)-page2")
                    // The top strip brings them back too.
                    app.descendants(matching: .any)["showMenusTop"].tap()
                    XCTAssertTrue(app.buttons["settingsButton"].waitForExistence(timeout: 3))
                }
                app.terminate()
            }
        }
    }

    /// English on: the parallel pages in a dark and a light theme.
    func testParallelEnglishInThemes() {
        for theme in ["midnightBlue", "sepia"] {
            let app = launchApp(date: "2026-09-16", english: true, hour: "Completorium", theme: theme)
            Thread.sleep(forTimeInterval: 0.4)
            app.swipeLeft()
            Thread.sleep(forTimeInterval: 0.4)
            capture(app, "m1-theme-\(theme)-en-page2")
            app.terminate()
        }
    }
}
