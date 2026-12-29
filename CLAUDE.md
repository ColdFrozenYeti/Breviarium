# Breviarium — project rules

Breviarium is a personal, native iPhone app for the traditional Divine Office. It is modelled closely on the Universalis app's night mode in layout and behaviour, but it gives the pre-conciliar office instead of the Liturgy of the Hours. It is currently built and used privately by one person and installed by sideloading, but it is planned for public release on the App Store (decided 2026-10-06, replacing "will never be distributed publicly"). Until then the sideloading rules below still apply; *Before the App Store release* lists what that release needs.

Read this file at the start of every session. If a decision here conflicts with a request in chat, ask before proceeding.

## Non-negotiables

- **Fully offline.** The app makes no network calls of any kind: no analytics, no crash reporting, no remote fonts, and no update checks. Do not add network entitlements. Everything, including all texts, ships inside the app bundle.
- **No third-party dependencies** in the app or the engine: Apple frameworks and the Swift standard library only. On Android (decided 2026-12-26), Google's Jetpack libraries and the open-source Swift runtime and Foundation take their place, and nothing else. Build and CI tooling may use whatever is convenient, as long as nothing from it is linked into the app.
- **The app computes the office itself.** There is no precomputed ordo with an expiry date, and any date must work.
- **iPhone, iPad and iPhone Duo** (the Duo from 1.7, decided 2026-11-17: built with the iOS 27 SDK, it fills the open inner screen, `docs/1.7_plan.md`; iPad from 1.4, decided 2026-11-12 after App Review's 4.2 rejection, which was made on an iPad running the iPhone-only app in its compatibility window; `docs/1.4_plan.md`), with a deployment target of **iOS 26.0** (lowered from 26.5 on 2026-10-11, so every iPhone on iOS 26 can install it) and no compatibility with iOS 18 or earlier. The iPad has the same settings as the iPhone and none of its own. Building with a newer SDK (iOS 27 since 1.7) never raises the minimum: every change must still work on iOS 26, and a feature that needs a newer iOS is wrapped in `if #available` and simply absent on older phones (decided 2026-11-17).
  - Use SwiftUI and current Swift concurrency.
  - Avoid UIKit unless SwiftUI genuinely cannot do something, and say so first.
- **Android** (decided 2026-12-26, `docs/android_plan.md`): a native Android app around the same engine, for Android 10 and later. `BreviariumKit` is shared, never ported or forked; the app in `Android/` holds no liturgical logic, declares no `INTERNET` permission, and its text must equal the Linux engine's (`android.yml`). Android builds need no Mac.
- **Themes, not night mode only** (decided 2026-10-10: night mode only was for the alpha, to focus on the content). The current look is the *Nox* theme (*Classic dark*) and stays the default; 1.2 adds seven others with their own text, rubric and background colours, light backgrounds included, named in Latin (`docs/1.2_plan.md`). Every font and colour ships in the app: no installed or external fonts. The Settings rows already in Latin stay Latin; the new *Theme* and *Font* rows are English.
- **No features beyond the brief.** That means:
  - no notifications sent from a server (push), prayer tracking, checkmarks, bookmarks, or sync; the only notifications are the 1.6 reminders, scheduled on the phone itself;
  - no chant, audio, or play button;
  - no Mass propers, Rosary, or Angelus.

  This is a breviary in a phone. The **Kalendarium** (1.4, decided 2026-11-12) is in the brief: a month of days, one row each with the class, the day's name and its colour, opening any day's office. It replaces *Jump to date*, and it adds no calendar logic: every row comes from the engine the hours already use. **Widgets** (1.5, decided 2026-11-14, `docs/1.5_plan.md`) are in the brief too: Home Screen and Lock Screen views of what the app already shows (the day, its colour, the hour for the time of day and its antiphon), opening that hour when tapped. *No explanatory text* holds for them: only liturgical text, the date line, the day's title and the hour's title. **Reminders** (1.6, decided 2026-11-14, `docs/1.6_plan.md`) are in the brief too: optional local notifications, one per hour and one for the Martyrology, at a time the user sets, each saying only the hour's Latin title (*Ad Vesperas*, *Martyrologium*) and opening that hour on the day it is delivered. Every hour is off by default, and nothing asks for permission until one is turned on. No push, no server, no badge, no tracking of what was prayed.
- **No explanatory text in the office.** The only non-liturgical text is section headings, the date line, the day title block, the page footer, and the grey note under an English text that translates another Latin: the Roman English borrowed in the Dominican office, and the revised hymn's English under *Hymni antiqui* (decided 2026-12-26). Rubrics are shown in red when the rubrics toggle is on, including directions inside a text such as *(Fit reverentia)* and *(genuflectitur)* (decided 2026-09-26).
- **No capability a free Apple ID can't sign.** The sideloaded build is signed on Windows with a free Apple ID (see below), so the app must never declare, and no feature may ever need, iCloud, push notifications, App Groups, or associated domains — a personal-team free-tier signature can't cover any of them. If a future feature would need one, stop and flag it before building it rather than building it and finding out at sign time. **The exceptions are the widget extension and its App Group** (1.5, decided 2026-11-14, `docs/1.5_plan.md`): only the TestFlight and App Store build, signed with the paid membership, carries the extension (`com.epavone.breviarium.widget`) and the App Group `group.com.epavone.breviarium`, through which the widgets follow the app's settings; `testflight.yml` signs the archive through its API key so the entitlement survives the export, and checks it is in both signatures. `build-ipa.yml` strips the extension (`PlugIns/`) from the sideloaded `.ipa` and builds it unsigned, so it carries no entitlements: the free Apple ID signs the app alone, as before, and it works the same without widgets. The app stays offline, so nothing else is expected to be needed. **Reminders** (1.6) are local notifications, which need no capability, entitlement or background mode, so the sideloaded build has them too; never add `aps-environment`, `UIBackgroundModes` or the time-sensitive level for them (App CI checks the first two are absent).

## Development environment: there is no Mac

The user does not own a Mac and will not buy one. Design every workflow around that constraint.

- **Local work (Windows or Linux)**
  - `BreviariumKit`, the data tool, and all engine tests must build and run with the open-source Swift toolchain (`swift build`, `swift test`) without Xcode.
  - Divinum Officium runs locally in Docker.
  - Milestones M0–M4 must be fully doable locally.
  - **PowerShell scripts (`.ps1`) must be plain ASCII and parse under Windows PowerShell 5.1**, not just PowerShell 7+. 5.1 reads a script without a BOM using the system codepage, not UTF-8, so a multi-byte character (an em dash, a curly quote, an accented letter) gets mangled into something that breaks tokenization — this has already caused a real "string is missing the terminator" parse failure from a stray em dash. Use `-` instead of `—`/`–`, straight quotes only, and no accented letters, even in comments. Also avoid unescaped apostrophes inside single-quoted strings (`'don''t'` or switch to double quotes) — single quotes have no escape character otherwise. Check with a quick parse: `[System.Management.Automation.Language.Parser]::ParseInput((Get-Content -Raw file.ps1), [ref]$null, [ref]$errors)`.
- **App builds**
  - App builds run on **GitHub Actions macOS runners**, on the `xcode-27` image with Xcode 27.2 (since 1.7; the iOS 27.1 SDK or later is what makes the app native on the iPhone Duo, `docs/1.7_plan.md`). The deployment target stays iOS 26.0. Verify the image and Xcode path rather than assuming. UI tests run on iOS 27.2 simulators: iPhone 17, iPad Air 11" (M4) and iPhone Duo.
  - The workflow builds the app, runs the Kit tests, runs the UI snapshot tests on a simulator, and uploads the rendered PNGs as artifacts.
- **Installing on the iPhone**
  - No Apple Developer Program membership. Installation is by **sideloading with a free Apple ID**, done entirely from Windows — see `docs/install-on-iphone.md` for the tool, one-time setup, and weekly routine.
  - CI produces an **unsigned** device build (`CODE_SIGNING_ALLOWED=NO`), packaged as a plain `.ipa` (`Payload/Breviarium.app`, zipped), and uploads it as a GitHub Actions workflow artifact — nothing in CI ever signs anything, since CI has no Apple account to sign with. `scripts/get-ipa.ps1` fetches the latest one.
  - The actual signing happens on Windows, in the sideloading tool, with the free Apple ID. Free-tier signatures **expire after 7 days** and must be re-signed; `docs/install-on-iphone.md` covers that routine, including whether it needs a cable.
  - The **bundle identifier stays fixed forever** (`com.epavone.breviarium`) so every re-sign reuses the same App ID instead of burning through the free tier's ~10-new-App-IDs-per-week limit.
  - From 1.5 the sideloaded `.ipa` has **no widgets**: `build-ipa.yml` removes the widget extension before packaging, so the free Apple ID signs the app alone, as before.
  - Design the CI pipeline so that adding TestFlight and App Store builds, once the Apple Developer Program is joined, means adding a signing step on top of the existing unsigned build — not restructuring it. The fixed bundle identifier becomes the App Store app's identifier.
- **Before the App Store release** (planned since 2026-10-06, with no date or release number: it comes when the user says so, decided 2026-10-10):
  - ~~Join the paid Apple Developer Program~~ Done 2026-10-11 (99 euros a year); it ends the 7-day re-signing once builds go through TestFlight. `.github/workflows/testflight.yml` (2026-10-11) archives the app (unsigned until 1.5; since 1.5 signed through the same API key with Apple's cloud-managed development certificate, since Xcode refuses an ad-hoc signature for the iOS 26.5 SDK, so the widgets' App Group entitlement is embedded and survives the export; a step checks it), then signs it at export with Apple's cloud-managed distribution certificate and uploads it to App Store Connect, through an App Store Connect API key (Admin role) kept in GitHub secrets (`ASC_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`); build numbers are 100 + the run number. Sideloading (`build-ipa.yml`) stays as it is.
  - **The new name** (decided 2026-12-12): with the release that ships the 1954 office, the App Store name becomes *Breviarium: Traditional Office* (30 characters), covering both editions; the name on the phone stays *Breviarium*, and the description still opens by saying this is the pre-conciliar office, not the current Liturgy of the Hours, now naming 1962 and 1954.
  - **The listing** (decided 2026-10-11): the App Store name is *Breviarium: Divine Office* (*Breviarium 1962: Divine Office* from the next update, decided 2026-10-16); the name on the phone stays *Breviarium* (`CFBundleDisplayName`). The EU Digital Services Act declaration is **non-trader** (a free app with no business behind it).
  - ~~Ask Universalis~~ Done 2026-10-16: Martin Kochanski (Universalis Publishing) replied in writing that he is happy for the app to keep this design, since it publishes a different liturgy and doesn't present itself as Universalis or an alternative to it; his email is the written confirmation. His requests: no Universalis screenshots in public repositories (removed the same day); say plainly, early in the App Store description, that this is the 1962 office and not the current one; keep the icon completely different from Universalis's; each points people looking for the other liturgy to the other app. He also noted that another app called *Breviarium* is on the App Store and suggested putting *1962* in the name: the next update renames the listing *Breviarium 1962: Divine Office* (30 characters, the limit; decided 2026-10-16) and opens the description by saying it is the 1962 office, not the current Liturgy of the Hours. The support page's FAQ points people looking for the current office to Universalis (2026-10-16).
  - ~~Add a licence~~ Done 2026-10-06: **GPL-3.0-or-later** (`LICENSE`, `NOTICE.md`), so every version stays free and open source, with an additional permission (section 7) for app-store distribution as long as the source is offered free under the GPL. Divinum Officium's MIT notice stays on the About screen; new files are GPL unless `NOTICE.md` lists them as third-party.
  - ~~Check the rights of every bundled text~~ Done 2026-10-11: Divinum Officium's Latin and English (MIT), the Douay-Rheims (public domain), and the user's icon designs (all nine made by the user from images on Wikisource): every source image is public domain but the Gutenberg pair's, which is CC BY 2.0 (Biblioteca General Antonio Machado), credited in `NOTICE.md` and on the About screen as that licence requires.
  - Review the design against Apple's App Review Guidelines, in particular copycat apps (4.1): the app is "modelled closely" on Universalis's night mode. **The design stays as it is** (decided 2026-10-11, and agreed by Universalis on 2026-10-16, above). Ask the user before changing the design.
  - ~~Privacy manifest and export compliance~~ Done 2026-10-11: `App/Breviarium/PrivacyInfo.xcprivacy` (no tracking, no data collected, `UserDefaults` for the app's own settings, reason CA92.1) and `ITSAppUsesNonExemptEncryption = NO` in `project.yml`; App CI checks both are in the built app. Keep the manifest in step if the app ever uses another required-reason API.
  - ~~Prepare the App Store listing~~ Done 2026-10-11: a privacy label of "no data collected" (the app is fully offline), screenshots (`scripts/promo/compose.py`, from `promo.yml`; 1320x2868, with 1206x2622 copies for the 6.3" slot), the header and search results assets (`scripts/promo/creative.py`), and the privacy policy and support pages App Store Connect requires (`site/`, on GitHub Pages by `.github/workflows/pages.yml` at `breviarium.eduardopavone.eu`, the user's own domain, in the Nox look; written 2026-10-11, contact `epavone06+breviarium@gmail.com`).
  - **Submitted for review** on 2026-10-11: version 1.3, build 103 (iOS 26.0 and later). App Review first asked for more information (Guideline 2.1: a screen recording, the app's purpose, how to use it, external services, regional differences and third-party rights), which the user answered; then, on 2026-10-28, on an iPad Air 11" (M3), it **rejected 1.3 under Guideline 4.2, Minimum Functionality** ("does not provide sufficient content and features to be useful, unique, and app-like"). **1.4 answers it** (`docs/1.4_plan.md`, decided 2026-11-12): visible menus, the Kalendarium and native iPad support. The user resubmits once 1.4 builds. **1.7 is live on the App Store** (confirmed by the user on 2026-12-14; 1.7 is closed, and PR 32 completes 2.0 Beta 1). Now that it is live, the App Store is the normal way to install, TestFlight is for trying a version before release, and sideloading is a fallback; update `docs/install-on-iphone.md` and this file then.
- **Visual iteration without a simulator on hand**
  - Snapshot tests render each key screen at fixed sizes in the iOS simulator on CI.
  - Download the artifacts and measure them against the visual specification below. Report differences concretely (element, measured value, expected value), fix them, and repeat.
- **Never tell the user to "open Xcode"** or to do anything that requires a local Mac. If something truly cannot be done from CI, say so, explain why, and propose the cheapest workaround (e.g. renting a cloud Mac for a day).

## Liturgical scope

- **Roman office:** Breviarium Romanum under the 1960 rubrics (1962 typical edition), using the Universal Calendar only (no national, diocesan, or order propers), with the **Vulgate psalter by default** and the Pius XII (Bea) psalter as an option (decided 2026-09-24).
- **The 1954 Roman office** (2.0 Beta 1, decided 2026-12-12, `docs/2.0_Beta_1_plan.md`): the same office under the *Divino Afflatu* rubrics as they stood before the 1955 simplification, DO's *Divino Afflatu - 1954*, Universal Calendar only, chosen by *Editio* (below). Everything the 1962 office has: every hour, the Little Office, the Office of the Dead, the Martyrology, both psalters and English, checked against DO like the 1962 office. It is the **breviary**, not the 1954 missal: no Mass propers. How DO builds it goes in `docs/rubrics-da1954.md` (M1). The 1962 office must not change: every 1954 branch sits behind the edition, and the 1962 and Dominican audits stay green.
- **Dominican office:** Divinum Officium's *Ordo Prædicatorum - 1962*, released in Beta 5 on 2026-10-03 (decided 2026-09-25). How DO builds it, and every place the app departs from DO (corrected data errors, and texts that need a Dominican breviary), is in `docs/rubrics-op1962.md`.
  - Checked against DO like the Roman office.
  - English: DO's Dominican English where it exists; where it doesn't (DO has none for the Dominican saints), the Roman English for texts that match the Roman ones exactly; for texts that differ a little from the Roman (a saint's name in a collect), the Roman English with a small grey (`#B2B2B2`) line under it, *Roman text; the Dominican Latin differs.*; otherwise Latin only (decided 2026-09-27).
  - Beta 5 included the Dominican *Officium* choice (the office of the day, the Little Office, and the Office of the Dead if DO has it for the rite), fixtures for every day 2025–2040 plus 2044, the Pius XII psalter if DO offers it for the rite (otherwise *Psalterium* is fixed to the Vulgate under *Dominicanus*), and the Dominican Martyrology where it differs from the Roman (decided 2026-09-27; `docs/Beta_5_plan.md`). DO offers the Pius XII psalter for the rite, so *Psalterium* works under *Dominicanus* too; DO has no Dominican Martyrology, so *Dominicanus* shows the 1960 Roman one (decision 4).
- **Ambrosian offices (pre-conciliar, 1957 recension):** revised 1 October 2026 after the user's source research (`docs/ambrosian-sources.md`, which governs this work).
  - No complete Ambrosian breviary is available digitally, so the **full Ambrosian office is blocked** until a complete primary source is obtained. Its architecture may be prepared, but no missing content is invented.
  - Beta 6 (decided 2026-10-08, plan `docs/Beta_6_plan.md`): **Ambrosian Compline** alone, from Church of Ambrose's *Ad Completorium Quotidianum* (the 1957 breviary, four seasonal parts) and the *Kalendarium Ambrosianum* with its paschal tables, used with the owners' permission (verbal on 2026-10-09, confirmed in writing on 2026-10-11; credited in `NOTICE.md` and on the About screen). Latin only. The **Ambrosian Office of the Dead** and **Little Office** are deferred to after 1.0.
  - **No Roman fallback**: no Roman text, psalm, psalter or rubric fills an Ambrosian gap unless an Ambrosian source says so; never the modern Ambrosian Liturgy of the Hours.
  - Every Ambrosian text keeps its provenance (edition and page). Divinum Officium can't check them; tests come from the sources page by page, with negative tests that no Roman text slips in.
  - The repository is public: raw Ambrosian sources (scans, PDFs, LaTeX) are **not committed** until their redistribution is confirmed.
  - The engine must let a second rite plug in without rewriting the Roman one.
- **Hours:** all eight eventually, Matutinum to Completorium. The alpha and Beta 1 were **Roman Vespers only**; Beta 2 added the other day hours, Lauds to Compline (`docs/Beta_2_plan.md`), Beta 3 added Matins (`docs/Beta_3_plan.md`), Beta 4 the Little Office of Our Lady, the Office of the Dead and the Martyrology (`docs/Beta_4_plan.md`, released 2026-09-27), Beta 5 the Dominican rite, every hour with its Little Office and Office of the Dead (`docs/Beta_5_plan.md`, released 2026-10-03), and Beta 6 Ambrosian Compline (`docs/Beta_6_plan.md`), released as **1.0** on 2026-10-10. The road to 1.0 is in `docs/roadmap.md` (decided 2026-09-25); the road to 2.0 is in `docs/roadmap-2.0.md` (settled 2026-10-10).
- **The hour picker** lists only the office's own hours (*Ad Matutinum* … *Ad Completorium*), modelled on Universalis's hour picker (`Hours Picker.png`) without its Mass, readings, Angelus and Rosary entries. At launch the app opens the hour for the time of day (decided 2026-09-24): Matins until 05:00, then Lauds, Terce, Sext, None, Vespers and Compline (the schedule is `CanonicalHour.forTimeOfDay` in the Kit since 1.5, shared with the widgets; `ContentView.hourForTimeOfDay` calls it).
- **Beta 4 (decided 2026-09-25, released 2026-09-27):** the Little Office of Our Lady, the Office of the Dead, and the Martyrology (a separate "hour" in the picker, decided 2026-09-24), and a small dot of the day's liturgical colour in the calendar (added 2026-09-26).
- **After 1.0** (`docs/roadmap-2.0.md`, settled 2026-10-10, revised the same day and on 2026-12-12, when the 1954 office became 2.0 Beta 1, ahead of the votive offices): **1.1** is the first bugfix release (Ambrosian Compline as prayed); **1.2** adds a choice of fonts and colour themes (`docs/1.2_plan.md`); the release pass carried over from 1.0 (done by the user on the phone, 2026-10-11) and the Ambrosian checks go on alongside; **the App Store release** comes when the user says so; then, to 2.0, votive offices where the rubrics permit, the Ambrosian Office of the Dead and Little Office, and the full Ambrosian office, with Church of Ambrose's help if they agree (the user will ask them). The Monastic office is a *maybe, later*.

## Settings (Universalis-style toggles)

- **Ritus:** Romanus / Dominicanus / Ambrosianus. *Dominicanus* is selectable since Beta 5, with its own *Officium* choice like *Romanus*; *Ambrosianus* becomes selectable in Beta 6 with one office, *Completorium Ambrosianum* (decided 2026-10-09), never implying the full office (decided 2026-10-01). Under it the hour picker lists only *Ad Completorium*, and *Psalterium* and English are disabled.
- **Editio** (2.0 Beta 1, decided 2026-12-12; Latin, like *Ritus*): under *Romanus* only, *1962* (the default, DO's `Rubrics 1960 - 1960`) or *1954* (DO's `Divino Afflatu - 1954`); hidden under *Dominicanus* (DO has no pre-1955 Dominican office) and *Ambrosianus*. *Officium*, *Psalterium* and English work under both, and the widgets, reminders and Kalendarium follow it as they follow *Ritus*.
- **App icon:** *Northumberland Simple* (the default since 1.2), *Northumberland*, *Northumberland Inverted*, *Walters* (the default before 1.2), *Benedictus*, *Gutenberg (mono)*, *Gutenberg*, *ChurchofAmbrose*, *Weissenau* or *Thea* (1.7, from the *Psalter of Hanuš from Kolovrat*, CC BY-SA 4.0, credited in `NOTICE.md` and on the About screen), chosen from a gallery that shows them all at once (added 2026-10-01, four icons since 2026-10-06, six since 2026-10-10, nine in 1.2, ten in 1.7; `AppIconPicker.swift`, the one UIKit call `setAlternateIconName`). Each icon is an icon set in `Assets.xcassets` listed in `project.yml`, with a small `IconPreview…` image for the gallery.
  - **Officium**, under *Romanus* (Beta 4, decided 2026-09-26): *Officium diei* (the default), *Officium parvum B.M.V.* or *Officium defunctorum*. The hour picker lists only the chosen office's own hours (the Dead: Matins, Lauds, Vespers). The *Martyrologium* row follows *Ad Primam*, in the day's office only: the Little Office and the Office of the Dead don't have it (decided 2026-09-26, after trying Beta 4 on the phone). When the clock's hour isn't in the office, the app opens the nearest earlier hour it has.
- **Menus** (1.4, `docs/1.4_plan.md`; English, like *Theme* and *Font*): *Standard* (the default: the gear, the hour title as a picker with a small chevron, a calendar button and the day arrows, all in the theme's rubric colour), *Prayer* (the look before 1.4: the plain title and grey chrome, no calendar button) or *Hidden* (only the prayer and a bare page number, `3`; page 1 keeps the date line and the day title; tapping the page number or the top strip brings the menus back until the next page turn).
- **Widgets** (1.5, `docs/1.5_plan.md`) follow the app's *Ritus*, *Officium*, *Psalterium*, *Theme* and *Font* (decided 2026-11-14), shared through the App Group (`App/Shared/WidgetSettings.swift`); they have no settings of their own and nothing under *Edit Widget*. An hour without an antiphon shows the day's Latin title instead, and a text takes the largest size that fits, cut off with an ellipsis only at its smallest, never shrunk below it.
- **Notifications** (1.6, `docs/1.6_plan.md`; English, like *Theme* and *Font*): a row opening its own page, with nine rows, the eight hours and *Martyrologium* after *Ad Primam*, each with a switch and a time, the same whatever the *Ritus* or *Officium*. All off by default; turning one on first suggests Matins 05:00, Lauds 07:00, Prime 08:00, Martyrology 08:15, Terce 09:00, Sext 12:00, None 15:00, Vespers 18:00, Compline 21:00, and any hour can take any time (decided 2026-11-14). A tap opens the hour through the widgets' link (`WidgetData.link`), under the app's own *Ritus* and *Officium*. If permission is refused, the switches turn back off and the page says how to allow notifications in iOS Settings.
- **Keep screen awake** (1.7, `docs/1.7_plan.md`; English, like *Theme* and *Font*; decided 2026-11-17): a switch, off by default. On, the screen doesn't dim or lock while the app is open, anywhere in it; leaving the app restores iOS's auto-lock. One UIKit call (`isIdleTimerDisabled`), approved for this.
- **Theme** and **Font** (1.2, `docs/1.2_plan.md`): the eight colour themes and the six typefaces, each chosen from a gallery like the app icon's (`StyleGalleries.swift`), whose tiles show the same fixed sample, Easter Sunday's *Magnificat* antiphon and the canticle's opening (`GallerySample`), set by the office's own typesetter.
- **Sacerdos vel diaconus adest:** on gives *Dominus vobiscum*; off gives *Domine, exaudi orationem meam*.
- **Hymni antiqui** (2.1, decided 2026-12-26, `docs/hymni-antiqui.md`; Latin, like the switches around it): off by default. On, the Roman office, 1962 and 1954, has its hymns as they were before Urban VIII's revision of 1632, DO's *Use antique hymns* (`oldhymns=1`), in the day's office and the Little Office. Greyed out under *Dominicanus*, which always has the older hymns, and *Ambrosianus*. An older hymn without English of its own keeps the revised hymn's, with a small grey line under it, *Translation of the revised hymn; the older Latin differs.* The app fills the places where DO's option keeps the revised hymn although its files have the older one. Where DO's older hymns still have words or doxologies of the revision, they follow the 1912 *Antiphonale*'s *Hymni antiqui* (decided 2026-12-26, `docs/hymni-antiqui.md` §3; it has no Matins hymns).
- **Rubricæ:** show or hide rubrics.
- **English translation:** on or off (parallel text).
- **Text size.**
- **Psalterium:** Vulgate (default) / Pius XII. The final label wording is open question 1 in `docs/Beta_1_plan.md`, settled in B1-M5.
- **Scrolling:** horizontal pages / vertical scroll; **Page turn:** slide / page curl (see *Paging*).
- **Release notes** and **About**: plain screens opened from Settings; release notes list what each release added, newest first (added 2026-09-25).
- **The Martyrology** is a separate "hour" of its own in the picker, listed right after Prime, rather than a section of Prime (decided 2026-09-24). It follows the traditional system: read on the eve, so a date shows the next day's entry. It is Latin only (decided 2026-09-26).
- **Officium votivum** (2.1, decided 2026-12-26, `docs/2.1_votives_plan.md`), a fourth *Officium* row under *Romanus* and *Dominicanus*, opening a list: the Dedication of a church, the common of Our Lady and 17 commons of the saints (not the Apostles' or the Evangelists', which have no collect). A chosen votive lasts until the end of the day, by the phone's clock, and gives way to *Officium diei* the next time the app comes to the front; the Kalendarium, the widgets and the reminders keep following the day's own office. It is said as a I class feast, with the commemorations the rubrics allow, not Divinum Officium's (`docs/rubrics-votive-commons.md`).
- **English translation is deferred to beta** (decided 2026-09-24): the toggle stays visible but disabled, and the alpha snapshot matrix is English off only.

## Texts and orthography

- **Primary language: Latin.** The optional English uses the **Douay-Rheims** (as on DRBO) for Scripture and Divinum Officium's English for everything else.
- **Latin orthography:**
  - Keep accents (*Dóminus*) and æ/œ ligatures.
  - Use **I, not J** (*Iesum*, *eius*, *iudicáre*, *Ierúsalem*).
  - Apply J→I to **Latin text only**, at build time, with tests. Never touch English.
- **Latin wording for fixed elements:** section headings, the date line, and the hour titles (*Ad Vesperas* etc.).

## Visual specification

The measurements below were taken from three screenshots of Universalis in night mode: `Format.png` (Compline, 1170×2532 px at @3x, so divide by 3 for points), `Calendar.png` and `Hours Picker.png`. **They are no longer in the repository** (removed 2026-10-16: Universalis asked that its screenshots stay out of a public repository; `design/reference/` is in `.gitignore`, so a local copy stays local), so this text is now the authority. Code comments that cite `design/reference/…` mean these screenshots.

### Colours

The *Nox* theme (the default), sampled from the screenshot (the other themes, from 1.2, are in `docs/1.2_plan.md`):

| Element | Colour |
|---|---|
| Background | `#000000` (pure black, OLED) |
| Liturgical text, section headings, day title, separator rules | `#FFFFFF` |
| Rubrics and the date line | `#FF8080` |
| Icons (table-of-contents button) | `#FF4D33` |
| Chrome text (navigation title, page footer) | `#B2B2B2` |

### Typefaces

- **Liturgical content** uses an old-style serif, which appears to be **Hoefler Text** (ships with iOS, so no bundled font is needed).
  - Confirm by rendering it next to the screenshot.
  - If it is not a match, propose an alternative. Bundling an OFL font such as EB Garamond is allowed.
- **From 1.2, a *Font* setting** chooses the liturgical typeface (`docs/1.2_plan.md` §2): Hoefler Text (the default), Gentium Book Plus, SF Pro, Source Sans 3, IBM Plex Mono or Comic Neue, all but Hoefler Text and SF Pro bundled under the OFL (`App/Breviarium/Fonts/`, `NOTICE.md`; Gentium Book Plus and Source Sans 3 added after 1.2, decided 2026-10-11). Each is scaled to Hoefler Text's x-height and line pitch; `scripts/font-coverage.py` lists the characters a bundled font lacks.
- **Chrome** (navigation title, date line, footer) uses the system sans-serif (SF), whatever the font.

### Page structure, top to bottom

Values are at the default text size.

The size ratios below are deliberate and win over the screenshot (decided 2026-09-24). Measured against `Format.png`, the reference's day-title name (≈1.0× body), hour title (≈1.2×), section headings (≈1.0×) and date line (≈18.5 pt SF) are all smaller than the ratios given here. Keep the ratios; don't re-raise this. Spacing, margins, indents, rules and body metrics do follow the screenshot's measurements.

1. **Navigation title**, centred, small SF, `#B2B2B2`: the hour name (e.g. *Ad Vesperas*).
2. **Date line**, right-aligned, SF *italic*, `#FF8080`, noticeably larger than body text.
   - Format: *Dies 16 septembris 2026*, i.e. `Dies <day> <month genitive> <year>`.
   - Months: ianuarii, februarii, martii, aprilis, maii, iunii, iulii, augusti, septembris, octobris, novembris, decembris.
3. **Day title block**, left-aligned. Wrapped lines take a **hanging indent** of about 38 pt. For 16 September 2026 it reads:
   - `III. classis`: serif, regular weight, body size, just above the name;
   - `Ss. Cornelii Papæ et Cypriani Episcopi, Martyrum`: serif **black/heaviest weight**, about 1.3× body size, as in the screenshot's bold title;
   - `Commemoratio ad Laudes tantum: Ss. Euphemiæ, Luciæ et Geminiani Martyrum`: serif, regular weight, body size, below the name. Omit this line when there is no commemoration. Since Beta 3 this line is what Divinum Officium prints for the hour (a commemoration, *Tempora: …* at Matins, *Scriptura: …*, *Transfer: …*); see `docs/rubrics-1960-matins.md` §10.
4. **Table-of-contents button**, right-aligned below the title: a list icon in `#FF4D33`. It opens a list of the hour's sections and jumps to the chosen page.
5. **Hour title**, centred, serif regular, about 1.5× body size (e.g. *Ad Vesperas*). There is no music note and no subtitle.
6. **Opening rubric**, if any: serif *italic*, `#FF8080`, left-aligned. It is hidden when rubrics are off.
7. **Section separator**: a centred white rule about 83 pt wide and 1 pt thick, with roughly 44 pt of space above and below.
8. **Section heading**: serif **bold, all capitals**, slightly larger than body, left-aligned (e.g. INTRODUCTIO, HYMNUS, PSALMODIA, CAPITULUM, CANTICUM, ORATIO, CONCLUSIO).
   - Propose the exact heading set and how it maps onto Divinum Officium's sections in `docs/rubrics-1960-vespers.md`, for approval.
9. **Body**: serif regular, about 19 pt, with a line pitch of about 23 pt, white.
   - **Margins** are about 28 pt left and right.
   - **Versicle/response pairs**: the response is *italic* and indented about 23 pt. No ℣/℟ glyphs are shown.
   - **Psalm verses and doxology**: the first half ends with `*` attached directly to the last word (`Fílio*`); the second half goes on its own line, indented about 23 pt.
   - **Antiphons, hymn stanzas, chapter, and collect** follow the same typographic system. Where the screenshot gives no example, propose a treatment consistent with it.
10. **Footer**, pinned to the bottom, SF, `#B2B2B2`:
    - centre: `Page N of M`;
    - right: short date, e.g. `16-Sep-26`;
    - left: nothing (Universalis's audio button is omitted).

### Kalendarium (1.4)

Measured from the user's screenshot of Universalis's calendar list (12 November 2026, at about 2.37 px per point; the image is not committed), with the user's changes: no weekday, and our columns. It replaced *Jump to date* (`App/Breviarium/Vespers/KalendariumView.swift`).

- A year as a list of months. Each month opens with a **band**, about 29 pt high, slightly lighter than the background, with the month and year (*November 2026*) in SF semibold at body size, 17 pt from the left; it stays pinned while its month scrolls.
- **One row per day, each one line and all the same height** (decided 2026-11-12), divided by fine rules (0.5 pt, the chrome colour, inset 16 pt), with about 8 pt above and below the text: the **day number**, the **class** as a Roman numeral (*III*, smaller, chrome grey; nothing for a feria), the **name**, in SF at about 17 pt, bold for a I or II class day, and a **dot of its colour** at the end. A name too long for its line is shown in an Ordo's abbreviations (`Kalendarium.shortName`: *Feria V hebd. XXIII post Oct. Pent.*), and cut off if it still doesn't fit.
- **Today** is framed in the theme's icon colour.
- The rows run the full width: no month index down the right edge (dropped 2026-11-12). Two capsule buttons at the foot give the **year** (‹ 2026 ›) and **Today**.
- It opens on the day shown and follows *Ritus*; a tap on a day opens it at the hour already chosen. The calendar button (under *Menus: Standard*), the date line and the footer's date open it.

### Behaviour

- **Paging** (decided 2026-09-24, replacing "one page per section group"). An hour is paginated **like a printed book**: the text flows line by line from one page to the next, at any text size or orientation, and a paragraph that doesn't fit continues at the top of the next page. The user swipes horizontally between pages. The header elements (items 2–6) appear on page 1 only, as in the screenshot.
  - A **Scrolling** setting switches between these horizontal pages (the default) and one continuous vertical scroll.
  - A **Page turn** setting chooses a book-like page curl (the default since 1.2, decided 2026-10-10; a sideways slide before) or a sideways slide for horizontal pages.
  - Both need UIKit/TextKit (SwiftUI cannot flow one text across pages, and the curl exists only in `UIPageViewController`); this is the approved UIKit exception, confined to `App/Breviarium/Vespers/OfficeReaders.swift` and `OfficeTypesetter.swift`.
  - **On iPad** (1.4), a wide window shows horizontal pages as a **two-page spread**, like an open book, with page 1's header on the left page; a portrait or narrow window shows one page as on the iPhone. **The iPhone Duo** (1.7) follows the same rule, by the reading area's size alone (inside the menus, the footer and the status bar's strip): wider than tall, at least 820 pt wide and 480 pt tall (`VespersView.isSpread`), which no iPhone on its side meets (its reading area is under 340 pt tall). The open Duo's inner screen is 951 x 669 pt on its side, the way it opens, with a reading area of about 866 x 566, and 669 x 951 upright; on its side it reports a compact height class, so no size-class rule. Its spread and facing English were confirmed in run 44182919305 (17 November 2026). Folded, its outer screen (466 x 678 pt) is an iPhone. In CI the simulator boots folded and is opened and turned with duoctl (`scripts/duo-open.sh`, called by `scripts/ci-simulator.sh` and `promo.yml`, approved 2026-11-17, `BREVIARIUM_DUO_OPEN=0` turns it off); captures of the open Duo are of the window, as a capture of the screen comes out black.
- **Text size** scales every serif size and the vertical spacing proportionally. The chrome text scales too, but more gently.

### Parallel English

- **With English on:**
  - Verse material (psalms, canticles, antiphons, hymn stanzas, versicles and responses) is shown **side by side**, Latin left and English right, with each column using the same typographic rules.
  - **Prose** (chapter, collect, the short *Amen.*, *Orémus.*) is side by side too (decided 2026-10-09: stacking spoiled the page). Only the **Matins lessons** are stacked, Latin then English, in portrait, and side by side in landscape.
- **On an iPad or iPhone Duo spread** (1.4, the Duo from 1.7), English on puts the **Latin on the left page and the English on the right**, level unit by unit, like a facing-page edition; each spread is one page in the footer.
- **With English off,** Latin uses the full width.
- **Alignment** is by structural unit:
  - psalms verse by verse with the Vulgate, whose lines match the English one to one; with the Pius XII psalter, each psalm is paired whole, as Divinum Officium does, since its verse division doesn't match the English (decided 2026-09-24, see `docs/psalters-and-english.md`);
  - hymns by stanza;
  - everything else by whole unit.

## Data source

- **[Divinum Officium](https://github.com/DivinumOfficium/divinum-officium)** (MIT licence) is the text and rubrics source for the Roman office.
  - Vendor it as a git submodule pinned to a commit, and record the hash in `data/SOURCE.md`.
  - Include the MIT notice on the About screen.
- **Relevant paths:**
  - `web/www/horas/Latin/` and `web/www/horas/English/`: texts.
  - `web/www/horas/Latin-Bea/`: the Pius XII psalter.
  - `web/www/Tabulae/`: calendars (`Kalendaria/1960.txt`) and version data.
  - `web/cgi-bin/horas/`: the Perl engine, which is the reference for rubrical logic.
  - `docs/how-the-calendar-works.md`.
  - `regress/`: DO's regression date ranges.
- **Options mapping.** The DO version string is `Rubrics 1960 - 1960` (*Editio 1962*); *Editio 1954* is `Divino Afflatu - 1954`, whose calendar is the 1960 chain without its 1955 and 1960 layers, and whose transfers fall back to the `DA` tag (`docs/rubrics-da1954.md` §2). Its "Pius XII Psalter" and "Priest" options correspond to our psalter and priest toggle; with "Pius XII Psalter" off, DO shows the Vulgate psalter (the plain `Latin/` tree).
- **File format.** DO files use `[Section]` headers, conditionals such as `(sed rubrica 1960)`, cross-references such as `@Commune/C3:Section`, `$` and `&` macros, and `v.` / `V.` / `R.` / `!` markers. Understand the format fully before writing the parser; do not guess.

## Architecture

- **`BreviariumKit`**
  - A pure-Swift package depending on Foundation only.
  - **Must build and test on Linux and Windows.** No SwiftUI, UIKit, or Apple-only APIs.
  - Contains the calendar, the rubrics and precedence logic, office assembly, and the text model.
- **`BreviariumData`**
  - A build-time command-line tool in the same package.
  - Reads the pinned DO checkout, resolves static conditionals, normalises orthography, and emits a compact bundled data file.
  - Optimise for launch time, lookup speed, and size, and report the size.
  - Conditionals that depend on the day stay in the data for the engine to evaluate.
- **`Breviarium` app target**
  - SwiftUI views only, with no liturgical logic. Every rubrical decision lives in the Kit.
- **Rite abstraction**
  - Roman-1960, Dominican and Ambrosian are separate providers behind one interface covering calendar, precedence, and hour assembly. The Dominican rite (Beta 5) was the first to use it: `Rite.adjusted` reads an `…OP` file or section where one exists, else the Roman one, as DO does.
- **Vespers date semantics**
  - Selecting a date and opening Vespers gives what is prayed on that evening, including first Vespers of the next day where the 1960 rubrics require it.
  - Match Divinum Officium's behaviour, including the title block it shows in those cases.

## Testing

- **Unit tests** (Swift Testing) cover:
  - the computus and temporal cycle;
  - sanctoral lookup;
  - precedence and occurrence/concurrence;
  - orthographic normalisation;
  - the date-line formatter;
  - every DO syntax feature the parser meets.
- **Oracle tests** are the main correctness check.
  - Run Divinum Officium in Docker at the **same pinned commit**.
  - Retrieve its rendered hours (Vespers from the alpha, the day hours from Beta 2, Matins from Beta 3; `Rubrics 1960 - 1960`, for both psalters: Vulgate by default, Pius XII as an option; Beta 1's exact fixture scope is in `docs/Beta_1_plan.md`) for **every day from 2025-01-01 to 2040-12-31**, with priest on and off, in Latin and English.
  - From 2.0 Beta 1, the same sets for `Divino Afflatu - 1954` (`docs/2.0_Beta_1_plan.md`).
  - From 2.1, the hymn of every hour with DO's `oldhymns=1`, 1962 and 1954 (`data/oracle-fixtures/hymni-antiqui/`, `docs/hymni-antiqui.md`).
  - Normalise the output (strip HTML, collapse whitespace, apply the same J→I rule) and store it compressed as golden fixtures.
  - `swift test` diffs engine output against the fixtures, per date and per section.
  - Discover how DO is invoked by reading its CGI scripts and `regress/` tooling, not by guessing URL parameters.
- **Named edge cases** get their own readable tests:
  - Christmas Eve, Christmas and its octave, 1 January, Epiphany;
  - Sundays after Epiphany resumed after Pentecost;
  - Septuagesima, Ash Wednesday, Passiontide, Holy Week and the Triduum;
  - the Easter octave, Ascension, and the Pentecost octave;
  - Corpus Christi, the Sacred Heart, and Christ the King;
  - All Saints and All Souls;
  - Ember days;
  - Our Lady on Saturday;
  - 8 December on an Advent Sunday;
  - the Annunciation transferred in 2027, 2029 and 2035, and St Joseph transferred in 2035;
  - leap-year February;
  - the latest Easter (2038) and an early one (2035);
  - 16 September 2026, whose title block is given in the visual specification.
- **Snapshot tests** run on CI. Every hour has its own captures (page 1 and 2, and for Matins each nocturn, the *Te Deum* and the last page). The Vespers matrix covers page 1 and a psalmody page for:
  - a ferial day;
  - a day with a commemoration;
  - a I class feast;
  - a Holy Week day.

  Each is rendered with English off and on, in portrait (plus landscape with English on), at the default and the largest text size. From 1.4 an iPad Air 11" job (the M3 until 1.7, the M4 since) adds the spread and facing-page English in landscape, portrait, vertical scrolling, the slide page turn, the Kalendarium and *Menus: Hidden*. From 1.7 two iPhone Duo passes, opened by duoctl: upright (`DuoUITests`: one page, a later page opened at its section since XCUITest's swipes don't reach the inner screen, vertical scrolling, *Menus: Hidden*, the Kalendarium, Settings, Notifications) and on its side (`DuoSideUITests`: the spread and facing English); folded it is an iPhone, and the fold is checked on the device.
- **Widget snapshots** (1.5): a debug-only gallery in the app (`-BREVIARIUM_WIDGET_GALLERY`) draws every widget at the device's sizes from the widget's own data file, captured on the iPhone and the iPad and measured like the pages. Only the phone shows the system's tinting, the Lock Screen and a real tap: the user checks those on TestFlight once per release.
- **Notification snapshots** (1.6): the *Notifications* page all off, some on, a time being edited and after a refusal, on the iPhone and the iPad, through a debug-only stand-in for the notification centre (`BREVIARIUM_NOTIFICATIONS`); a real reminder and a real tap are checked on the phone.
- **The widget's budget**: every `BreviariumData` run writes the widget's data file (`breviarium-widget.pack`) and measures, in a fresh process, what a day's timeline adds to memory and how long it takes; over 10 MB or 2 s fails the run (`WidgetBudget.swift`).
- **Never "fix" a failing oracle test by editing the fixture.** If you believe DO is wrong on a date, stop and show the evidence: the relevant Codex Rubricarum 1960 section, with DO's output next to ours.

## Working conventions

- Work milestone by milestone. At the end of each one, summarise what was built, show the test results (and snapshot images for UI work), and wait for approval.
- Keep commits small and descriptive.
- **CI costs about an hour per push** to a pull request: a full round took about 65 minutes before 1.4 (App CI 65, its UI tests one class after another; 21 audit jobs, the longest the Dominican day hours with the 2044 hold-out at 48), accepted on 2026-10-03 so that every push keeps every check. Since 1.4 App CI builds once and runs its UI tests on five runners at once, and the Dominican 2044 hold-out is its own audit job (`docs/1.4_plan.md`, M-CI), aiming at about 25 minutes for App CI and 35 for the audits. Split an audit job that grows past 40 minutes, and rebalance App CI's test groups when one grows past 15. Batch docs changes, and don't push while a pull request's checks are running unless the push fixes them (added 2026-09-27).
- Code is in English, except for Latin identifiers where they are the natural domain terms (`Vesperae`, `Commemoratio`).
- When liturgical correctness is uncertain, ask. Do not improvise rubrics.
