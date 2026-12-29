# Breviarium for Android

Decided on 26 December 2026: the app is built for Android with **the same Swift engine**
and a native Android app around it. Work goes milestone by milestone, as on the iPhone,
each one waiting for the user's approval.

## Why this route

`BreviariumKit` depends on Foundation only, which Swift's official Android SDK includes,
and it compiles for Android unchanged. So a correction reaches both apps, and the oracle
audits cover both. Rejected: porting the engine to Kotlin (two engines to keep in step),
Skip (its documented setup needs a Mac, and it doesn't cover the reader's TextKit layout),
and Flutter or React Native (they would replace the finished iPhone app).

The screens are written in Kotlin, with Jetpack Compose from milestone 3. The engine is one
native library reached through a few hand-written functions (`CBreviariumJNI`), rather than
through swift-java, which promises no stable interface before its 1.0.

## How the text stays identical

1. Both apps build from the same `BreviariumKit` and carry the same data file.
2. The oracle audits check the engine against Divinum Officium on Linux, as before.
3. `android.yml` runs the engine in an Android emulator over 2,430 offices of 2027 and 2028
   (`Sweep.swift`: every rite, edition, office, hour, psalter and priest setting, the
   Martyrology, with English) and compares a fingerprint of each whole text with Linux's.
   Linux's comes from the toolchain the audits use. Any difference fails the run and names
   the office; `OfficeSweep <data> <index>` prints its Linux text.

## What is where

| Path | What |
|---|---|
| `Packages/BreviariumAndroid` | The engine's Android side: `OfficeBridge` (requests, transcript, the sweep), `BreviariumJNI` and `CBreviariumJNI` (the functions Kotlin calls), `OfficeSweep` (the comparison on Linux). Its own package, so work on it doesn't start the audits or the iOS builds |
| `Android/` | The Gradle project |
| `scripts/android-expected.sh` | The data file and Linux's result, into the app's assets |
| `scripts/android-engine.sh` | The native libraries, into the app's `jniLibs` |
| `scripts/android-emulator.sh` | What CI does on the emulator |

To build it locally, on Linux or on Windows with Docker: run the first two scripts in the
containers their headers name, then `./gradlew assembleDebug` in `Android/` with an
Android SDK.

## What differs from the iPhone

- **Hoefler Text and SF Pro** come with Apple's systems and can't be shipped. The default
  serif on Android is to be chosen before milestone 3 (EB Garamond is proposed); SF Pro
  becomes the phone's own system font.
- **Page curl**: Android has none built in. The slide comes first; Settings lists the curl
  as coming soon until the app draws its own.
- **Reminders**: exact alarms need a permission that most apps don't have by default since
  Android 14. It is asked for when the first reminder is turned on; without it a reminder
  may come some minutes late.
- **Offline**: the app never declares the `INTERNET` permission, so Android itself refuses
  it any connection. A test checks this.
- **Tablets and foldables** follow the iPad and Duo rule, by reading area.
- **Ambrosian Compline** ships on Android too: Church of Ambrose's permission covers it
  (confirmed by the user, 26 December 2026).

## Milestones

1. **Proof**: the engine in a bare test app, compared with Linux in CI; loading time and
   memory measured on a real phone.
2. **Shared code**: choosing the office (`OfficeDataStore`) and preparing the page
   (`ContentBlock`) move from the iPhone app into the Kit; the iPhone's snapshots must not
   change.
3. **One hour on screen**: Vespers in *Nox*, scrolling and paged, measured against the
   visual specification.
4. **The whole prayer app**: every hour, rite and office, the Kalendarium, English,
   settings, themes and fonts.
5. **Around the app**: tablets and foldables, widgets, reminders, icons.
6. **Google Play**: the listing, a closed test, the release.

## Decided and open

- Android 10 (API 29) is the oldest version supported, as proposed; Google Play has new apps
  target Android 16 (API 36).
- The final application identifier and signing key are chosen at milestone 6. Until then
  test builds use `com.epavone.breviarium.proof` and a throwaway debug key, so a new one may
  need the old one removed first.
- Open: the default font.
